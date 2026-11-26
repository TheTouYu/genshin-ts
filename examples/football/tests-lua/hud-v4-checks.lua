assert(HUD.host.showCursor == true, 'host cursor gate')
assert(#HUD.sent == 3 and HUD.sent[1].values[2] == 134 and HUD.sent[2].values[2] == 16 and HUD.sent[3].values[2] == 223, 'HUD/keyboard/cursor heartbeats')
assert(HUD.controls.hud_title.text == '真实足球  /  训练场')
assert(HUD.controls.hud_score.text == '0 : 0')
assert(HUD.controls.hud_timer.text == '00:00')
assert(HUD.controls.fk_vy.text == '+0')
for _, line in ipairs(HUD.logs) do assert(not line:find('fail', 1, true) and not line:find('hud-miss', 1, true), line) end
for _, c in ipairs(HUD.order) do
  if c.x and c.x > -5000 and c.y > -5000 then
    assert(c.x - c.w / 2 >= -WIDTH / 2 - 1 and c.x + c.w / 2 <= WIDTH / 2 + 1, 'horizontal bounds ' .. c.name)
    assert(c.y - c.h / 2 >= -HEIGHT / 2 - 1 and c.y + c.h / 2 <= HEIGHT / 2 + 1, 'vertical bounds ' .. c.name)
    if c.kind == 'text' then
      assert(c.fontSize == math.floor(c.fontSize), 'official fontSize integer ' .. c.name)
      assert(c.h + 0.1 >= c.fontSize * 1.45 + 4, 'text height ' .. c.name)
    end
  end
end
function hudCheckInteractions()
  for i = 1, 9 do
    local before = #HUD.sent
    HUD.listeners['KeyboardCraftspersonKey' .. i .. 'Down']()
    assert(#HUD.sent == before + 1 and HUD.sent[#HUD.sent].values[1] == i, 'one signal per keyboard key ' .. i)
  end
  local last = HUD.controls.hud_k6.text
  HUD.listeners.KeyboardCraftspersonKey23Down()
  assert(HUD.controls.hud_k6.text == last, 'tuning must not replace key 6')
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
    assert(#HUD.sent == before + 1 and HUD.sent[#HUD.sent].values[1] == key, 'one signal per click ' .. zone)
  end
  local hit = HUD.controls.fk_az_apply
  local normal, before = nil, {}
  for _, c in ipairs(HUD.order) do before[c] = { color = c.imageColor, y = c.y } end
  hudClick(hit, 'CursorEnter')
  local moved = 0
  for c, b in pairs(before) do if c.imageColor ~= b.color and c.y ~= b.y then moved = moved + 1 end end
  assert(moved > 0, 'hover changes color and position')
  hudClick(hit, 'CursorDown'); hudClick(hit, 'CursorExit')
  for c, b in pairs(before) do assert(c.imageColor == b.color and c.y == b.y, 'style restores original geometry') end
  local fold = hudFindText('收起')
  assert(fold, 'fold label')
  local foldHit
  for _, c in ipairs(HUD.order) do if c.kind == 'cursor' and c.x == fold.x and c.y == fold.y then foldHit = c end end
  local oldX, oldY = HUD.controls.fk_az_apply.x, HUD.controls.fk_az_apply.y
  hudClick(foldHit); assert(HUD.controls.fk_az_apply.x < -5000 and hudFindText('展开'), 'fold hides force hitboxes')
  hudClick(foldHit); assert(HUD.controls.fk_az_apply.x == oldX and HUD.controls.fk_az_apply.y == oldY, 'unfold restores hitboxes')
  OnUpdate(61.2); assert(HUD.controls.hud_timer.text == '01:01')
  setScore(5,4); assert(HUD.controls.hud_score.text == '5 : 4')
  OnUpdate(3); assert(HUD.controls.hud_toast.text == '')
  local count = #HUD.order
  WIDTH, HEIGHT = 1600, 900; OnUpdate(1.1)
  assert(#HUD.order == count, 'resize must not instantiate or double listeners')
  for _, c in ipairs(HUD.order) do
    if c.x and c.x > -5000 and c.y > -5000 then
      assert(c.x - c.w/2 >= -WIDTH/2-1 and c.x+c.w/2 <= WIDTH/2+1, 'resize x bounds ' .. c.name)
      assert(c.y - c.h/2 >= -HEIGHT/2-1 and c.y+c.h/2 <= HEIGHT/2+1, 'resize y bounds ' .. c.name)
    end
  end
  assert(#HUD.audio > 0, 'click feedback sound')
end
