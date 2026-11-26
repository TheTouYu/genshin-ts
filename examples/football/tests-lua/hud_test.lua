-- Standalone Lua 5.3 entry; same actual-script checks as scripts/check-hud.mjs.
-- Run from examples/football: lua tests-lua/hud_test.lua
for _, size in ipairs({ {1280,720}, {1600,900}, {2100,900}, {1997,651} }) do
  WIDTH, HEIGHT = size[1], size[2]
  dofile('tests-lua/hud-v4-host.lua')
  dofile('lua/fb-input.lua')
  OnStart()
  dofile('tests-lua/hud-v4-checks.lua')
  hudCheckInteractions()
  io.write(string.format('HUD %dx%d PASS\n', size[1], size[2]))
  OnDestroy()
end
