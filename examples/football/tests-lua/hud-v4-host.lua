-- Small host for real Lua execution. Coordinates and cursor event handlers are retained for inspection.
HUD = { controls = {}, order = {}, sent = {}, listeners = {}, logs = {}, audio = {}, nextId = 2000 }
local names = { 'hud_title', 'hud_score', 'hud_timer', 'hud_toast', 'hud_state',
  'hud_k1', 'hud_k2', 'hud_k3', 'hud_k4', 'hud_k5', 'hud_k6', 'fk_title', 'fk_status',
  'fk_vx', 'fk_vy', 'fk_vz', 'fk_vs', 'fk_xm', 'fk_xp', 'fk_ym', 'fk_yp', 'fk_zm', 'fk_zp', 'fk_sm', 'fk_sp',
  'fk_p1', 'fk_p2', 'fk_p3', 'fk_p4', 'fk_p5', 'fk_apply', 'fk_clear', 'fk_reset', 'fk_step',
  'fk_az_xm', 'fk_az_xp', 'fk_az_ym', 'fk_az_yp', 'fk_az_zm', 'fk_az_zp', 'fk_az_sm', 'fk_az_sp',
  'fk_az_p1', 'fk_az_p2', 'fk_az_p3', 'fk_az_p4', 'fk_az_p5', 'fk_az_apply', 'fk_az_clear', 'fk_az_reset', 'fk_az_step',
  'fk_kick1', 'fk_kick2', 'fk_kick3', 'fk_kick4', 'fk_kick5', 'fk_kick6', 'hud_plate_template' }
local function move(c, first)
  for i = #HUD.order, 1, -1 do if HUD.order[i] == c then table.remove(HUD.order, i) end end
  table.insert(HUD.order, first and 1 or (#HUD.order + 1), c)
end
local function control(name, kind, prefab)
  local c = { name = name, kind = kind, prefabIndex = prefab, events = {}, text = '', fontSize = 0, fontColor = 0 }
  function c:SetSizeDelta(w, h) self.w, self.h = w, h end
  function c:SetAnchoredPosition(x, y) self.x, self.y = x, y end
  function c:SetAnchorMin(x, y) self.anchorMinX, self.anchorMinY = x, y end
  function c:SetAnchorMax(x, y) self.anchorMaxX, self.anchorMaxY = x, y end
  function c:SetPivot(x, y) self.pivotX, self.pivotY = x, y end
  function c:SetImage(source, id) assert(self.kind == 'image'); self.imageSource, self.imageId = source, id end
  function c:SetAsFirstSibling() move(self, true) end
  function c:SetAsLastSibling() move(self, false) end
  function c:AddCursorEventListener(ev, fn)
    assert(self.kind == 'cursor', 'only cursor areas support pointer listeners')
    self.events[ev] = self.events[ev] or {}; table.insert(self.events[ev], fn)
  end
  -- Official per-type fields are sealed. In particular image/text do not own raycastTarget.
  setmetatable(c, { __newindex = function(t, k, v)
    if k == 'raycastTarget' then assert(kind == 'cursor', 'raycastTarget is cursor-only') end
    if k == 'fontSize' then assert(type(v) == 'number' and v == math.floor(v), 'fontSize requires integer') end
    rawset(t, k, v)
  end })
  HUD.order[#HUD.order + 1] = c
  return c
end
for i, name in ipairs(names) do
  local kind = name == 'hud_plate_template' and 'image' or ((name:find('fk_az_', 1, true) or name:find('fk_kick', 1, true)) and 'cursor' or 'text')
  assert(HUD_ASSET_NAMES[name], 'not in candidate GIL: ' .. name)
  HUD.controls[name] = control(name, kind, i)
end
for name, kind in pairs(HUD_PREPLACED) do HUD.controls[name] = control(name, kind, 0) end
HUD.host = { showCursor = false }
function HUD.host:GetChild(name) return HUD.controls[name] end
function HUD.host:AddKeyEventListener(ev, fn) HUD.listeners[ev] = fn end
script = { object = HUD.host }
HUD.serverHandlers = {}
HUD.pid = 1
function script:RegisterServerSignalHandler(name, fn) HUD.serverHandlers[name] = fn end
function hudPushSeat(seat, wrapped)
  HUD.pid = seat
  local value = function(v) return wrapped and {value=v} or v end
  HUD.serverHandlers.fb_input('fb_input', {value(-100),value(seat)})
  HUD.serverHandlers.fb_force('fb_force', {value(seat),1,0,0,1,value(0)})
end
Enum = { TextHorizontalAlignment = { Left = 'Left', Middle = 'Middle' }, TextVerticalAlignment = { Middle = 'Middle' },
  CustomVariableEntityType = {PlayerSelf='PlayerSelf'}, ImageSource = { StaticReference = 'StaticReference' }, CursorEventType = {}, KeyEventType = {} }
for _, name in ipairs({ 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }) do Enum.CursorEventType[name] = name end
for i = 1, 28 do local name = 'KeyboardCraftspersonKey' .. i .. 'Down'; Enum.KeyEventType[name] = name end
game = {}
function game.GetUICanvasSize() return WIDTH, HEIGHT end
function game.InstantiateClientUIControl() error('layout instances are not registered templates') end
function game.GetGlobalCustomVariableValue() error('PlayerSelf custom reads unavailable in this real-host scenario') end
function game.DestroyClientUIControl() error('preplaced child destruction during host teardown is invalid') end
function game.PlayAudio2D(id) HUD.audio[#HUD.audio + 1] = id end
function game.ServerSignal(name)
  local signal = { name = name, values = {} }
  function signal:AddInt(v) table.insert(self.values, v) end
  function signal:AddFloat(v) table.insert(self.values, v) end
  function signal:SendSignal()
    table.insert(HUD.sent, self)
    if name == 'fb_input' and self.values[1] == 0 and HUD.pid and not HUD.pauseReplies then
      hudPushSeat(HUD.pid)
    elseif name == 'fb_force' and not HUD.pauseReplies then
      HUD.serverHandlers.fb_input('fb_input', {-101, self.values[6]})
    end
  end
  return signal
end
function print(msg) HUD.logs[#HUD.logs + 1] = tostring(msg) end
function hudClick(c, event)
  assert(c, 'missing click control')
  assert(c.x and c.y and c.x > -5000 and c.y > -5000, 'offscreen control cannot receive pointer input')
  for _, fn in ipairs(c.events[event or 'CursorClick'] or {}) do fn() end
end
function hudFindText(value)
  for _, c in ipairs(HUD.order) do if c.kind == 'text' and c.text == value then return c end end
end
local function quote(v) return '"' .. tostring(v):gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '') .. '"' end
function hudExport()
  local arr = {}
  for _, c in ipairs(HUD.order) do
    if c.x and c.y and c.x > -5000 and c.y > -5000 then
      arr[#arr + 1] = '{"kind":' .. quote(c.kind) .. ',"name":' .. quote(c.name) .. ',"text":' .. quote(c.text) ..
        ',"x":' .. c.x .. ',"y":' .. c.y .. ',"w":' .. (c.w or 0) .. ',"h":' .. (c.h or 0) .. ',"fs":' .. c.fontSize ..
        ',"imageId":' .. (c.imageId or 0) .. ',"color":' .. (c.kind == 'image' and (c.imageColor or 0) or c.fontColor) .. ',"align":' .. quote(c.horizontalAlignment or 'Middle') .. '}'
    end
  end
  return '{"width":' .. WIDTH .. ',"height":' .. HEIGHT .. ',"controls":[' .. table.concat(arr, ',') .. ']}'
end
