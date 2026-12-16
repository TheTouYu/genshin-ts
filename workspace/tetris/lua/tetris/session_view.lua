-- Full-screen scenes pause the local client once, even across guide -> match -> results.
-- A notice leaves play running. The render layer binds cursors only on creation, so a
-- reused player row must look up the latest handler at the time of the click.
local M = {}

function M.new(spec)
  local r, page, modal = spec.render, nil, false
  local callbacks, S = {}, {}
  local windowX, epoch, background, demoActive
  local events = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }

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
    if page ~= name or epoch ~= nextEpoch then
      callbacks = {}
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
    if spec.artRender and background~=nodes.background then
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
    local live = {}
    for _, node in ipairs(nodes) do
      if node.tpl == 'hit' then
        local key = node.key or node.name
        live[key] = true
        bind(node, key)
      end
    end
    for k in pairs(callbacks) do if not live[k] then callbacks[k] = nil end end
    r.apply(nodes)
    -- New demo blocks are created after the button sprites. Bring only the
    -- small foreground back on top in paint order, retaining live input binds.
    if raiseFront then
      local order={}
      for _,node in ipairs(nodes) do order[#order+1]=node.key end
      r.raiseAll(order)
    end
  end

  function S.modal() return modal end
  function S.windowed() return windowX ~= nil end
  function S.page() return page end
  return S
end

return M
