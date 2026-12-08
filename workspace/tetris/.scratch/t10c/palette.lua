local ROOT='.'
local function load(p) return assert(loadfile(ROOT..'/'..p))() end
local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local LOBBY = load('lua/tetris/view_lobby.lua')
local S = LOBBY.new { config = CFG, layers = LAY, kit = VKIT.new { layers = LAY }, copy = CFG.COPY }
local function parts(c) local v=c; if v<0 then v=v+4294967296 end
  return (v//16777216)%256,(v//65536)%256,(v//256)%256,v%256 end
local function show(name, base, accent)
  local n = LOBBY.lum(base)
  local h = S.tintColor4 and S.tintColor4(base,'hover',accent) or nil
  print(name, string.format('base lum=%.1f', n))
end
-- 现用的两个函数
local function d(name, base, accent, fn)
  local st = {}
  for _, s in ipairs({'normal','hover','press'}) do
    local c = fn(base, s, accent)
    st[#st+1] = string.format('%s lum=%.1f', s, LOBBY.lum(c))
  end
  print(string.format('%-22s base=%08X accent=%08X  %s', name, base, accent, table.concat(st, ' | ')))
end
local accentCoop = (CFG.MODE_THEME.coop or {}).accent
local pairs_ = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
print('--- 现状（tintColor 不吃 accent）---')
d('vote card(col)', LOBBY.mix(CFG.THEME.card, accentCoop, 0.30), accentCoop, S.tintColor)
d('seat slot(cyan)', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.10), pairs_[1], S.tintColor)
d('ready badge(green)', LOBBY.mix(CFG.THEME.card, CFG.COL_GREEN, 0.34), CFG.COL_GREEN, S.tintColor)
print('--- 按钮族 ---')
for _, s in ipairs({'normal','hover','press'}) do
  local c = S.btnColor(s)
  print(string.format('btn %-7s %08X lum=%.1f', s, c, LOBBY.lum(c)))
end
print('theme.card =', string.format('%08X', CFG.THEME.card), 'gray=', string.format('%08X', CFG.COL_GRAY))
print('accentCoop =', string.format('%08X', accentCoop))
for i=1,4 do print('pair'..i, string.format('%08X', pairs_[i])) end
