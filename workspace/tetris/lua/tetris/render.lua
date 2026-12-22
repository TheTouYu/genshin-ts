--[[==========================================================================
 tetris/render.lua —— 描述 → 控件 的协调器（唯一把 node 变成引擎控件的地方）
 ----------------------------------------------------------------------------
 职责（只有这三件）：
   1) 按 layer 顺序**创建**新节点 ⇒ 层序不再依赖调用点顺序
   2) 按字段**增量更新**（值没变就不写控件 —— 60fps 下写 200 格会很贵）
   3) **销毁**本帧不再需要的节点（场景切换/收起）

 层序（2026-11-02 校正，见 view_layers.lua 头注释的官方出处）：
   官方：层级越大越靠上；同层级按创建时序、**后创建的在上**。
   本模块用**创建顺序**实现层号（Lua 侧没有设层级的 API）⇒ 建完才发现该「下沉」的节点
   无法原地重排；此时记 issue 并把节点建在当前层（可见但不合层序）——让 bug 暴露而不是静默。
   ⚠ 旧结论「SetAsLastSibling 在模拟器不准/是空操作」已作废：真因是 platform.lua 曾把
   SetAsLastSibling/SetAsFirstSibling 写成空函数。现在它们是真实现（SetSiblingIndex 家族，
   返回 boolean），**需要运行时重排可以直接用**，不必重建整棵树。
========================================================================]]

local M = {}

-- A reusable brush can change its image and return to zero rotation. The
-- one-shot setRotation helper intentionally skips zero on fresh controls.
local function repaintCell(P,c,a,b,origin)
  local x,y=b.pos[1],b.pos[2]
  if origin then x,y=x-origin[1],y-origin[2] end
  P.set(c,'name',b.name or b.key)
  P.call(c,'SetAnchoredPosition',x,y)
  if not a or a.size[1]~=b.size[1] or a.size[2]~=b.size[2] then
    P.call(c,'SetSizeDelta',b.size[1],b.size[2])
  end
  if not a or a.color~=b.color then P.set(c,'imageColor',b.color) end
  if not a or a.image.s~=b.image.s or a.image.source~=b.image.source then
    P.setImage(c,b.image.s,b.image.source)
  end
  if not a or (a.rot or 0)~=(b.rot or 0) then P.call(c,'SetLocalRotation',0,0,b.rot or 0) end
end

