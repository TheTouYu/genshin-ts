assert(HUD.host.showCursor == true, 'host cursor gate')
assert(#HUD.sent == 3 and HUD.sent[1].values[2] == 134 and HUD.sent[2].values[2] == 16 and HUD.sent[3].values[2] == 223, 'HUD/keyboard/cursor heartbeats')
assert(HUD.controls.hud_title.text == '训练场')
assert(HUD.controls.hud_score.text == '0 : 0')
assert(HUD.controls.hud_timer.text == '00:00')
assert(HUD.controls.hud_state.text == '', 'no persistent bottom instruction')
assert(HUD.controls.fk_vy.text == '+0')
for _, line in ipairs(HUD.logs) do assert(not line:find('fail', 1, true) and not line:find('hud-miss', 1, true), line) end

-- Inspect every host control, including cursors and empty text boxes, by full bbox intersection.
function hudCheckGeometry(stage)
  local imageArea, cursors = 0, 0
  for _, c in ipairs(HUD.order) do
    if c.x and c.x > -5000 and c.y > -5000 then
      local x, y = c.x + WIDTH/2, HEIGHT/2 - c.y
      local left, right, top, bottom = x-c.w/2, x+c.w/2, y-c.h/2, y+c.h/2
      assert(left >= -1 and right <= WIDTH+1, stage .. ' horizontal bounds ' .. c.name)
      assert(top >= -1 and bottom <= HEIGHT+1, stage .. ' vertical bounds ' .. c.name)
      assert(not (right > WIDTH*.30 and left < WIDTH*.70 and bottom > HEIGHT*.20 and top < HEIGHT*.82), stage .. ' central 3D view obstructed by ' .. c.kind .. ' ' .. c.name)
      if c.kind == 'text' then
        assert(c.fontSize == math.floor(c.fontSize), 'official fontSize integer ' .. c.name)
        assert(c.h + .1 >= c.fontSize * 1.45 + 4, 'text height ' .. c.name)
      elseif c.kind == 'image' then imageArea = imageArea + c.w*c.h
      elseif c.kind == 'cursor' then cursors = cursors + 1 end
    end
  end
  if stage == 'folded' then
    assert(cursors == 7, 'folded: six actions and one edge capsule only')
    assert(imageArea / (WIDTH*HEIGHT) < (HEIGHT < 540 and .08 or .04), 'folded image bbox area budget')
    if HEIGHT < 540 then
      for i=1,6 do assert(HUD.controls['fk_kick'..i].h >= 44, 'phone action target at least 44px') end
    end
    assert(HUD.controls.fk_az_apply.x < -5000 and HUD.controls.fk_title.x < -5000, 'folded hides force visuals and hitboxes')
  elseif stage == 'expanded' then assert(cursors == 24, 'expanded: 23 actions and one collapse cursor') end
  return imageArea
end

function hudToggleForce()
  local label = hudFindText('施力 ›') or hudFindText('‹ 收起')
  assert(label, 'force edge capsule')
  for _, c in ipairs(HUD.order) do
    if c.kind == 'cursor' and c.x == label.x and c.y == label.y then hudClick(c); return end
  end
  error('force edge capsule cursor missing')
end

hudCheckGeometry('folded')
-- The view guard must reject all three kinds, including a cursor omitted by old exports.
for _, kind in ipairs({ 'image', 'text', 'cursor' }) do
  for _, c in ipairs(HUD.order) do
    if c.kind == kind and c.x and c.x > -5000 and c.y > -5000 then
      local x, y = c.x, c.y
      c:SetAnchoredPosition(0, 0)
      local ok, err = pcall(function() hudCheckGeometry('guard-probe') end)
      c:SetAnchoredPosition(x, y)
      assert(not ok and tostring(err):find('central 3D view obstructed', 1, true), 'view guard catches ' .. kind)
      break
    end
  end
end
function hudCheckInteractions()
  assert(HUD.controls.fk_az_apply.x < -5000, 'start interaction test folded')
  local beforeReady = #HUD.sent
  HUD.pid = 0
  HUD.listeners.KeyboardCraftspersonKey7Down()
  assert(#HUD.sent == beforeReady, 'unbound seat does not send')
  HUD.pid = 2
  HUD.listeners.KeyboardCraftspersonKey1Down()
  assert(HUD.sent[#HUD.sent].values[2] == 2, 'second player sends its own seat')
  HUD.pid = 1
  -- All keys remain available while their force visual controls are offscreen.
  for i = 1, 9 do
    local before = #HUD.sent
    HUD.listeners['KeyboardCraftspersonKey' .. i .. 'Down']()
    assert(#HUD.sent == before+1 and HUD.sent[#HUD.sent].values[1] == i, 'one signal per folded keyboard key ' .. i)
  end
  assert(not pcall(function() hudClick(HUD.controls.fk_az_apply) end), 'hidden force zone rejects pointer input')
  local last = HUD.controls.hud_k6.text
  HUD.listeners.KeyboardCraftspersonKey23Down()
  assert(HUD.controls.hud_k6.text == last, 'tuning must not replace key 6')
  assert(HUD.controls.hud_state.text:find('105%%'), 'tuning value shown in transient hint')
  hudToggleForce(); hudCheckGeometry('expanded')
  local beforeValue, beforeCount = HUD.controls.fk_vx.text, #HUD.sent
  HUD.pid = 0; hudClick(HUD.controls.fk_az_xp)
  assert(#HUD.sent == beforeCount and HUD.controls.fk_vx.text == beforeValue, 'unbound seat cannot fake a tuning change')
  HUD.pid = 1
  hudClick(HUD.controls.fk_az_p5)
  assert(HUD.controls.fk_vy.text == '+0.25', 'quarter value display must not round to 0.2')
  HUD.listeners.KeyboardCraftspersonKey9Down()
  assert(HUD.controls.fk_vy.text == '+0' and HUD.controls.fk_vs.text == '×1', 'keyboard reset matches pointer reset')
  local keys = { fk_az_xm=31,fk_az_xp=32,fk_az_ym=33,fk_az_yp=34,fk_az_zm=35,fk_az_zp=36,
    fk_az_sm=37,fk_az_sp=38,fk_az_p1=41,fk_az_p2=42,fk_az_p3=43,fk_az_p4=44,fk_az_p5=45,
    fk_az_apply=7,fk_az_clear=8,fk_az_reset=9,fk_az_step=39,
    fk_kick1=1,fk_kick2=2,fk_kick3=3,fk_kick4=4,fk_kick5=5,fk_kick6=6 }
  for zone, key in pairs(keys) do
    local before = #HUD.sent
    hudClick(HUD.controls[zone])
    assert(#HUD.sent == before+1 and HUD.sent[#HUD.sent].values[1] == key, 'one signal per click ' .. zone)
  end
  local hit, before = HUD.controls.fk_az_apply, {}
  for _, c in ipairs(HUD.order) do before[c] = { color=c.imageColor, y=c.y } end
  hudClick(hit, 'CursorEnter')
  local moved = 0
  for c, b in pairs(before) do if c.imageColor ~= b.color and c.y ~= b.y then moved=moved+1 end end
  assert(moved > 0, 'hover changes color and position')
  hudCheckGeometry('expanded')
  hudClick(hit, 'CursorDown'); hudClick(hit, 'CursorExit')
  for c, b in pairs(before) do assert(c.imageColor == b.color and c.y == b.y, 'style restores original geometry') end
  local oldX, oldY = hit.x, hit.y
  hudToggleForce(); hudCheckGeometry('folded')
  hudToggleForce(); assert(hit.x == oldX and hit.y == oldY, 'unfold restores exact hitboxes')
  OnUpdate(61.2); assert(HUD.controls.hud_timer.text == '01:01')
  assert(HUD.controls.hud_state.text == '', 'operation hint expires')
  hudClick(HUD.controls.fk_kick1, 'CursorEnter')
  assert(HUD.controls.hud_state.text:find('抢断', 1, true), 'long kick explanation available on hover')
  OnUpdate(2); assert(HUD.controls.hud_state.text == '', 'hover explanation expires')
  setScore(5,4); assert(HUD.controls.hud_score.text == '5 : 4')
  OnUpdate(3); assert(HUD.controls.hud_toast.text == '')
  local count = #HUD.order
  WIDTH, HEIGHT = 1600, 900; OnUpdate(1.1)
  assert(#HUD.order == count, 'resize must not instantiate or double listeners')
  hudCheckGeometry('expanded'); hudToggleForce(); hudCheckGeometry('folded')
  assert(#HUD.audio > 0, 'click feedback sound')
end
