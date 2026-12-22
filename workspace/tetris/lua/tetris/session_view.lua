-- Full-screen scenes pause the local client once, even across guide -> match -> results.
-- A notice leaves play running. The render layer binds cursors only on creation, so a
-- reused player row must look up the latest handler at the time of the click.
local M = {}

function M.new(spec)
  local r, page, modal = spec.render, nil, false
  local callbacks, S = {}, {}
  local windowX, epoch, background, companions, demoActive, lastFrame
  local events = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }

  local sheets,shown,revision,loans={},{},nil,{}
  local function fetch(nodes)
    if revision~=nodes.canvas then
      for _,sheet in pairs(sheets) do sheet.dispose() end
      sheets,shown,revision={},{},nodes.canvas
    end
    local sheet=sheets[nodes.kind]
    if not sheet then
      -- Home is primed before its optional detail layers. A flat backend
      -- has no joint to follow and will keep the ordinary sheets instead.
      local loan=loans[nodes.kind]
      local home=sheets.home
      local joint=loan and home and home.joint and home.joint(loan.joint)
      sheet=spec.artRender.sheet(nodes,loan and loan.nodes,joint)
      sheets[nodes.kind]=sheet
    end
    return sheet
  end
  local icons={}
  local function makePlan(custom)
    local p=custom and {'panorama'} or {'scene','opening','home'}
    for _,kind in ipairs{'mist','more','folio','vote','duelArt','emblem'} do p[#p+1]=kind end
    for id=1,8 do p[#p+1]='avatar'..id end
    for id=1,4 do p[#p+1]='detail'..id end
    return p
  end
  local plan=makePlan(false)
  local stage,index,prepared=1,0,0
  local sizeKey,queue,total,painting,paintingCount
  function S.prime(w,h,build,selection)
    if not spec.artRender or not spec.artRender.sheet then return 1 end
    local custom=selection and selection~='default'
    local size=w..'/'..h..(custom and '/panorama' or '')
    if custom and sizeKey==size and painting~=selection then
      local wall=build('panorama')
      local current=sheets.panorama
      if stage>#plan and current and current.replace and current.replace(wall) then
        shown[current]=nil
        background,lastFrame=nil,nil
        prepared=total-paintingCount
        queue[1],stage,index,painting,paintingCount=wall,1,0,selection,#wall
        total=prepared+paintingCount
        assert(total+#plan<=4500,'wallpaper budget exceeded')
      else
        -- Device without hierarchical controls, or an interrupted preload.
        sizeKey='rebuild'
      end
    end
    if sizeKey~=size then
      -- Keep exactly one landscape resident. Retire sprites before dropping
      -- their native parents. Changing the wallpaper never changes the match.
      if sizeKey then
        r.clear()
        if demoActive then spec.demoRender.clear() demoActive=nil end
        for _,old in pairs(sheets) do old.dispose() end
        sheets,shown,revision={},{},nil
      end
      plan=makePlan(custom)
      sizeKey,stage,index,prepared=size,1,0,0
      background,S.poster,companions,icons,lastFrame=nil,nil,nil,{},nil
      queue,total,loans={},0,{}
      for i,kind in ipairs(plan) do
        queue[i]=build(kind)
        total=total+#queue[i]
        if kind=='home' then
          for _,loan in ipairs(queue[i].loans or {}) do
            if loan.kind~='home' and loan.kind~='opening' and loan.kind~='scene' then
              loans[loan.kind]=loan
            end
          end
        end
      end
      -- Include one native anchor per sheet, even when only its children draw.
      painting,paintingCount=selection,#queue[1]
      assert(total+#plan<=(custom and 4500 or 3000),'art budget exceeded: '..(total+#plan))
    end
    if stage>#plan then return 1 end
    local budget=1200
    while budget>0 and stage<=#plan do
      local layer=queue[stage]
      local count=math.min(budget,#layer-index)
      local sheet=fetch(layer)
      local done=sheet.step(count)
      index,budget,prepared=index+count,budget-count,prepared+count
      if done then
        if sheet.release then sheet.release() end
        stage,index=stage+1,0
      elseif index>=#layer then
        error('art preload failed '..layer.kind..' at '..prepared)
      end
    end
    if stage>#plan then
      S.warmCount=spec.artRender.stats().created
      spec.log('art ready sheets='..#plan..' cells='..prepared..' canvas='..size)
      return 1
    end
    return math.min(.99,prepared/math.max(1,total))
  end
  local function present(nodes)
    local nextSheets={}
    local layers={nodes.background,nodes.poster}
    if nodes.underlay then table.insert(layers,1,nodes.underlay) end
    for _,layer in ipairs(layers) do
      local sheet=fetch(layer)
      if not sheet.step(#layer) then
        spec.log('session sheet unavailable '..layer.kind)
        return false
      end
      nextSheets[sheet]=true
    end
    local poster=nodes.poster or nodes.background
    local cast=nodes.companions and sheets.home
    if cast and not nextSheets[cast] then nextSheets[cast]=true else cast=nil end
    for sheet in pairs(shown) do if not nextSheets[sheet] then sheet.show(false) end end
    -- Restore the vote sheet and detach all previous loans before moving a
    -- home joint. Mist was created after home; put the reuse below the cards.
    for _,layer in ipairs(layers) do sheets[layer.kind].show(true) end
    if cast then
      local top=nodes.poster and sheets[nodes.poster.kind]
      if not (cast.raise and cast.raise() and (not top or top.raise and top.raise())
          and cast.show(true,nodes.companions)) then
        cast.show(false)
        nextSheets[cast]=nil
        spec.log('session companions unavailable')
      end
    end
    if poster and poster.kind=='home' and poster.loans then
      -- SetAsLastSibling in paint order, before the demo and foreground.
      for _,loan in ipairs(poster.loans) do
        local sheet=sheets[loan.kind]
        if sheet and not nextSheets[sheet] and sheet.borrow and sheet.borrow() then
          nextSheets[sheet]=true
        end
      end
    end
    shown=nextSheets
    return true
  end

  local function bind(node, key)
    local slot = callbacks[key]
    if not slot then
      slot = { handlers = {} }
      callbacks[key] = slot
      for _, event in ipairs(events) do
        slot.handlers[event] = function(...)
          if callbacks[key] ~= slot then return end
          local fn = slot.current and slot.current[event]
          if fn then return fn(...) end
        end
      end
    end
    if node.on ~= slot.handlers then slot.current = node.on end
    node.cursor, node.on = events, slot.handlers
  end

  function S.draw(name, nodes, full, window)
    -- 周边场景重建后，不能仅凭同名节点 diff 判断邀请仍在最上层。
    local nextEpoch = not full and name and spec.epoch and spec.epoch() or nil
    local switching=page~=name or epoch~=nextEpoch
    if switching then
      lastFrame=nil
      callbacks = {}
      for sheet in pairs(icons) do sheet.show(false) end
      icons={}
      r.clear()
      page, epoch = name, nextEpoch
      spec.log('session screen=' .. tostring(name or 'local'))
    end
    if windowX and not window then
      windowX = nil
      if spec.window then spec.window(false) end
    end
    if full ~= modal then
      modal = full
      if modal then spec.suspend() else spec.resume() end
    end
    if window and window ~= windowX then
      windowX = window
      if spec.window then spec.window(true, windowX) end
    end
    -- Keep the scenic layer resident across gameplay frames. Recreate it before
    -- foreground controls whenever the canvas or the illustration changes.
    if demoActive and (not nodes.demo or background~=nodes.background) then
      spec.demoRender.clear()
      demoActive=nil
    end
    if spec.artRender and spec.artRender.sheet and (nodes.background or next(shown)) then
      if background~=nodes.background or S.poster~=nodes.poster or companions~=nodes.companions then
        -- A panel may replace the poster without changing the page key.
        -- Park its portrait roots before handing them to the home sheet.
        for sheet in pairs(icons) do sheet.show(false) end
        icons={}
        r.clear()
        assert(present(nodes),'art layer not loaded')
        background,S.poster,companions,lastFrame=nodes.background,nodes.poster,nodes.companions,nil
      end
    elseif spec.artRender and background~=nodes.background then
      if background then spec.artRender.clear() end
      r.clear()
      background=nodes.background
      if background then spec.artRender.apply(background) end
    end
    local raiseFront=false
    if nodes.demo and spec.demoRender then
      local created=spec.demoRender.stats().created
      spec.demoRender.apply(nodes.demo)
      raiseFront=demoActive and spec.demoRender.stats().created>created
      demoActive=true
    end
    if not name then return end
    local live,active = {},{}
    for _, node in ipairs(nodes) do
      if node.sprite then
        local sheet=assert(sheets[node.sprite],node.sprite)
        assert(not active[sheet],node.sprite)
        active[sheet]=true
        node.sheet=sheet
      end
      if node.tpl == 'hit' then
        local key = node.key or node.name
        live[key] = true
        bind(node, key)
      end
    end
    for k in pairs(callbacks) do if not live[k] then callbacks[k] = nil end end
    for sheet in pairs(icons) do if not active[sheet] then sheet.show(false) end end
    icons=active
    r.apply(nodes)
    if switching and S.warmCount and stage>#plan then
      spec.log('art switch '..tostring(name)..' new='..(spec.artRender.stats().created-S.warmCount))
    end
    -- New demo blocks are created after the button sprites. Bring only the
    -- small foreground back on top in paint order, retaining live input binds.
    if raiseFront then
      local order={}
      for _,node in ipairs(nodes) do order[#order+1]=node.key end
      r.raiseAll(order)
    end
  end

  -- Advance a few preloaded strokes even on frames that skip the foreground.
  function S.animate(now,fps,still)
    local frame=still and -1 or math.floor(now*fps)
    if frame==lastFrame then return end
    lastFrame=frame
    local t
    if not still then t=frame/fps end
    for sheet in pairs(shown) do if sheet.animate then sheet.animate(t) end end
    for sheet in pairs(icons) do if sheet.animate then sheet.animate(t) end end
  end
  function S.modal() return modal end
  function S.windowed() return windowX ~= nil end
  function S.page() return page end
  return S
end

return M
