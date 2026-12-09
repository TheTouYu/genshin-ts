--[[==========================================================================
 tetris/core_fx_run.lua —— 描述贴片的时间窗调度器（纯逻辑，零引擎调用）
 ----------------------------------------------------------------------------
 解决的问题（view_fx.lua 头注释「接线配方」的自动化）：
   view_fx 只回答「这一帧该画什么」（事件 + 时间 → node 数组），render 只回答「怎么建/改/删
   控件」。中间还差一层：**谁每帧把 t 推进、谁在包络归零时把 key 删掉**。main.lua 若自己写
   这段，消行/碰撞/技能三处各写一遍，必然出现「despawn 漏一次 = 控件泄漏」「despawn 早一帧 =
   闪白定格」这类只有出图/真机才看得见的 bug。本模块把这段变成可 L0 断言的一层。

 对外 API（spawn/despawn 由调用方注入，本模块不碰引擎）：
   D = M.new{ spawn = function(nodeList), despawn = function(keys), limit? }
   D.add{ tag, dur, make = function(t) -> nodeList } -> id
   D.update(dt) -> { spawned, despawned, active, dropped }
   D.active() -> number            当前活着的时间窗数
   D.clear() -> number             立刻 despawn 全部窗口，返回 despawn 次数
   D.peek(id) -> table | nil       调试：{ id, tag, t, dur, keys, spawns }
   D.dropped() -> number           累计被拒绝/丢弃的窗口数

 语义（**逐条写死，测试逐条断言**）：
   · add 只登记，**不调 make / 不 spawn**：view_fx 的包络在 t=0 恒为 0（env(0)=0 → 空节点表），
     首帧交给第一次 update（t=dt）才有东西可画；也避免「t=0 空表 → 下一帧非空表」被当成
     key 漂移误杀（见下）。
   · update：t += dt；t < dur ⇒ make(t) → spawn(list)；t >= dur ⇒ despawn(最后一帧的 key)
     **恰好一次**，窗口移除；之后再也不碰该窗口（不会二次 despawn）。
   · 大步长跳过整个窗口（第一次 update 就 t>=dur）：没有画过 ⇒ 不 spawn、不 despawn。

 三条防御（运行期一律不抛错，只计数 dropped）：
   ① **key 漂移**：同一窗口前后两帧 make 返回的 key 集合必须一致（render.spawn 靠 key 识别
      「同一批控件」，key 一变旧控件就没人删）。集合变了 ⇒ 用上一帧的 key 把窗口收掉、
      dropped+1、不再重试。
   ② **make 异常 / 返回非表 / 节点没有 key / 一帧里 key 重复** ⇒ 同上拒绝整窗。
   ③ **上限**：活跃窗口数达到 limit 时丢**最老**的窗口（先 despawn 再 dropped+1）。
      默认 12（一次特效一窗；对局屏最多 4 对同时消行，留足余量）。出图场景收到 3。

 两个刻意的设计（别按「更顺手」改掉）：
   · **空节点表不算漂移**：make 返回 {} 表示「本帧无可画」（view_fx 在 env<=0.004 时就这样，
     典型是 dt=0 的首帧）——此时不 spawn、不更新 lastKeys，等下一个非空帧再与最后一组
     非空 key 比对。否则 dt=0 那一帧会把正常窗口误杀。
   · **despawn 只用最后一帧的 key**：不在结束帧重新调 make（t>=dur 时 view_fx 返回 {}，调了
     也拿不到 key），也不做全量扫描——render.despawn 只删给定 key，漏了就泄漏。

 计数口径：update 返回的 spawned/despawned 是**调用次数**（本帧调了几次 spawn/despawn），
 不是节点数；active 是处理完本帧后的活跃窗口数；dropped 是**累计**被拒绝/丢弃的窗口数
 （clear 不重置它——它是「这段会话丢过几窗」的账）。

 契约：Lua 5.3；不 require 其它 tetris 模块；不打印；不碰引擎全局；
       chunk 顶层只有表与函数；spawn/despawn 只在 update/add/clear 里调用。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-mpfx-run'
M.LIMIT = 12

local function callable(f) return type(f) == 'function' end

-- 取节点表的 key 数组（原值，despawn 要原样交回 render）+ 规范化集合（跨帧比对用）。
-- 失败返回 nil + 原因字符串；本模块只把它折算成 dropped，不向上抛。
local function keyList(list)
  local keys, set = {}, {}
  -- 稀疏表守卫（2026-12-07 复核建议 6）：#list 对带空洞的数组会给出错误长度（可能 0），
  -- 那样会静默生成 0 个 key、控件永远删不掉。先数键再比长度，稀疏直接判无效。
  local n = #list
  local cnt = 0
  for k in pairs(list) do
    if type(k) ~= 'number' then return nil, nil, 'non-array-key' end
    cnt = cnt + 1
  end
  if cnt ~= n then return nil, nil, 'sparse-list' end
  for i = 1, n do
    local n = list[i]
    if type(n) ~= 'table' then return nil, nil, 'node-not-table:' .. i end
    local k = n.key
    if k == nil then k = n.name end
    if k == nil then return nil, nil, 'node-no-key:' .. i end
    local tk = type(k)
    if tk ~= 'string' and tk ~= 'number' then return nil, nil, 'node-bad-key:' .. i end
    local canon = tk .. ':' .. tostring(k)
    if set[canon] then return nil, nil, 'dup-key:' .. tostring(k) end
    set[canon] = true
    keys[#keys + 1] = k            -- 保留原值（number key 也必须原样删）
  end
  return keys, set
end

local function sameSet(a, b)
  local n = 0
  for k in pairs(a) do
    n = n + 1
    if not b[k] then return false end
  end
  for _ in pairs(b) do n = n - 1 end
  return n == 0
end

M.new = function(spec)
  spec = spec or {}
  local spawn = spec.spawn
  local despawn = spec.despawn
  if not callable(spawn) then error('core_fx_run: 需要 spec.spawn = function(nodeList)', 2) end
  if not callable(despawn) then error('core_fx_run: 需要 spec.despawn = function(keys)', 2) end
  local limit = tonumber(spec.limit) or M.LIMIT
  if limit < 1 then limit = 1 end
  limit = math.floor(limit)

  local D = {}
  local wins = {}      -- 按登记顺序（最老在前）
  local nextId = 1
  local dropped = 0

  -- 收掉一个已登记窗口：有画过就把最后那批 key 交回 render；返回 despawn 次数（0/1）
  -- pcall 护栏（2026-12-07 复核建议 6）：spawn/despawn 是调用方注入的回调，抛错不能穿透
  -- 调度器（main.lua 一处抛错会中断整段更新）。抛错时记一次 dropped 并把窗口收掉。
  local function retire(w)
    if not w.keys then return 0 end
    local ok, err = pcall(despawn, w.keys)
    if not ok then dropped = dropped + 1 return 0 end
    return 1
  end

  -- 跨窗口 key 重叠守卫（2026-12-07 复核建议 5）：两个窗口若返回同一批 key（例如两对同时
  -- 消行都用 view_fx 的缺省 keyPrefix），render.spawn 会互相改同一批控件、先结束的窗口
  -- despawn 会把另一窗的控件删掉（下一帧重建 = 闪一帧）。新窗口一旦发现自己的 key 集合与
  -- 任何在活窗口重叠，就拒绝新窗口（dropped+1），不污染已经在画的旧窗口。
  local function overlapsOthers(w, set)
    for i = 1, #wins do
      local o = wins[i]
      if o.id ~= w.id and o.set then
        for k in pairs(set) do
          if o.set[k] then return true end
        end
      end
    end
    return false
  end

  D.add = function(o)
    if type(o) ~= 'table' then dropped = dropped + 1 return nil end
    local dur = tonumber(o.dur)
    -- NaN 走 dur ~= dur（Lua 里 NaN 不等于自己）；非正时长没有可观赏窗口，直接拒绝
    if not dur or dur ~= dur or dur <= 0 then dropped = dropped + 1 return nil end
    if not callable(o.make) then dropped = dropped + 1 return nil end
    -- 上限：先 despawn 最老的，再记 dropped（顺序有语义：泄漏账与丢弃账分开）
    while #wins >= limit do
      local old = table.remove(wins, 1)
      retire(old)
      dropped = dropped + 1
    end
    local w = { id = nextId, tag = o.tag, dur = dur, make = o.make,
      t = 0, keys = nil, set = nil, spawns = 0 }
    nextId = nextId + 1
    wins[#wins + 1] = w
    return w.id
  end

  D.update = function(dt)
    local d = tonumber(dt)
    if not d or d ~= d then d = 0 end
    if d < 0 then d = 0 end
    local res = { spawned = 0, despawned = 0, active = 0, dropped = 0 }
    local i = 1
    while i <= #wins do
      local w = wins[i]
      w.t = w.t + d
      if w.t >= w.dur then
        res.despawned = res.despawned + retire(w)
        table.remove(wins, i)
      else
        local ok, list = pcall(w.make, w.t)
        local keys, set
        if ok and type(list) == 'table' then keys, set = keyList(list) end
        if not ok or type(list) ~= 'table' or not keys then
          -- make 出问题：先把上一帧的控件删掉（不留孤儿），再拒绝整窗
          res.despawned = res.despawned + retire(w)
          dropped = dropped + 1
          table.remove(wins, i)
        elseif #keys == 0 then
          -- 本帧无可画：不 spawn、不更新 keys（见头注释「空节点表不算漂移」）
          i = i + 1
        elseif not w.set and overlapsOthers(w, set) then
          -- 首帧就与别人的 key 撞车：拒绝本窗（还没画过，不用 despawn）
          dropped = dropped + 1
          table.remove(wins, i)
        elseif w.set and not sameSet(w.set, set) then
          -- key 漂移：同一批控件名跨帧变了，旧控件会漏；收掉整窗并记账
          res.despawned = res.despawned + retire(w)
          dropped = dropped + 1
          table.remove(wins, i)
        else
          -- spawn 也走 pcall：回调抛错就收窗（不留半批控件）
          local sok = pcall(spawn, list)
          if not sok then
            dropped = dropped + 1
            table.remove(wins, i)
          else
            res.spawned = res.spawned + 1
            w.keys, w.set = keys, set
            w.spawns = w.spawns + 1
            i = i + 1
          end
        end
      end
    end
    res.active = #wins
    res.dropped = dropped
    return res
  end

  D.active = function() return #wins end

  D.clear = function()
    local n = 0
    for i = #wins, 1, -1 do
      n = n + retire(wins[i])
      wins[i] = nil
    end
    return n
  end

  D.peek = function(id)
    for i = 1, #wins do
      local w = wins[i]
      if w.id == id then
        local keys = nil
        if w.keys then
          keys = {}
          for j = 1, #w.keys do keys[j] = w.keys[j] end
        end
        return { id = w.id, tag = w.tag, t = w.t, dur = w.dur, keys = keys, spawns = w.spawns }
      end
    end
    return nil
  end

  D.dropped = function() return dropped end

  return D
end

return M