-- The alternate cast shares the home's existing hierarchy. Only mounted
-- children take new ink. Standalone scenery and the logotype are parked.
local function homeCast(P,nodes,items,joints,move,offset)
  local groups,back={},{}
  for i,n in ipairs(nodes) do
    if n.mount then
      local root=nodes[n.mount]
      local part=joints[root.joint]
      if not part or #part~=1 or n.fill or not n.image then return end
      local group=groups[root.joint] or {origin=root.pos,part=part}
      groups[root.joint]=group
      group[#group+1]={ctl=items[i],node=n}
    end
  end
  if not next(groups) then return end
  for i,n in ipairs(nodes) do
    if not n.mount and not groups[n.joint] then back[items[i]]=n.pos end
  end
  local paint,layout
  local function place(name,x,y,angle,sx,sy)
    local g=groups[name]
    if not g or not paint[name] then return end
    g.placed=true
    local base=g.part[1]
    move(name,x-base.x,y-base.y,(angle or 0)-base.angle,sx,sy)
  end
  local function animate(t)
    if not layout then return false end
    layout.pose(t,place)
    for name,g in pairs(groups) do
      if not g.placed then move(name,0,-offset) end
      g.placed=false
    end
    return true
  end
  local function selectCast(nextLayout)
    local ink=nextLayout and nextLayout.paint
    if ink~=paint then
      for name,rows in pairs(ink or {}) do
        if not groups[name] or #rows>#groups[name] then
          return false
        end
      end
      if not paint then nodes.pose(nil,move) end
      if not paint or not ink then
        for c,pos in pairs(back) do
          P.call(c,'SetAnchoredPosition',pos[1],pos[2]-(ink and offset or 0))
        end
      end
      for name,g in pairs(groups) do
        local before,after=paint and paint[name],ink and ink[name]
        for i,brush in ipairs(g) do
          local a,b=before and before[i],after and after[i]
          if not paint then a=brush.node end
          if not ink then b=brush.node end
          if b then
            repaintCell(P,brush.ctl,a,b,not ink and g.origin)
          elseif a then
            P.call(brush.ctl,'SetAnchoredPosition',0,-offset)
          end
        end
        if not ink then move(name,0,0) end
      end
      paint=ink
    end
    layout=nextLayout
    animate(nil)
    return true
  end
  local function suspend()
    if not layout then return end
    layout=nil
    for _,g in pairs(groups) do
      local p=g.part
      p.dx,p.dy,p.angle,p.sx,p.sy=nil,nil,nil,nil,nil
    end
  end
  return {select=selectCast,animate=animate,suspend=suspend}
end

M.new = function(spec)
  spec = spec or {}
  local P = spec.platform
  local L = spec.layers
  if not P then error('render: 需要 spec.platform') end
  if not L then error('render: 需要 spec.layers（view_layers）') end
  local logger = spec.log or function() end

  -- 引擎实例上限（真机实测约 430，常驻约 240）：render 自己记账并在逼近时告警。
  -- 为什么放在这一层：一个屏的节点数从 20 涨到 290 是描述层的事，撞上限却是引擎层的事；
  -- 只有同时看到"当前在场实例数"的地方才能提前喊（否则表现为"某个控件凭空消失"）。
  local maxInstances = spec.maxInstances or 430
  local warnAt = spec.warnAt or 0.85
  local live = 0
  local warned = false

  local prev = {}        -- key -> { ctl = ctl, applied = {field=value}, node = node }
  local issues = {}
  local stats = { created = 0, updated = 0, destroyed = 0 }

  local R = {}

  local function layerOf(n)
    return L.order(n.layer or 'hud')
  end

  local function sorted(list)
    local arr = {}
    local natural = list.motion ~= nil
    for i = 1, #list do
      local node = list[i]
      arr[i] = node
      if node.seq == nil then node.seq = i end
      if node.seq ~= i then natural = false end
    end
    -- 对局前景通常按插入顺序出图。同层稳定追加，只排序少量层号。
    -- 有自定义顺序或复用后移位的节点时，仍按原来的 layer / seq / key 比较。
    if natural then
      local buckets, layers = {}, {}
      for i = 1, #arr do
        local layer = layerOf(arr[i])
        local bucket = buckets[layer]
        if not bucket then
          bucket = {}
          buckets[layer] = bucket
          layers[#layers + 1] = layer
        end
        bucket[#bucket + 1] = arr[i]
      end
      table.sort(layers)
      local index = 1
      for i = 1, #layers do
        local bucket = buckets[layers[i]]
        for j = 1, #bucket do
          arr[index] = bucket[j]
          index = index + 1
        end
      end
      return arr
    end
    table.sort(arr, function(a, b)
      local la, lb = layerOf(a), layerOf(b)
      if la ~= lb then return la < lb end
      if a.seq ~= b.seq then return a.seq < b.seq end
      return tostring(a.key) < tostring(b.key)
    end)
    return arr
  end

  local function parentCtlOf(n)
    if not n.parentKey then return P.root end
    local p = prev[n.parentKey]
    return p and p.ctl or P.root
  end

  -- 只写真正变化的字段（值比较；表用小序列化避免误判）
  local function setIfChanged(ctl, applied, field, value, writer)
    if applied[field] == value then return false end
    applied[field] = value
    if writer then writer() else P.set(ctl, field, value) end
    return true
  end

  local function applyFields(ctl, n, applied, origin)
    local touched = false
    if n.size then
      local w, h = n.size[1] or 0, n.size[2] or 0
      local key = 'size:' .. w .. 'x' .. h
      if applied.__size ~= key then
        applied.__size = key
        P.call(ctl, 'SetSizeDelta', w, h)
        touched = true
      end
    end
    if n.pos then
      local x, y = n.pos[1] or 0, n.pos[2] or 0
      if origin then x,y=x-origin[1],y-origin[2] end
      local key = x .. ',' .. y
      if applied.__pos ~= key then
        applied.__pos = key
        P.call(ctl, 'SetAnchoredPosition', x, y)
        touched = true
      end
    end
    if n.color ~= nil and setIfChanged(ctl, applied, 'imageColor', n.color) then touched = true end
    -- 图元形状（rect/circle/…）：胶囊两端要靠 circle 才是圆角；值变才重贴
    if n.image ~= nil then
      local shape = type(n.image) == 'table' and n.image.s or n.image
      local source = type(n.image)=='table' and n.image.source or 'StaticReference'
      if applied.__image ~= shape or applied.__source ~= source then
        if P.setImage and P.setImage(ctl, shape, source)~=false then
          applied.__image,applied.__source = shape,source
        end
        touched = true
      end
    end
    if n.rot ~= nil and applied.__rot ~= n.rot then
      applied.__rot = n.rot
      if P.setRotation then P.setRotation(ctl, n.rot) end
      touched = true
    end
    -- 官方控件的**填充/遮罩**（文档：ClientUIControl.fillAmount + SetFillVertical / SetFillRadial360）：
    --   n.fill = { mode = 'v' | 'h' | 'r90' | 'r180' | 'r360', type = <Enum.ImageFill*Type 成员>, amount = 0..1 }
    -- 这是"水位"和"圆环进度"的正解：不用切条/拼点，直接把图元按比例裁出来（实机与模拟器同 API）。
    -- `r90`/`r180` 是**画弧线段**的手段：一条 ring + 四分之一扇形 = 一段圆弧描边（拱券就用它拼）。
    if n.fill ~= nil then
      local mode = n.fill.mode or 'v'
      local amt = tonumber(n.fill.amount) or 0
      if amt < 0 then amt = 0 elseif amt > 1 then amt = 1 end
      local key = mode .. ':' .. tostring(n.fill.type) .. ':' .. string.format('%.3f', amt)
      if applied.__fill ~= key then
        applied.__fill = key
        -- v6.57：走 P.fill 的双通道（fillType 属性 + SetFill* 方法），不再只调方法。
        -- 真机方法不会顺手写 fillType，只调方法的话图元停在 Unused ⇒ 整图不裁剪
        -- （用户 2026-11-30 两图：外圈永远满、水位铺满整圆）。
        P.fill(ctl, mode, n.fill.type, amt)
        touched = true
      end
    end
    if n.text ~= nil and setIfChanged(ctl, applied, 'text', n.text) then touched = true end
    if n.font ~= nil and setIfChanged(ctl, applied, 'fontSize', n.font) then touched = true end
    if n.fcolor ~= nil and setIfChanged(ctl, applied, 'fontColor', n.fcolor) then touched = true end
    if n.bg ~= nil and setIfChanged(ctl, applied, 'bgColor', n.bg) then touched = true end
    if n.align ~= nil and setIfChanged(ctl, applied, 'horizontalAlignment', n.align) then touched = true end
    if n.valign ~= nil and setIfChanged(ctl, applied, 'verticalAlignment', n.valign) then touched = true end
    if n.visible ~= nil and applied.__visible ~= n.visible then
      applied.__visible = n.visible
      P.call(ctl, 'SetVisible', n.visible)
      touched = true
    end
    return touched
  end

  local function create(n)
    local ctl = P.inst(n.tpl, parentCtlOf(n))
    if not ctl then
      if #issues<128 then issues[#issues + 1] = { code = 'R0', key = n.key, msg = '实例化失败 tpl=' .. tostring(n.tpl) } end
      return nil
    end
    P.set(ctl, 'name', n.name or n.key)
    local applied = {}
    applyFields(ctl, n, applied)
    if n.cursor then
      for i = 1, #n.cursor do
        local kind = n.cursor[i]
        local fn = n.on and n.on[kind] or nil
        if fn then P.onCursor(ctl, kind, fn) end
      end
    end
    stats.created = stats.created + 1
    live = live + 1
    -- 上限是**全工程总量**：多个 render 实例（棋盘 / 覆盖屏 / 预览）各建各的，
    -- 只守自己那份会漏掉"240 常驻 + 277 手册 = 517"这种情况。platform 记总账。
    local total = (P.liveCount and P.liveCount()) or live
    if not warned and total >= maxInstances * warnAt then
      warned = true
      issues[#issues + 1] = { code = 'R2', key = n.key,
        msg = string.format('实例数逼近引擎上限：全工程在场 %d（本屏 %d）/ 上限 %d'
          .. '（场景切换应先 clear；上限约 430 是全脚本总量，不是单实例量）',
          total, live, maxInstances) }
    end
    return ctl, applied
  end

  -- 检查「新节点是否必须下沉到某个已存在节点之下」——引擎做不到，暴露出来
  local function checkOrder(n, builtMaxLayer, builtMinLayer)
    local la = layerOf(n)
    if la < builtMaxLayer then
      issues[#issues + 1] = { code = 'R1', key = n.key,
        msg = string.format('层序冲突：%s(层%d) 需建在已有节点(最高层%d)之下，引擎无法重排',
          tostring(n.key), la, builtMaxLayer) }
      return true
    end
    return false
  end

  -- 引擎销毁父控件时会一并释放子控件。活动块和投影使用一层父子关系。
  local function discard(keys)
    for pass = 1, 2 do
      for i = 1, #keys do
        local key = keys[i]
        local ent = prev[key]
        if ent and (pass == 2 or ent.node.parentKey) then
          P.destroy(ent.ctl)
          stats.destroyed = stats.destroyed + 1
          live = live - 1
          prev[key] = nil
        end
      end
    end
  end

  function R.apply(list)
    local arr = sorted(list)
    -- 同一屏前后帧更换大量层时，先释放上一帧废弃的控件，再创建新控件。
    local keep,dead={},{}
    for i=1,#arr do keep[arr[i].key or arr[i].name]=true end
    for key in pairs(prev) do if not keep[key] then dead[#dead+1]=key end end
    table.sort(dead)
    discard(dead)
    local failed={}
    stats.incomplete=false
    local builtMax, prevMax = 0, 0
    for i = 1, #arr do
      local n = arr[i]
      local key = n.key or n.name
      local ent = prev[key]
      if n.sheet then
        n.sheet.place(n)
      elseif ent then
        local touched = applyFields(ent.ctl, n, ent.applied)
        ent.node = n
        if touched then stats.updated = stats.updated + 1 end
        if ent.applied.__layer and ent.applied.__layer > layerOf(n) then
          checkOrder(n, ent.applied.__layer, 0)
        end
      elseif failed[n.tpl] or (n.parentKey and not prev[n.parentKey]) then
        -- 子节点必须等自己的锚点。挂到根会让一整块飞到画面中央。
        stats.incomplete=true
      else
        local ctl, applied = create(n)
        if ctl then
          checkOrder(n, builtMax, 0)
          if layerOf(n) > builtMax then builtMax = layerOf(n) end
          prev[key] = { ctl = ctl, applied = applied, node = n }
        else
          failed[n.tpl or 'unknown']=true
          stats.incomplete=true
        end
      end
    end
    return R
  end

  -- ===== 单节点按需增删（懒创建）=====
  -- 场景：双屏中缝装饰、结算浮层里的临时贴片——它们不该常驻（真机 SetVisible(false) 对
  -- 运行时实例不生效，常驻隐藏会露出来），也不能靠"重 apply 整屏"（那会把棋盘 200 格
  -- 颜色重置成底色，因为描述里不带当前棋盘内容）。
  -- 语义：spawn 只处理列表里这些 key（建或更新），**不做销毁扫描**；despawn 只销毁给定 key。
  function R.spawn(list)
    local arr = sorted(list)
    for i = 1, #arr do
      local n = arr[i]
      local key = n.key or n.name
      local ent = prev[key]
      if ent then
        applyFields(ent.ctl, n, ent.applied)
        ent.node = n
        stats.updated = stats.updated + 1
      else
        local ctl, applied = create(n)
        if ctl then prev[key] = { ctl = ctl, applied = applied, node = n } end
      end
    end
    return R
  end

  function R.despawn(keys)
    if type(keys) == 'string' then keys = { keys } end
    discard(keys)
    return R
  end

  function R.rebuild(list)
    R.clear()
    return R.apply(list)
  end

  function R.controls()
    local map = {}
    for key, ent in pairs(prev) do map[key] = ent.ctl end
    return map
  end

  function R.get(key)
    local ent = prev[key]
    return ent and ent.ctl or nil
  end

  -- 外部写入通道：老代码里散落的 paint/抖屏等直接写控件，走这里才能让缓存保持诚实
  -- （否则下一帧 apply 会因为「缓存说没变」而跳过本该生效的写入）
  function R.write(key, field, value)
    local ent = prev[key]
    if not ent then return false end
    ent.applied[field] = value
    return P.set(ent.ctl, field, value)
  end

  function R.writePos(key, x, y)
    local ent = prev[key]
    if not ent then return false end
    ent.applied.__pos = x .. ',' .. y
    return P.call(ent.ctl, 'SetAnchoredPosition', x, y)
  end

  -- 只读拿控件（给既有的 ui.lua/fx.lua 之类还按 ctl 句柄工作的代码用）
  function R.ctl(key)
    local ent = prev[key]
    return ent and ent.ctl or nil
  end

  function R.issues() return issues end

  function R.stats() return stats end

  -- 清空全部控件：重场景（帮助页 271–289 节点）进入前必须先调它，否则 240+280 撞 430 上限
  function R.clear()
    local keys = {}
    for key in pairs(prev) do keys[#keys + 1] = key end
    discard(keys)
    live = 0
    warned = false
  end

  function R.live() return live end

  -- ===== 运行时提层（官方 sibling API；2026-11-02 新增）=====
  -- 场景：同一屏里「底板/胶囊」先建、「标签/文字」后建，但业务上要求标签压在底板上。
  -- 官方 :4803「SetSiblingIndex(index)……数值越大通常越靠后、显示越靠上」、
  --      :4821-4829 SetAsFirstSibling/SetAsLastSibling。
  -- 本函数的语义 = 「把 key 这个节点在同级里提到最上（= 最后绘制）」。
  -- 返回 true=真的调成功（可断言）；false=节点不存在或无父级。
  -- ⚠ 只在**同一父级**内有效（跨父级要由构造层保证，见 view_settle 的 capLabel 注释）。
  function R.raise(key)
    local ent = prev[key]
    if not ent or not ent.ctl then return false end
    return P.call(ent.ctl, 'SetAsLastSibling') == true
  end

  -- 按给定顺序把一串 key 依次提到最上（后面的最后提 ⇒ 最终最上）
  function R.raiseAll(keys)
    local okAll = true
    for i = 1, #keys do
      if not R.raise(keys[i]) then okAll = false end
    end
    return okAll
  end

  -- 预热时整组停用，未显示的组同时移到屏外，保留旧设备的几何兜底。
  -- 只在整组切换时调用，不对上千个子控件单独开关。命中层仍由 R.apply 管理。
  function R.sheet(nodes,strokes,joint)
    local count=#nodes
    local anchor=P.inst('cell')
    local offset=math.max(12000,4*math.max(nodes.w,nodes.h))
    local function enable(on)
      local visible=P.call(anchor,'SetVisible',on)
      local active=P.call(anchor,'SetActive',on)
      if nodes.kind=='scene' or not (visible and active) then
        logger('sheet '..nodes.kind..' on='..tostring(on)..' visibleCall='..tostring(visible)..' activeCall='..tostring(active))
      end
    end
    if anchor then
      P.set(anchor,'name','sheet.'..nodes.kind)
      P.set(anchor,'imageColor',0)
      P.call(anchor,'SetSizeDelta',1,1)
      P.call(anchor,'SetAnchoredPosition',0,-offset)
      enable(false)
    end
    local items, shown, cast={},false
    local recycled
    -- A hidden sheet can also paint a contiguous set of home details. Its
    -- existing root mirrors the actor pivot, never a second set of controls.
    local saved,origin,link,borrowed
    if anchor and joint and strokes and #strokes>0 and #strokes<=count then
      saved={}
      for i,n in ipairs(nodes) do
        if n.mount or n.joint or n.fill or not n.image or not n.pos then
          saved=nil
          break
        end
        saved[i]=n
      end
      if saved then
        local pivot=joint[1]
        origin={pivot.x,pivot.y}
        link={ctl=anchor,x=pivot.x,y=pivot.y,angle=pivot.angle}
        borrowed=true
      end
    end
    -- Keep only joint controls and their rest transforms after release().
    local joints,flat={},false
    local function move(name,dx,dy,angle,sx,sy)
      local part=joints[name]
      if not part then return end
      angle,sx,sy=angle or 0,sx or 1,sy or sx or 1
      local shift=part.dx~=dx or part.dy~=dy
      local turn=part.angle~=angle
      local resize=part.sx~=sx or part.sy~=sy
      if not (shift or turn or resize) then return end
      part.dx,part.dy,part.angle,part.sx,part.sy=dx,dy,angle,sx,sy
      for _,v in ipairs(part) do
        if shift then P.call(v.ctl,'SetAnchoredPosition',v.x+dx,v.y+dy) end
        if turn then P.call(v.ctl,'SetLocalRotation',0,0,v.angle+angle) end
        if resize then P.call(v.ctl,'SetLocalScale',sx,sy,1) end
      end
    end
    local function park(c,n,on)
      P.call(c,'SetAnchoredPosition',n.pos[1],n.pos[2]-(on and 0 or offset))
    end
    local function spare(c,n,unused)
      park(c,n,not unused)
      P.call(c,'SetVisible',not unused)
      P.call(c,'SetActive',not unused)
    end
    local function step(limit)
      for i=#items+1,math.min(count,#items+limit) do
        local n=nodes[i]
        local parent=anchor and not flat and n.mount and items[n.mount]
        local reuse=recycled and recycled[i]
        local c=reuse or P.inst('cell',parent or anchor)
        if not c and parent then
          -- A backend accepting only one level still gets the intact rest pose.
          c=P.inst('cell',anchor)
          if c then flat,parent=true,nil end
        end
        if not c and anchor and i==1 then
          -- Some hosts only accept children on the root.
          P.destroy(anchor)
          anchor=nil
          saved,borrowed=nil,nil
          c=P.inst('cell')
        end
        if not c then return false end
        local detail=borrowed and strokes[i]
        local ink=detail or n
        if reuse then
          repaintCell(P,c,nil,ink)
          recycled[i]=nil
        else
          P.set(c,'name',ink.name or ink.key)
          applyFields(c,ink,{},detail and origin or parent and nodes[n.mount].pos)
        end
        if borrowed and not detail then spare(c,n,true) end
        if anchor and n.joint then
          local part=joints[n.joint] or {dx=0,dy=0,angle=0,sx=1,sy=1}
          joints[n.joint]=part
          part[#part+1]={ctl=c,x=n.pos[1],y=n.pos[2],angle=n.rot or 0}
        end
        if not anchor and not shown then park(c,n,false) end
        items[i]=c
        if not reuse then stats.created=stats.created+1 end
      end
      return #items==count
    end
    local lastX,lastY,lastScale,lastKey,idle,breath
    local tilt=0
    local function repaint(details)
      if not saved or borrowed==details then return end
      local from,to=saved,strokes
      if not details then from,to=strokes,saved end
      for i=1,#strokes do
        repaintCell(P,items[i],from[i],to[i],details and origin)
      end
      for i=#strokes+1,count do spare(items[i],saved[i],details) end
      borrowed=details
    end
    local function borrow()
      if not saved or #items<count or shown then return false end
      if not P.call(anchor,'SetAsLastSibling') then return false end
      repaint(true)
      P.set(anchor,'name','loan.'..nodes.kind)
      P.call(anchor,'SetAnchoredPosition',link.x+joint.dx,link.y+joint.dy)
      P.call(anchor,'SetLocalRotation',0,0,link.angle+joint.angle)
      P.call(anchor,'SetLocalScale',joint.sx,joint.sy,1)
      joint[#joint+1]=link
      idle,breath=nil,nil
      shown=true
      enable(true)
      return true
    end
    local function unlink()
      for i=#joint,2,-1 do
        if joint[i]==link then table.remove(joint,i) break end
      end
    end
    local function restore()
      if not borrowed then return end
      if shown then unlink() enable(false) shown=false end
      repaint(false)
      P.set(anchor,'name','sheet.'..nodes.kind)
      P.call(anchor,'SetLocalScale',1,1,1)
      P.call(anchor,'SetLocalRotation',0,0,0)
      lastKey,lastScale,tilt=nil,1,0
    end
    local function show(on,layout)
      if on then
        restore()
        if cast then
          if not cast.select(layout) then return false end
        elseif layout then return false end
      elseif cast then cast.suspend() end
      if shown==on then return true end
      if borrowed and not on then unlink() end
      shown=on
      if anchor then
        if not on then P.set(anchor,'name','sheet.'..nodes.kind) end
        P.call(anchor,'SetAnchoredPosition',0,on and 0 or -offset)
        enable(on)
      else for i,c in ipairs(items) do park(c,nodes[i],on) end end
      return true
    end
    local function raise()
      return anchor and P.call(anchor,'SetAsLastSibling')
    end
    local function camera(x,y,k)
      if x~=lastX or y~=lastY then P.call(anchor,'SetAnchoredPosition',x,y) end
      if k~=lastScale then P.call(anchor,'SetLocalScale',k,k,1) end
      lastX,lastY,lastScale=x,y,k
    end
    local function animate(t)
      if not shown or not anchor then return end
      if cast and cast.animate(t) then return end
      if nodes.pose and not flat then nodes.pose(t,move,camera) end
      if idle and (t or breath) then
        breath=t and math.sin(t*2.8+idle*1.71)*.023 or nil
        P.call(anchor,'SetAnchoredPosition',lastX,lastY+(breath or 0)*lastScale*nodes.unit)
      end
    end
    local function place(n)
      restore()
      local x,y,k=n.pos[1],n.pos[2],n.scale
      local idleChanged=idle~=n.idle
      if idleChanged then idle,breath=n.idle,nil end
      local raise=not shown or lastKey~=n.key
      local angle=n.tilt or 0
      if not raise and not idleChanged and lastX==x and lastY==y and lastScale==k and tilt==angle then return end
      if anchor then
        if raise then
          P.set(anchor,'name',n.key..'@'..nodes.kind)
          P.call(anchor,'SetAsLastSibling')
        end
        if k~=lastScale then P.call(anchor,'SetLocalScale',k,k,1) end
        if tilt~=angle then
          P.call(anchor,'SetLocalRotation',0,0,angle)
          tilt=angle
        end
        P.call(anchor,'SetAnchoredPosition',x,y+(breath or 0)*k*(nodes.unit or 0))
        if not shown then enable(true) end
      else
        for i,c in ipairs(items) do
          local v=nodes[i]
          if raise then P.call(c,'SetAsLastSibling') end
          P.call(c,'SetSizeDelta',v.size[1]*k,v.size[2]*k)
          P.call(c,'SetAnchoredPosition',x+v.pos[1]*k,y+v.pos[2]*k)
        end
      end
      shown,lastKey,lastX,lastY,lastScale=true,n.key,x,y,k
    end
    local function dispose()
      if shown and borrowed then unlink() end
      for _,c in pairs(recycled or {}) do P.destroy(c) stats.destroyed=stats.destroyed+1 end
      for i=#items,1,-1 do P.destroy(items[i]) end
      stats.destroyed=stats.destroyed+#items
      if anchor then P.destroy(anchor) end
    end
    -- Two full paintings have the same unparented base, followed by different
    -- rigs. Reuse that base in paint order. Only the articulated tail changes.
    local function replace(nextNodes)
      local keep=nodes.staticCount
      if not keep or keep~=nextNodes.staticCount or not anchor or flat or count~=#items then return false end
      show(false)
      for i=count,keep+1,-1 do P.destroy(items[i]) items[i]=nil end
      stats.destroyed=stats.destroyed+count-keep
      recycled,items,joints=items,{},{}
      nodes,count=nextNodes,#nextNodes
      lastX,lastY,lastScale=nil,nil,nil
      return true
    end
    local function release()
      recycled=nil
      -- Home keeps the original mounted brushes to restore them on return.
      -- Unparented backends still need their local positions.
      if anchor and #items==count then
        if nodes.kind=='home' and nodes.pose and not flat and not cast then
          cast=homeCast(P,nodes,items,joints,move,offset)
        end
        for i=count,1,-1 do nodes[i]=nil end
      end
    end
    local function findJoint(name)
      local part=joints[name]
      if anchor and not flat and part and #part==1 then return part end
    end
    return {step=step,show=show,dispose=dispose,place=place,release=release,animate=animate,
      joint=findJoint,borrow=borrow,raise=raise,replace=replace}
  end
  return R
end

-- Native animation controls are separate from fitted art and hit targets. Keep the
-- same instances across page changes. A click may finish after its button closes.
function M.pulses(P,config)
  local groups,once={},{}
  local hits,seen,scene={},{},nil
  local function stop(v)
    if not v.active then return end
    P.call(v.ctl,'StopAnimation')
    P.call(v.ctl,'SetVisible',false)
    v.active=false
  end
  for _,name in ipairs{'ready','click','line'} do
    local spec=config[name]
    local pool={cursor=0}
    groups[name]=pool
    for i=1,spec.count do
      local ctl=P.inst('pulse')
      if not ctl then break end
      P.call(ctl,'SetVisible',false)
      P.set(ctl,'name','pulse.'..name..i)
      -- Some backends auto-play on assignment. Only enable the sound after priming.
      P.set(ctl,'playSoundEffect',false)
      if Enum and Enum.UIAnimationLayer then P.set(ctl,'layer',Enum.UIAnimationLayer.AboveAllControls) end
      P.call(ctl,'SetSizeDelta',100,100)
      if not P.set(ctl,'animationId',spec.id) then P.destroy(ctl) break end
      P.call(ctl,'StopAnimation')
      P.set(ctl,'playSoundEffect',true)
      pool[i]={ctl=ctl}
    end
    if #pool==0 then break end
  end
  P.log('pulse pools ready/click/line='..#groups.ready..'/'..#(groups.click or {})..'/'..#(groups.line or {}))
  local function play(name,at)
    local pool=groups[name]
    if not pool or #pool==0 then return end
    local spec=config[name]
    pool.cursor=pool.cursor%#pool+1
    local v=pool[pool.cursor]
    local scale=at[3]/spec.span
    if name=='ready' and v.active and v.x==at[1] and v.y==at[2] and v.scale==scale then return end
    stop(v)
    P.call(v.ctl,'SetAnchoredPosition',at[1],at[2])
    P.call(v.ctl,'SetLocalScale',scale,scale,1)
    P.call(v.ctl,'SetVisible',true)
    v.x,v.y,v.scale,v.left,v.active=at[1],at[2],scale,spec.life,true
    local ok=P.call(v.ctl,'PlayAnimation')
    if not ok then stop(v) end
    if not once[name] then
      once[name]=true
      P.log('pulse play id='..spec.id..' ok='..tostring(ok))
    end
  end
  local function stopGroup(name)
    for _,v in ipairs(groups[name] or {}) do stop(v) end
  end
  local R={}
  function R.tap(key) if hits[key] then play('click',hits[key]) end end
  function R.tick(dt)
    for _,pool in pairs(groups) do
      for _,v in ipairs(pool) do
        if v.active and v.left then
          v.left=v.left-dt
          if v.left<=0 then stop(v) end
        end
      end
    end
  end
  function R.show(page,data)
    if page~=scene then
      stopGroup('line')
      scene,seen=page,{}
    end
    hits=data and data.hits or {}
    if data and data.ready then play('ready',data.ready) else stopGroup('ready') end
    local lines=data and data.lines or {}
    for _,at in ipairs(lines) do
      if not seen[at[4]] then play('line',at) end
    end
    seen={}
    for _,at in ipairs(lines) do seen[at[4]]=true end
  end
  return R
end

return M
