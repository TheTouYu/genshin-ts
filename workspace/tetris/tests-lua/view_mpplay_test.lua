--[[==========================================================================
 tests-lua/view_mpplay_test.lua —— 多人对局屏「准备闸」(view_mpplay.lua v2.0) 的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs mpplay
 判据：输出全 PASS、退出码 0。

 v2.0（2026-12-10 用户 5 张批注图裁决）与前版 v1.2 的差别：
   · **不再有大奶油卡**：不画卡片/标题/队友行/进度条/背景，棋盘留给对局屏；
   · 只画三件东西：① 顶部「已就绪胶囊 + 我准备好了按钮」② 底部一行按角色裁剪的操作说明；
   · 焦点不再画方形描边（v1.2 的 mpPlayFocusRim ×4 已删除），只改按钮胶囊填充色；
   · 节点上限 10（非观战）/ 5（观战），热区唯一 hitId=mp.ready。

 本文件钉住的判据（对应任务卡六条纪律）：
   ① 模块契约：纯描述纪律 / 常量与 config 单源 / COPY_KEY 9 键 ↔ M.TEXT / v1.2 卡片 API 已删
   ② 文案单一来源：config.COPY.mp.play 覆盖全部键 / S.copy 优先级 / deepCopy 改文案输出跟着变 /
      局部注入回落 M.TEXT
   ③ model 语义与角色裁剪：role=行动手只写移动/软降/直落，旋转手只写 W/G/Z，1v1 全操作含空格直落，
      观战只写观战文案；myNo→P 号、prepare 计数/越界 clamp、pairIdx→对色、空 model 不崩
   ④ 结构契约：10/5 节点与 key 集合、tpl/layer/role/layout、胶囊几何公式、文字框与配色单源
   ⑤ 三态：normal/focus/hover/press 四色公式与两两不同、normal>focus>hover 亮度单调、
      press>hover>focus 优先级、按下下沉 PRESS_DY×k、焦点零描边（节点数不变）
   ⑥ 热区与回调：唯一热区 / 尺寸≥ UI_KIT 下限 / ⊇ 按钮 / 5 个光标事件只转交 hitId
   ⑦ 观战者：不出按钮与热区（5 节点）
   ⑧ 全矩阵：3 画布 × 2 设备 × 7 model 的 S.lint / V.lint / 画布内 / 文字不裁 / 无红色 / 零重叠
   ⑨ 自检负例：种违规必须被抓（红/超宽/框高不足/小热区/重叠热区/缺 hitId/超预算/不同 layout 重叠）
   ⑩ kit 注入与自建文字节点同形；层序单源；无 kit 也过 lint

 已验证源码基线：lua/tetris/view_mpplay.lua sha256
   a8ae2d9775b2df9612b52625d1556f40072b2ba6d09683750a165039c66e25fe（2026-12-10 12:38 版）

 已知缺口（view/config 侧现状，本文件只登记不修；改 view 时这些断言会提示同步更新）：
   · 模块头注释声称「② 按钮下一行小提示『点按钮或按回车』」，但 gate 实际不出该行：
     M.ROLE.tip / M.FONT.tip / M.COPY_KEY.tip 与 config.COPY.mp.play.hint 均无绘制路径；
     M.COPY_KEY.subtitle 也没有绘制路径（v1.2 副标题遗留）。二者在 config 里仍可解析。
   · 已就绪态按钮（myReady=true）在 hover/focus/press 下填充色恒为绿：三态颜色反馈丢失，
     只有按下仍下沉（用户裁决「焦点只改填充色」在已就绪态失效）。
   · 按下态填充色与对色无关（mix(btnPress, ink, .10)）；pairIdx=2（紫）时按下亮度 220.0
     **高于**常态 217.3，「按下更沉」在该配色下反向。
   · 空 model：pTag='你' 与模板「你是 旋转手 %s」拼出「你是 旋转手 你」（重复用词）。
   · 画布窄于 1280 且高度不足按 1 不缩放时（如 1024×768），hintW=1060 的设计宽度超出画布
     （文字框越界 18 设计单位）；验收矩阵只含 16:9 三画布，4:3 未覆盖。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VNODE = load('lua/tetris/view_node.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local MP = load('lua/tetris/view_mpplay.lua')

local V = VNODE.new { layers = LAY }
local KITI = VKIT.new { layers = LAY }
local S = MP.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }
local SN = MP.new { config = CFG, layers = LAY, copy = CFG.COPY }   -- 不注入 kit

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function chans(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return v // 16777216 % 256, v // 65536 % 256, v // 256 % 256, v % 256
end
local function alphaOf(c) return (chans(c)) end
local function alpha(c)
  local a = chans(c)
  return a
end
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
  return nil
end
local function findText(nodes, s)
  for i = 1, #nodes do if nodes[i].text == s then return nodes[i] end end
  return nil
end
local function countText(nodes, s)
  local n = 0
  for i = 1, #nodes do if nodes[i].text == s then n = n + 1 end end
  return n
end
local function hasCJK(s) return type(s) == 'string' and s:find('[\228-\233]') ~= nil end
local function deepCopy(v)
  if type(v) ~= 'table' then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepCopy(x) end
  return o
end
local function byPrefix(nodes, pre)
  local out = {}
  for i = 1, #nodes do
    if tostring(nodes[i].key):sub(1, #pre) == pre then out[#out + 1] = nodes[i] end
  end
  return out
end
local function hitNodes(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then t[#t + 1] = nodes[i] end end
  return t
end
local function keyList(nodes)
  local t = {}
  for i = 1, #nodes do t[#t + 1] = tostring(nodes[i].key) end
  table.sort(t)
  return t
end
local function keysStr(nodes) return table.concat(keyList(nodes), ',') end
local function keysEqual(nodes, want)
  local got = keyList(nodes)
  if #got ~= #want then return false end
  for i = 1, #want do if got[i] ~= want[i] then return false end end
  return true
end
local function setOf(list)
  local t = {}
  for i = 1, #list do t[list[i]] = true end
  return t
end
local function yOf(nodes, key)
  for i = 1, #nodes do
    if nodes[i].key == key then return nodes[i].pos and nodes[i].pos[2] end
  end
  return nil
end
local function nodeOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end
local function unionRect(list)
  local x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9
  for i = 1, #list do
    local a, b, c, d = V.rect(list[i])
    if a < x0 then x0 = a end
    if b < y0 then y0 = b end
    if c > x1 then x1 = c end
    if d > y1 then y1 = d end
  end
  return x0, y0, x1, y1
end
local function imgSig(n)
  if type(n.image) ~= 'table' then return 'none' end
  return tostring(n.image.s)
end
local function nodeDiff(a, b)
  local d = {}
  local function add(f) d[#d + 1] = f end
  if a.pos[1] ~= b.pos[1] or a.pos[2] ~= b.pos[2] then add('pos') end
  if a.size[1] ~= b.size[1] or a.size[2] ~= b.size[2] then add('size') end
  if a.color ~= b.color then add('color') end
  if a.text ~= b.text then add('text') end
  if a.font ~= b.font then add('font') end
  if a.fcolor ~= b.fcolor then add('fcolor') end
  if a.layer ~= b.layer then add('layer') end
  if a.tpl ~= b.tpl then add('tpl') end
  if a.role ~= b.role then add('role') end
  if a.layout ~= b.layout then add('layout') end
  if a.hitId ~= b.hitId then add('hitId') end
  if a.hitEnabled ~= b.hitEnabled then add('hitEnabled') end
  if a.container ~= b.container then add('container') end
  if imgSig(a) ~= imgSig(b) then add('image') end
  return table.concat(d, '+')
end
local function hasCode(issues, code)
  for i = 1, #issues do if issues[i].code == code then return true end end
  return false
end
local function kOf(W, H)
  local k = math.min(W / MP.BASE.W, H / MP.BASE.H)
  if k < MP.BASE.KMIN then k = MP.BASE.KMIN elseif k > MP.BASE.KMAX then k = MP.BASE.KMAX end
  return k
end
local function gate(model, canvas, device, extra)
  local o = { canvas = canvas or { W = 1600, H = 900 }, device = device }
  if extra then for k, v in pairs(extra) do o[k] = v end end
  return S.gate(model, o)
end

-- ===== 单源色/常量（全部从 config 现算，不抄字面量）=====
local KIT = CFG.NUM.UI_KIT or {}
local UCOL = CFG.NUM.UI_COL or {}
local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
local BAND = MP.mix(CFG.THEME.card, CFG.THEME.gold, 0.14)   -- 奶油淡底（卡色向描金混 14%）
local INK = CFG.THEME.textMain
local SUB = CFG.THEME.textSub
local GREEN = CFG.COL_GREEN
local BTNBG = UCOL.btnBg
local BTNPRESS = UCOL.btnPress
local LAYOUT = MP.LAYOUT
local HIT = MP.HIT

-- ===== model 族（字段以 view_mpplay.gate 读取的为准）=====
local M_MIRROR = { role = 0, myNo = 1, myReady = false, readyCount = 0, total = 2, pairIdx = 0 }
local M_HOST = { role = 1, myNo = 3, myReady = false, readyCount = 1, total = 2, pairIdx = 1 }
local M_READY = { role = 1, myNo = 3, myReady = true, readyCount = 2, total = 2, pairIdx = 1 }
local M_SOLO = { solo = true, role = 1, myNo = 5, myReady = false, readyCount = 1, total = 2, pairIdx = 0 }
local M_SPEC = { spectator = 1, readyCount = 1, total = 2 }
local M_EMPTY = {}
local M_PAIR3 = { role = 0, myNo = 7, pairIdx = 2, total = 4, readyCount = 3 }

local CV = { W = 1600, H = 900 }
local N_MIRROR = gate(M_MIRROR, CV)
local N_HOST = gate(M_HOST, CV)
local N_READY = gate(M_READY, CV)
local N_SOLO = gate(M_SOLO, CV)
local N_SPEC = gate(M_SPEC, CV)
local N_EMPTY = gate(M_EMPTY, CV)
local N_PAIR3 = gate(M_PAIR3, CV)

local KEYS_FULL = { 'mpPlayBtnB', 'mpPlayBtnL', 'mpPlayBtnR', 'mpPlayBtnT', 'mpPlayHintT', 'mpPlayHit',
  'mpPlayStatusPillB', 'mpPlayStatusPillL', 'mpPlayStatusPillR', 'mpPlayStatusT' }
local KEYS_SPEC = { 'mpPlayHintT', 'mpPlayStatusPillB', 'mpPlayStatusPillL', 'mpPlayStatusPillR', 'mpPlayStatusT' }

local CANVAS = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }
local DEVICES = { 'pc', 'mobile' }
local MATRIX = {
  { 'mirror', M_MIRROR }, { 'host', M_HOST }, { 'ready', M_READY }, { 'solo', M_SOLO },
  { 'spec', M_SPEC }, { 'empty', M_EMPTY }, { 'pair3', M_PAIR3 },
}
local roleSet = {}
for _, v in pairs(MP.ROLE) do roleSet[v] = true end

----------------------------------------------------------------------------
-- ① 模块契约：纯描述纪律 / 常量与 config 单源 / 文案点路径 / v1.2 卡片 API 已删
----------------------------------------------------------------------------
local function sec1()
  ok(type(MP.VERSION) == 'string' and MP.VERSION:match('^v2%.') ~= nil
    and MP.VERSION:find('mpplay', 1, true) ~= nil,
    '①-1 M.VERSION = v2.x-mpplay（准备闸精简版）', MP.VERSION)
  ok(MP.BASE.W == 1280 and MP.BASE.H == 720 and MP.BASE.KMIN == 1 and MP.BASE.KMAX == 2,
    '①-2 M.BASE = 1280×720 设计板 / k∈[1,2]', tostring(MP.BASE.W) .. 'x' .. tostring(MP.BASE.H))
  ok(MP.HIT.READY == 'mp.ready' and MP.HIT.MIN_W == KIT.MIN_W and MP.HIT.MIN_H == KIT.MIN_H
    and MP.HIT.PRESS_DY == KIT.PRESS_DY,
    '①-3 M.HIT 的命中区下限/下沉量与 config.NUM.UI_KIT 单源（96×56 / 4）',
    tostring(MP.HIT.MIN_W) .. '/' .. tostring(MP.HIT.MIN_H) .. '/' .. tostring(MP.HIT.PRESS_DY))
  local layOK = type(LAYOUT.pillX) == 'number' and type(LAYOUT.pillY) == 'number'
    and type(LAYOUT.pillW) == 'number' and type(LAYOUT.pillH) == 'number'
    and type(LAYOUT.btnX) == 'number' and type(LAYOUT.btnY) == 'number'
    and type(LAYOUT.btnW) == 'number' and type(LAYOUT.btnH) == 'number'
    and type(LAYOUT.hintYPc) == 'number' and type(LAYOUT.hintYMb) == 'number'
    and type(LAYOUT.hintW) == 'number'
  ok(layOK and LAYOUT.pillW > LAYOUT.pillH and LAYOUT.btnW > LAYOUT.btnH
    and LAYOUT.hintYPc < 0 and LAYOUT.hintYMb > 0,
    '①-4 M.LAYOUT：胶囊/按钮/提示的 11 个数值齐全；hintYPc 贴底(<0)、hintYMb 在顶部(>0)')
  local layerOK = true
  for _, name in pairs(MP.LAYER) do
    if type(name) ~= 'string' or LAY.L[name] == nil then layerOK = false end
  end
  ok(layerOK and LAY.order(MP.LAYER.hit) > LAY.order(MP.LAYER.shape),
    '①-5 M.LAYER 三个语义层都取自 view_layers（层序单源），热区层在形状/文字之上',
    tostring(MP.LAYER.shape) .. '/' .. tostring(MP.LAYER.text) .. '/' .. tostring(MP.LAYER.hit))
  ok(MP.STATE.NORMAL == 'normal' and MP.STATE.HOVER == 'hover'
    and MP.STATE.FOCUS == 'focus' and MP.STATE.PRESS == 'press',
    '①-6 M.STATE 四态词表（normal/hover/focus/press）')
  ok(MP.LAYER.shape == 'card' and MP.LAYER.text == 'card' and MP.LAYER.hit == 'touch',
    '①-7 层映射：形状/文字 = card（60），热区 = touch（70）')

  -- v1.2 卡片版 API 已删除：旧测试依赖 M.CARD，v2.0 必须为 nil
  ok(MP.CARD == nil,
    '①-8 v1.2 卡片 API（M.CARD）已删除，不再提供卡片尺寸常量', tostring(MP.CARD))

  local src = assert(io.open(ROOT .. '/lua/tetris/view_mpplay.lua', 'r')):read('a')
  ok(src:find('return%s+M%s*$') ~= nil, '①-9 模块以 return M 结尾（assemble.mjs A2 判据）')
  ok(src:find('require%s*%(') == nil, '①-10 模块里没有 require(（纯描述、不依赖 tetris 模块）')
  ok(src:find('[^%w_]print%s*%(') == nil, '①-11 模块里没有 print(（不往日志写东西）')
  ok(src:find('game%.[A-Za-z_]') == nil, '①-12 模块里没有 game.* 调用（只碰描述层）')

  local keys = MP.leaves(MP.COPY_KEY)
  local texts = MP.leaves(MP.TEXT)
  local nk, nt, missing, badPath, dup = 0, 0, {}, {}, false
  local seen = {}
  for _, path in pairs(keys) do
    nk = nk + 1
    if type(path) ~= 'string' or path:match('^mp%.play%.') == nil then badPath[#badPath + 1] = tostring(path) end
    if seen[path] then dup = true end
    seen[path] = true
    if type(texts[path]) ~= 'string' then missing[#missing + 1] = path end
  end
  for _ in pairs(texts) do nt = nt + 1 end
  ok(nk == 13 and nt == 13, '①-13 M.COPY_KEY 13 条点路径（v2.1 新增 4 条移动端键），M.TEXT 也 13 条（一一对应）',
    nk .. '/' .. nt)
  ok(#missing == 0 and #badPath == 0 and not dup,
    '①-14 COPY_KEY 每条都在 M.TEXT 有缺省、全为 mp.play.* 且不重复（契约不漂）',
    table.concat(missing, ',') .. '|' .. table.concat(badPath, ','))
  ok(S.copy(MP.COPY_KEY.btnReady) == CFG.COPY.mp.play.btnReady
    and S.copy('mp.play.doesNotExist') == nil,
    '①-15 S.copy：注入 config.COPY 后取到同一文案；未知路径返回 nil（不编造）')
  local cfgMiss = {}
  for _, path in pairs(keys) do
    if type(MP.resolve(CFG.COPY, path)) ~= 'string' then cfgMiss[#cfgMiss + 1] = path end
  end
  ok(#cfgMiss == 0, '①-16 config.COPY.mp.play 覆盖全部 13 条文案键（单一来源）',
    table.concat(cfgMiss, ','))
  local leafCount = 0
  for _ in pairs(MP.leaves(MP.COPY_KEY)) do leafCount = leafCount + 1 end
  ok(MP.resolve(CFG.COPY, 'mp.play.btnReady') == CFG.COPY.mp.play.btnReady
    and MP.resolve(CFG.COPY, 'mp.play.nope') == nil
    and leafCount == 13,
    '①-17 M.resolve / M.leaves 工具语义：点路径逐段解析，缺段返回 nil，COPY_KEY 13 叶',
    leafCount)

  local fPc = S.fontOf(10, 1, 'pc')
  local fMb = S.fontOf(10, 1, 'mobile')
  local fK = S.fontOf(MP.FONT.hint, 1.25, 'pc')
  ok(fPc == MP.FONT_MIN.pc and fMb == MP.FONT_MIN.mobile
    and fK == math.floor(MP.FONT.hint * 1.25 + 0.5),
    '①-18 S.fontOf：按 k 缩放 + 设备最小字号夹住（pc 12 / mobile 13）',
    fPc .. '/' .. fMb .. '/' .. fK)
  local hw, hh, gx, gy = S.hitBox(LAYOUT.btnW, LAYOUT.btnH)
  local hw2, hh2 = S.hitBox(80, 40)
  ok(near(hw, LAYOUT.btnW) and near(hh, KIT.MIN_H) and near(gx, 0) and near(gy, (KIT.MIN_H - LAYOUT.btnH) / 2)
    and near(hw2, KIT.MIN_W) and near(hh2, KIT.MIN_H),
    '①-19 S.hitBox：主按钮 250×48 ⇒ 250×56（高度补到下限 56），80×40 ⇒ 96×56（双向补到下限）',
    string.format('%.0fx%.0f / %.0fx%.0f', hw, hh, hw2, hh2))
end
sec1()

----------------------------------------------------------------------------
-- ② 文案单一来源：config.COPY.mp.play 驱动，deepCopy 改文案输出跟着变，局部注入回落
----------------------------------------------------------------------------
local function sec2()
  -- 输出文案逐项 = config 格式化结果（7 条有绘制路径的键）
  ok(textOf(N_HOST, 'mpPlayStatusT') == string.format(CFG.COPY.mp.play.statusFmt, 1, 2),
    '②-1 就绪胶囊文字 = config.statusFmt 填充 readyCount/total', textOf(N_HOST, 'mpPlayStatusT'))
  ok(textOf(N_MIRROR, 'mpPlayBtnT') == CFG.COPY.mp.play.btnReady
    and textOf(N_READY, 'mpPlayBtnT') == CFG.COPY.mp.play.btnCancel,
    '②-2 按钮两态文案 = config.btnReady / btnCancel（未备/已备）',
    tostring(textOf(N_MIRROR, 'mpPlayBtnT')) .. '/' .. tostring(textOf(N_READY, 'mpPlayBtnT')))
  ok(textOf(N_HOST, 'mpPlayHintT') == string.format(CFG.COPY.mp.play.hintHost, 'P3')
    and textOf(N_MIRROR, 'mpPlayHintT') == string.format(CFG.COPY.mp.play.hintMirror, 'P1')
    and textOf(N_SOLO, 'mpPlayHintT') == string.format(CFG.COPY.mp.play.hintSolo, 'P5')
    and textOf(N_SPEC, 'mpPlayHintT') == CFG.COPY.mp.play.spectator,
    '②-3 角色裁剪的 4 条操作说明逐字 = config（hintHost/hintMirror/hintSolo/spectator）',
    tostring(textOf(N_HOST, 'mpPlayHintT')))
  local copyBad = 0
  for _, path in pairs(MP.leaves(MP.COPY_KEY)) do
    if S.copy(path) ~= MP.resolve(CFG.COPY, path) then copyBad = copyBad + 1 end
  end
  ok(copyBad == 0, '②-4 13 条键 S.copy 全部优先取 config.COPY（不取模块缺省）', copyBad)

  -- deepCopy(config) 改 mp.play 文案 → 重建实例 → 输出逐字跟着变
  local cfg2 = deepCopy(CFG)
  local play2 = cfg2.COPY.mp.play
  play2.subtitle = '副标|cfg'
  play2.hintHost = 'H %s|cfg'
  play2.hintMirror = 'M %s|cfg'
  play2.hintSolo = 'S %s|cfg'
  play2.spectator = '观望|cfg'
  play2.statusFmt = '就绪 %d/%d|cfg'
  play2.btnReady = '备|cfg'
  play2.btnCancel = '撤|cfg'
  play2.hint = '提|cfg'
  local S2 = MP.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
  local n2h = S2.gate(M_HOST, { canvas = CV })
  local n2r = S2.gate(M_READY, { canvas = CV })
  local n2m = S2.gate(M_MIRROR, { canvas = CV })
  local n2s = S2.gate(M_SOLO, { canvas = CV })
  local n2v = S2.gate(M_SPEC, { canvas = CV })
  ok(textOf(n2h, 'mpPlayStatusT') == '就绪 1/2|cfg'
    and textOf(n2h, 'mpPlayHintT') == 'H P3|cfg'
    and textOf(n2m, 'mpPlayBtnT') == '备|cfg'
    and textOf(n2r, 'mpPlayBtnT') == '撤|cfg'
    and textOf(n2m, 'mpPlayHintT') == 'M P1|cfg'
    and textOf(n2s, 'mpPlayHintT') == 'S P5|cfg'
    and textOf(n2v, 'mpPlayHintT') == '观望|cfg',
    '②-5 deepCopy(config) 改 7 条绘制文案 ⇒ 胶囊/按钮/4 条操作说明全部跟着变',
    tostring(textOf(n2h, 'mpPlayHintT')) .. '/' .. tostring(textOf(n2h, 'mpPlayStatusT')))

  -- 局部注入：只给一条，其余回落 M.TEXT（迁移期分批补文案不会整屏空白）
  local SP = MP.new { config = CFG, layers = LAY, kit = KITI,
    copy = { mp = { play = { hintMirror = '局部 %s' } } } }
  local nSP = SP.gate(M_MIRROR, { canvas = CV })
  ok(textOf(nSP, 'mpPlayHintT') == '局部 P1'
    and textOf(nSP, 'mpPlayBtnT') == MP.TEXT.mp.play.btnReady
    and textOf(nSP, 'mpPlayStatusT') == string.format(MP.TEXT.mp.play.statusFmt, 0, 2),
    '②-6 局部 copy 注入：给了用给的、没给回落 M.TEXT 缺省',
    tostring(textOf(nSP, 'mpPlayHintT')) .. '/' .. tostring(textOf(nSP, 'mpPlayBtnT')))

  -- 缺省文案本身是完整表：13 条非空字符串（兜底不出现 nil）
  local emptyText = 0
  for path, v in pairs(MP.leaves(MP.TEXT)) do
    if type(v) ~= 'string' or v == '' then emptyText = emptyText + 1 end
  end
  ok(emptyText == 0 and MP.TEXT.mp.play.hint == CFG.COPY.mp.play.hint,
    '②-7 M.TEXT 13 条缺省全为非空字符串（兜底完整）', emptyText)

  -- 登记缺口：config 里 v1.2 遗留的 title 与未落地的 subtitle/tip 都不被任何节点渲染
  local allTexts = {}
  for _, pair in ipairs(MATRIX) do
    local nodes = gate(pair[2], CV)
    for i = 1, #nodes do
      if nodes[i].text then allTexts[nodes[i].text] = true end
    end
  end
  ok(MP.resolve(CFG.COPY, 'mp.play.title') ~= nil
    and textOf(N_MIRROR, 'mpPlayTitleT') == nil
    and countText(N_MIRROR, CFG.COPY.mp.play.title) == 0,
    '②-8 登记缺口：config.mp.play.title 是 v1.2 遗留，v2.0 不画标题（无 mpPlayTitleT 节点）')
  ok(S.copy(MP.COPY_KEY.subtitle) == CFG.COPY.mp.play.subtitle
    and allTexts[CFG.COPY.mp.play.subtitle] == nil,
    '②-9 登记缺口：COPY_KEY.subtitle 可解析但无绘制路径（v1.2 副标题遗留）')
  ok(S.copy(MP.COPY_KEY.tip) == CFG.COPY.mp.play.hint
    and allTexts[CFG.COPY.mp.play.hint] == nil
    and #byPrefix(N_HOST, 'mpPlayTip') == 0,
    '②-10 登记缺口：COPY_KEY.tip（点按钮或按回车）可解析但无绘制路径（模块头注释与实现不一致）')
end
sec2()

----------------------------------------------------------------------------
-- ③ model 语义与角色裁剪：只渲染「本角色」的操作文案；计数/越界/对色/空 model 全防御
----------------------------------------------------------------------------
local function sec3()
  local hostHint = textOf(N_HOST, 'mpPlayHintT') or ''
  local mirrorHint = textOf(N_MIRROR, 'mpPlayHintT') or ''
  local soloHint = textOf(N_SOLO, 'mpPlayHintT') or ''
  local specHint = textOf(N_SPEC, 'mpPlayHintT') or ''

  -- ④ 角色裁剪：行动手只有移动/软降/直落；旋转手只有 W/G/Z；互不越界
  ok(hostHint:find('←→', 1, true) ~= nil and hostHint:find('↓', 1, true) ~= nil
    and hostHint:find('空格', 1, true) ~= nil
    and hostHint:find('W 旋转', 1, true) == nil and hostHint:find('G 暂存', 1, true) == nil
    and hostHint:find('Z 技能', 1, true) == nil,
    '③-1 行动手（role=1）只写移动/软降/空格直落，不写旋转手的 W/G/Z', hostHint)
  ok(mirrorHint:find('W 旋转', 1, true) ~= nil and mirrorHint:find('G 暂存', 1, true) ~= nil
    and mirrorHint:find('Z 技能', 1, true) ~= nil
    and mirrorHint:find('←→', 1, true) == nil and mirrorHint:find('↓', 1, true) == nil
    and mirrorHint:find('空格', 1, true) == nil,
    '③-2 旋转手（role=0）只写 W/G/Z，不写移动/软降/直落', mirrorHint)
  ok(soloHint:find('←→', 1, true) ~= nil and soloHint:find('W 旋转', 1, true) ~= nil
    and soloHint:find('↓', 1, true) ~= nil and soloHint:find('空格', 1, true) ~= nil
    and soloHint:find('G 暂存', 1, true) ~= nil and soloHint:find('Z 技能', 1, true) ~= nil
    and soloHint:find('旋转手', 1, true) == nil and soloHint:find('行动手', 1, true) == nil,
    '③-3 1v1 solo：全操作（含空格直落）且不出现旋转手/行动手分工', soloHint)
  ok(specHint == CFG.COPY.mp.play.spectator and specHint:find('观战', 1, true) ~= nil,
    '③-4 观战者只写观战文案', specHint)

  -- role 字段健壮性（服务端 int / 字符串都见）
  local function hintRole(m) return textOf(S.gate(m, { canvas = CV }), 'mpPlayHintT') end
  ok(hintRole({ role = '1', myNo = 2 }) == string.format(CFG.COPY.mp.play.hintHost, 'P2')
    and hintRole({ role = 2, myNo = 2 }) == string.format(CFG.COPY.mp.play.hintMirror, 'P2')
    and hintRole({ myNo = 2 }) == string.format(CFG.COPY.mp.play.hintMirror, 'P2'),
    '③-5 role 语义：1/"1"=行动手，其他/缺省 = 旋转手', tostring(hintRole({ role = '1', myNo = 2 })))
  -- solo 优先于 role（1v1 每人都全操作）
  ok(hintRole({ solo = '1', role = 1, myNo = 5 }) == string.format(CFG.COPY.mp.play.hintSolo, 'P5')
    and hintRole({ solo = 0, role = 0, myNo = 1 }) == string.format(CFG.COPY.mp.play.hintMirror, 'P1'),
    '③-6 solo 判定先于 role（1v1 全操作），solo=0 回落角色文案')

  -- spectator 判定（true/1 为真；字符串 '0' 与 false 为假）
  local function nSpec(m) return #gate(m, CV) end
  ok(nSpec({ spectator = true }) == #KEYS_SPEC and nSpec({ spectator = 1 }) == #KEYS_SPEC
    and nSpec({ spectator = '0' }) == #KEYS_FULL and nSpec({ spectator = false }) == #KEYS_FULL
    and nSpec({}) == #KEYS_FULL,
    '③-7 spectator 判定：true/1 为真；0/false/缺省为假（不误判观战）')

  -- pTag：myNo>0 ⇒ P 号；否则「你」（不编 P0）
  ok(hintRole({ role = 0, myNo = 3 }):find('P3', 1, true) ~= nil
    and hintRole({ role = 0, myNo = 0 }):find('P0', 1, true) == nil
    and hintRole({ role = 0, myNo = '7' }):find('P7', 1, true) ~= nil
    and hintRole({ role = 0, myNo = -2 }):find('P%-2') == nil,
    '③-8 myNo→pTag：3⇒P3、字符串 7⇒P7、0/负数⇒「你」（不编 P0）',
    tostring(hintRole({ role = 0, myNo = 0 })))

  -- 空 model：安全缺省，不崩；登记「你」重复用词
  ok(#N_EMPTY == #KEYS_FULL
    and textOf(N_EMPTY, 'mpPlayStatusT') == string.format(CFG.COPY.mp.play.statusFmt, 0, 2)
    and textOf(N_EMPTY, 'mpPlayBtnT') == CFG.COPY.mp.play.btnReady
    and textOf(N_EMPTY, 'mpPlayHintT') == string.format(CFG.COPY.mp.play.hintMirror, '你'),
    '③-9 空 model：role/计数/按钮/文案全部安全缺省（不崩、不编数据）',
    tostring(textOf(N_EMPTY, 'mpPlayHintT')))
  ok((textOf(N_EMPTY, 'mpPlayHintT') or ''):find('旋转手 你', 1, true) ~= nil,
    '③-10 登记缺口：空 model 拼出「你是 旋转手 你」（pTag 与模板重复用词）')

  -- 计数：total 缺省 2、总人数下限 1；readyCount 缺省看 myReady；越界 clamp
  ok(textOf(gate({ role = 0 }, CV), 'mpPlayStatusT') == string.format(CFG.COPY.mp.play.statusFmt, 0, 2)
    and textOf(gate({ role = 0, total = 0 }, CV), 'mpPlayStatusT')
      == string.format(CFG.COPY.mp.play.statusFmt, 0, 1)
    and textOf(gate({ role = 0, myReady = true }, CV), 'mpPlayStatusT')
      == string.format(CFG.COPY.mp.play.statusFmt, 1, 2),
    '③-11 total 缺省 2 / 下限 1；readyCount 缺省 = myReady（不会把未准备算成已准备）')
  ok(textOf(gate({ role = 0, total = 2, readyCount = 5 }, CV), 'mpPlayStatusT')
      == string.format(CFG.COPY.mp.play.statusFmt, 2, 2)
    and textOf(gate({ role = 0, total = 2, readyCount = -3 }, CV), 'mpPlayStatusT')
      == string.format(CFG.COPY.mp.play.statusFmt, 0, 2),
    '③-12 readyCount clamp 到 [0,total]（5/2⇒2/2、-3⇒0/2）')

  -- 胶囊底色：全员就绪向绿混，未就绪向对色混（颜色单源 = MP.mix(config)）
  local pillReady = nodeOf(N_READY, 'mpPlayStatusPillB')
  local pillHost = nodeOf(N_HOST, 'mpPlayStatusPillB')
  ok(pillReady.color == MP.mix(BAND, GREEN, 0.45)
    and pillHost.color == MP.mix(BAND, PAIRC[2], 0.30),
    '③-13 胶囊底色：全员就绪=奶油底向绿混 45%，否则向对色混 30%',
    tostring(pillReady.color) .. '/' .. tostring(pillHost.color))
  -- 已就绪但按钮按 myReady 走绿色；未准备仍是模式色
  local btnReady = nodeOf(N_READY, 'mpPlayBtnB')
  local btnHost = nodeOf(N_HOST, 'mpPlayBtnB')
  ok(btnReady.color == MP.mix(BAND, GREEN, 0.45)
    and btnHost.color == MP.mix(BTNBG, PAIRC[2], 0.24),
    '③-14 按钮底色：自己已准备=奶油底向绿混 45%；未准备=btnBg 向对色混 24%',
    tostring(btnReady.color) .. '/' .. tostring(btnHost.color))
  -- 全员就绪但自己没准备：胶囊绿、按钮仍是模式色（两个状态互不串）
  local nAll = gate({ role = 0, myNo = 1, myReady = false, readyCount = 2, total = 2, pairIdx = 0 }, CV)
  ok(nodeOf(nAll, 'mpPlayStatusPillB').color == MP.mix(BAND, GREEN, 0.45)
    and nodeOf(nAll, 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[1], 0.24),
    '③-15 全员就绪但自己未准备：胶囊变绿、按钮保持模式色（状态不串）')
  -- pairIdx clamp 与对色映射
  local function btnColorOfPair(pi)
    return nodeOf(gate({ role = 0, pairIdx = pi }, CV), 'mpPlayBtnB').color
  end
  ok(S.pairColor(1) == PAIRC[1] and S.pairColor(2) == PAIRC[2]
    and S.pairColor(3) == PAIRC[3] and S.pairColor(4) == PAIRC[4]
    and S.pairColor(0) == PAIRC[1],
    '③-16 S.pairColor(1..4) = config 四色（青/橙/紫/绿），0 夹到 1')
  ok(btnColorOfPair(0) == MP.mix(BTNBG, PAIRC[1], 0.24)
    and btnColorOfPair(1) == MP.mix(BTNBG, PAIRC[2], 0.24)
    and btnColorOfPair(2) == MP.mix(BTNBG, PAIRC[3], 0.24)
    and btnColorOfPair(3) == MP.mix(BTNBG, PAIRC[4], 0.24)
    and btnColorOfPair(5) == MP.mix(BTNBG, PAIRC[4], 0.24)
    and btnColorOfPair(-1) == MP.mix(BTNBG, PAIRC[1], 0.24),
    '③-17 pairIdx 0..3 映射四套对色，越界 clamp（5⇒绿、-1⇒青）')
  -- myReady truthy 语义（1/'1' 真；'yes' 假）
  local function labelOf(m) return textOf(gate(m, CV), 'mpPlayBtnT') end
  ok(labelOf({ role = 0, myReady = 1 }) == CFG.COPY.mp.play.btnCancel
    and labelOf({ role = 0, myReady = '1' }) == CFG.COPY.mp.play.btnCancel
    and labelOf({ role = 0, myReady = 'yes' }) == CFG.COPY.mp.play.btnReady,
    '③-18 myReady truthy：1/"1"=已准备（取消准备），"yes"=未准备（我准备好了）')
end
sec3()

----------------------------------------------------------------------------
-- ④ 结构契约与节点清单：10/5 节点、key 集合、tpl/layer/role/layout、胶囊几何
----------------------------------------------------------------------------
local function sec4()
  ok(keysEqual(N_MIRROR, KEYS_FULL) and keysEqual(N_HOST, KEYS_FULL)
    and keysEqual(N_READY, KEYS_FULL) and keysEqual(N_SOLO, KEYS_FULL)
    and keysEqual(N_EMPTY, KEYS_FULL) and keysEqual(N_PAIR3, KEYS_FULL),
    '④-1 非观战 model 的 key 集合恰好 10 个（胶囊 4 + 按钮 4 + 提示 1 + 热区 1）',
    keysStr(N_MIRROR))
  ok(keysEqual(N_SPEC, KEYS_SPEC),
    '④-2 观战者 key 集合恰好 5 个（胶囊 4 + 提示 1，没有按钮/热区）', keysStr(N_SPEC))
  local v12Bad = 0
  local v12Pre = { 'mpPlayCard', 'mpPlayTitle', 'mpPlaySub', 'mpPlayRole', 'mpPlayMate',
    'mpPlayStatusBar', 'mpPlayFocusRim', 'mpPlayBar', 'mpPlayProgress', 'mpPlayTip' }
  for _, pair in ipairs(MATRIX) do
    local nodes = gate(pair[2], CV)
    for i = 1, #nodes do
      for _, pre in ipairs(v12Pre) do
        if tostring(nodes[i].key):sub(1, #pre) == pre then v12Bad = v12Bad + 1 end
      end
    end
  end
  ok(v12Bad == 0, '④-3 不残留 v1.2 卡片版的任何节点前缀（Card/Title/Sub/Role/Mate/Rim/Tip…）', v12Bad)
  ok(#N_MIRROR == #KEYS_FULL and #N_SPEC == #KEYS_SPEC,
    '④-4 节点数：非观战 10 / 观战 5，均 ≤ 模块预算 40',
    #N_MIRROR .. '/' .. #N_SPEC)

  local layerBad, roleBad, layoutBad, tplBad = 0, 0, 0, 0
  for _, list in ipairs({ N_MIRROR, N_HOST, N_READY, N_SOLO, N_PAIR3, N_EMPTY, N_SPEC }) do
    for i = 1, #list do
      local n = list[i]
      if not LAY.L[n.layer] then layerBad = layerBad + 1 end
      if not n.role or not roleSet[n.role] then roleBad = roleBad + 1 end
      if type(n.layout) ~= 'string' or n.layout == '' then layoutBad = layoutBad + 1 end
      if type(n.tpl) ~= 'string' or n.tpl == '' then tplBad = tplBad + 1 end
      if not n.pos or type(n.pos[1]) ~= 'number' or type(n.pos[2]) ~= 'number'
        or not n.size or type(n.size[1]) ~= 'number' or type(n.size[2]) ~= 'number' then
        tplBad = tplBad + 1
      end
    end
  end
  ok(layerBad == 0, '④-5 每个节点的 layer 都取自 view_layers.L（层序单源）', layerBad)
  ok(roleBad == 0, '④-6 每个节点都带合法 role（接线按 role 找节点）', roleBad)
  ok(layoutBad == 0 and tplBad == 0, '④-7 每个节点都带 layout/tpl/pos/size（描述层契约完整）',
    layoutBad .. '/' .. tplBad)

  local seenRole = {}
  for i = 1, #N_MIRROR do seenRole[N_MIRROR[i].role] = true end
  local needRoles = { 'statusPill', 'statusText', 'button', 'buttonText', 'hint', 'hit' }
  local roleMiss = {}
  for _, r in ipairs(needRoles) do
    if not seenRole[MP.ROLE[r]] then roleMiss[#roleMiss + 1] = r end
  end
  ok(#roleMiss == 0, '④-8 关键 role 全部出现（statusPill/statusText/button/buttonText/hint/hit）',
    table.concat(roleMiss, ','))
  local specSeen = {}
  for i = 1, #N_SPEC do specSeen[N_SPEC[i].role] = true end
  ok(specSeen[MP.ROLE.button] == nil and specSeen[MP.ROLE.hit] == nil
    and seenRole[MP.ROLE.tip] == nil,
    '④-9 观战者没有 button/hit role；M.ROLE.tip 当前无绘制路径（登记缺口）')

  local layOK = #byPrefix(N_HOST, 'mpPlayStatusPill') == 3
    and #byPrefix(N_HOST, 'mpPlayBtn') == 4 and #byPrefix(N_HOST, 'mpPlayHint') == 1
    and #byPrefix(N_HOST, 'mpPlayStatusT') == 1 and #byPrefix(N_HOST, 'mpPlayBtnT') == 1
  local layBad = 0
  for i = 1, #N_HOST do
    local n = N_HOST[i]
    local want
    if n.key:sub(1, 12) == 'mpPlayStatus' then want = 'statusPill'
    elseif n.key:sub(1, 9) == 'mpPlayBtn' then want = 'button'
    elseif n.key == 'mpPlayHintT' then want = 'hint'
    elseif n.key == 'mpPlayHit' then want = 'hit.mp.ready' end
    if want and n.layout ~= want then layBad = layBad + 1 end
  end
  ok(layOK and layBad == 0, '④-10 layout 分区：胶囊 statusPill / 按钮 button / 提示 hint / 热区 hit.mp.ready',
    layBad)

  -- 胶囊几何公式：主体 = 宽-高，两端圆 = 高×高，位置对称（全部 ×k）
  local k = kOf(CV.W, CV.H)
  local function pillGeom(nodes, prefix, x, y, w, h)
    local B = nodeOf(nodes, prefix .. 'B')
    local L = nodeOf(nodes, prefix .. 'L')
    local R = nodeOf(nodes, prefix .. 'R')
    local body = math.max(2, w - h)
    return B and L and R
      and near(B.pos[1], x * k) and near(B.pos[2], y * k)
      and near(B.size[1], body * k) and near(B.size[2], h * k)
      and near(L.pos[1], (x - body / 2) * k) and near(R.pos[1], (x + body / 2) * k)
      and near(L.size[1], h * k) and near(L.size[2], h * k)
      and near(R.size[1], h * k) and near(R.size[2], h * k)
      and imgSig(B) == 'none' and imgSig(L) == 'circle' and imgSig(R) == 'circle'
  end
  ok(pillGeom(N_MIRROR, 'mpPlayStatusPill', LAYOUT.pillX, LAYOUT.pillY, LAYOUT.pillW, LAYOUT.pillH),
    '④-11 就绪胶囊 = 中段矩形(宽-高)+左右圆(高×高)，坐标/尺寸全部 ×k',
    string.format('k=%.2f', k))
  ok(pillGeom(N_MIRROR, 'mpPlayBtn', LAYOUT.btnX, LAYOUT.btnY, LAYOUT.btnW, LAYOUT.btnH),
    '④-12 就绪按钮 = 同一条胶囊公式（主体+两圆），坐标/尺寸全部 ×k')

  -- 文字框：宽度=容器宽-内缩、字号=fontOf(设计字号,k,设备)、高度 ≥ 引擎判据
  local stT, btnT, hintT = nodeOf(N_HOST, 'mpPlayStatusT'), nodeOf(N_HOST, 'mpPlayBtnT'),
    nodeOf(N_HOST, 'mpPlayHintT')
  local stNeed, stBest = V.textNeed(stT.text, stT.font, stT.size[1])
  local btNeed, btBest = V.textNeed(btnT.text, btnT.font, btnT.size[1])
  local hiNeed, hiBest = V.textNeed(hintT.text, hintT.font, hintT.size[1])
  ok(near(stT.size[1], (LAYOUT.pillW - 16) * k) and stT.font == S.fontOf(MP.FONT.status, k, 'pc')
    and near(btnT.size[1], (LAYOUT.btnW - 20) * k) and btnT.font == S.fontOf(MP.FONT.btn, k, 'pc')
    and near(hintT.size[1], LAYOUT.hintW * k) and hintT.font == S.fontOf(MP.FONT.hint, k, 'pc'),
    '④-13 文字框宽 = 胶囊/按钮宽-内缩、提示=hintW；字号走 S.fontOf(设计字号,k,设备)',
    string.format('%d/%d/%d', stT.font, btnT.font, hintT.font))
  ok(stBest <= stT.size[1] + 0.01 and stT.size[2] + 0.01 >= stNeed
    and btBest <= btnT.size[1] + 0.01 and btnT.size[2] + 0.01 >= btNeed
    and hiBest <= hintT.size[1] + 0.01 and hintT.size[2] + 0.01 >= hiNeed,
    '④-14 三行文字都不超宽、框高 ≥ 1.45×字号+4（引擎判据，不会整条不画）',
    string.format('hint need %.1fx%.1f got %.1fx%.1f', hiBest, hiNeed, hintT.size[1], hintT.size[2]))
  ok(stT.fcolor == INK and btnT.fcolor == UCOL.btnText and hintT.fcolor == SUB,
    '④-15 文字颜色单源：胶囊=THEME.textMain、按钮=UI_COL.btnText、提示=THEME.textSub')

  -- v2.0 核心回归：没有整屏/大卡遮挡棋盘
  local shapeCount, areaSum = 0, 0
  local coverCenter = 0
  for i = 1, #N_HOST do
    local n = N_HOST[i]
    if n.tpl == 'cell' and n.color ~= nil then
      shapeCount = shapeCount + 1
      areaSum = areaSum + n.size[1] * n.size[2]
      local x0, y0, x1, y1 = V.rect(n)
      if x0 <= 0 and x1 >= 0 and y0 <= 0 and y1 >= 0 then coverCenter = coverCenter + 1 end
    end
  end
  local ratio = areaSum / (CV.W * CV.H)
  ok(shapeCount == 6 and coverCenter == 0 and ratio < 0.05,
    '④-16 v2.0 不挡棋盘：实心件只有 6 个胶囊片，总面积 < 画布 5%，中心 (0,0) 无覆盖',
    string.format('%d shapes / %.1f%%', shapeCount, ratio * 100))
  local maxShapeW = 0
  for i = 1, #N_HOST do
    if N_HOST[i].tpl == 'cell' and N_HOST[i].size[1] > maxShapeW then maxShapeW = N_HOST[i].size[1] end
  end
  ok(maxShapeW < CV.W / 2, '④-17 单个实心件宽度 < 画布一半（不是卡片/面板）',
    string.format('%.1f', maxShapeW))

  -- 交互节点：只有热区一个；hitEnabled=true；其余节点无 on/cursor
  local interBad = 0
  for i = 1, #N_HOST do
    local n = N_HOST[i]
    local inter = n.on ~= nil or n.cursor ~= nil
    if n.key == 'mpPlayHit' then
      if not inter or n.hitEnabled ~= true then interBad = interBad + 1 end
    else
      if inter or n.hitEnabled ~= nil then interBad = interBad + 1 end
    end
  end
  ok(interBad == 0, '④-18 唯一交互节点 = mpPlayHit（hitEnabled=true），其余节点都不绑事件', interBad)
end
sec4()

----------------------------------------------------------------------------
-- ⑤ 三态：四色公式 / 亮度单调 / 优先级 / 按下下沉 / 焦点零描边
----------------------------------------------------------------------------
local function sec5()
  local function screens(pi, st)
    local m = { role = 0, myNo = 1, myReady = false, readyCount = 0, total = 2, pairIdx = pi }
    local o = { canvas = CV }
    if st == 'focus' then o.focus = HIT.READY
    elseif st == 'hover' then o.hover = HIT.READY
    elseif st == 'press' then o.press = HIT.READY end
    return S.gate(m, o)
  end
  local function btnColor(nodes) return nodeOf(nodes, 'mpPlayBtnB').color end
  local allFormula, allDistinct, allMono, allDelta = true, true, true, true
  local worst = ''
  for pi = 0, 3 do
    local accent = PAIRC[pi + 1]
    local nN, nF, nH, nP = screens(pi, 'normal'), screens(pi, 'focus'), screens(pi, 'hover'),
      screens(pi, 'press')
    local cN, cF, cH, cP = btnColor(nN), btnColor(nF), btnColor(nH), btnColor(nP)
    if cN ~= MP.mix(BTNBG, accent, 0.24) or cF ~= MP.mix(BTNBG, accent, 0.34)
      or cH ~= MP.mix(BTNBG, accent, 0.40) then
      allFormula = false
      if worst == '' then worst = 'formula pi=' .. pi end
    end
    if cN == cF or cN == cH or cN == cP or cF == cH or cF == cP or cH == cP then
      allDistinct = false
      if worst == '' then worst = 'distinct pi=' .. pi end
    end
    local lN, lF, lH = MP.lum(cN), MP.lum(cF), MP.lum(cH)
    if not (lN > lF and lF > lH) then
      allMono = false
      if worst == '' then worst = 'mono pi=' .. pi end
    end
    if not ((lN - lH) >= 8 and (lN - lF) >= 2) then
      allDelta = false
      if worst == '' then worst = 'delta pi=' .. pi .. string.format(' %.1f/%.1f', lN - lH, lN - lF) end
    end
  end
  ok(allFormula, '⑤-1 常态/焦点/悬停填充 = mix(UI_COL.btnBg, 对色, 0.24/0.34/0.40)（四套对色全对）', worst)
  ok(allDistinct, '⑤-2 四态填充色两两不同（常态/焦点/悬停/按下）', worst)
  ok(allMono, '⑤-3 亮度单调：常态 > 焦点 > 悬停（四套对色都成立）', worst)
  ok(allDelta, '⑤-4 悬停比常态暗 ≥ 8、焦点比常态暗 ≥ 2（浅底上「看不出来」是踩过的坑）', worst)

  local cPress = btnColor(screens(0, 'press'))
  local pressSame = true
  for pi = 0, 3 do if btnColor(screens(pi, 'press')) ~= cPress then pressSame = false end end
  ok(cPress == MP.mix(BTNPRESS, INK, 0.10) and pressSame,
    '⑤-5 按下填充 = mix(UI_COL.btnPress, textMain, 0.10)，与对色无关（四套同色）', tostring(cPress))

  -- 优先级：press > hover > focus；非 hitId 值不触发
  local m = { role = 0, myNo = 1, pairIdx = 0 }
  local nPrio = S.gate(m, { canvas = CV, press = HIT.READY, hover = HIT.READY, focus = HIT.READY })
  local nHF = S.gate(m, { canvas = CV, hover = HIT.READY, focus = HIT.READY })
  local nBad = S.gate(m, { canvas = CV, focus = 'something.else', press = true })
  ok(btnColor(nPrio) == cPress and near(yOf(nPrio, 'mpPlayBtnB'), (LAYOUT.btnY - KIT.PRESS_DY) * kOf(CV.W, CV.H))
    and btnColor(nHF) == MP.mix(BTNBG, PAIRC[1], 0.40)
    and btnColor(nBad) == MP.mix(BTNBG, PAIRC[1], 0.24),
    '⑤-6 优先级 press>hover>focus（三者同时给按按下态）；非法状态值不误触发')

  -- 按下下沉 = PRESS_DY×k；hover/focus 不下沉；热区不动
  local k = kOf(CV.W, CV.H)
  local nN, nH, nF, nP = screens(0, 'normal'), screens(0, 'hover'), screens(0, 'focus'), screens(0, 'press')
  local sinkOK = true
  for _, key in ipairs({ 'mpPlayBtnB', 'mpPlayBtnL', 'mpPlayBtnR', 'mpPlayBtnT' }) do
    if not near(yOf(nN, key) - yOf(nP, key), KIT.PRESS_DY * k) then sinkOK = false end
    if not near(yOf(nN, key), yOf(nH, key)) or not near(yOf(nN, key), yOf(nF, key)) then sinkOK = false end
  end
  ok(sinkOK, '⑤-7 按下态整颗按钮下沉 PRESS_DY×k（4×k），悬停/焦点不下沉')
  ok(near(nodeOf(nP, 'mpPlayHit').pos[2], LAYOUT.btnY * k)
    and near(nodeOf(nP, 'mpPlayHit').pos[1], LAYOUT.btnX * k),
    '⑤-8 热区不随按下下沉（命中框固定在松开位置，不会点空）')

  -- 焦点只改按钮填充色：其余节点逐字段不变；且不新增描边节点
  local focusBad, changed = 0, {}
  for i = 1, #nN do
    local d = nodeDiff(nN[i], nF[i])
    if d ~= '' then
      if tostring(nN[i].key):sub(1, 9) == 'mpPlayBtn' and (d == 'color') then
        changed[#changed + 1] = nN[i].key
      else
        focusBad = focusBad + 1
      end
    end
  end
  ok(focusBad == 0 and #changed == 3 and #nF == #nN,
    '⑤-9 焦点只改按钮 B/L/R 填充色，其余节点零变化、节点数不变（不再画方形描边）',
    focusBad .. '/' .. #changed)
  local hoverBad = 0
  for i = 1, #nN do
    if nodeDiff(nN[i], nH[i]) ~= '' and tostring(nN[i].key):sub(1, 9) ~= 'mpPlayBtn' then
      hoverBad = hoverBad + 1
    end
  end
  local rimHit = 0
  for _, pair in ipairs(MATRIX) do
    local nodes = gate(pair[2], CV)
    for i = 1, #nodes do if tostring(nodes[i].key):find('[Rr]im') then rimHit = rimHit + 1 end end
  end
  ok(hoverBad == 0 and rimHit == 0, '⑤-10 悬停同样只改按钮色；全矩阵无任何 Rim/描边节点', hoverBad .. '/' .. rimHit)

  -- 登记缺口：已就绪态丢了 hover/focus 颜色反馈（只有按下还下沉）
  local rModel = { role = 1, myNo = 1, myReady = true, readyCount = 1, total = 2, pairIdx = 0 }
  local rN = S.gate(rModel, { canvas = CV })
  local rH = S.gate(rModel, { canvas = CV, hover = HIT.READY })
  local rP = S.gate(rModel, { canvas = CV, press = HIT.READY })
  ok(btnColor(rN) == MP.mix(BAND, GREEN, 0.45) and btnColor(rH) == MP.mix(BAND, GREEN, 0.45)
    and btnColor(rP) == MP.mix(BAND, GREEN, 0.45)
    and near(yOf(rN, 'mpPlayBtnB') - yOf(rP, 'mpPlayBtnB'), KIT.PRESS_DY * k),
    '⑤-11 登记缺口：已就绪态 hover/focus/press 填充色恒为绿（三态色反馈丢失），按下仍有下沉')

  -- 空 model 也出满一屏（不崩）；gate(nil) 同缺省
  ok(#S.gate(nil) == #KEYS_FULL and #S.gate(nil, nil) == #KEYS_FULL,
    '⑤-12 gate(nil)/gate(nil,nil) 安全缺省（空 model 不崩）')
end
sec5()

----------------------------------------------------------------------------
-- ⑥ 热区与回调：唯一 / 尺寸下限 / ⊇ 按钮 / 5 事件只转交 hitId
----------------------------------------------------------------------------
local function sec6()
  local hits = hitNodes(N_HOST)
  local hit = hits[1]
  local k = kOf(CV.W, CV.H)
  ok(#hits == 1 and hit and hit.hitId == HIT.READY and hit.layer == MP.LAYER.hit
    and hit.layout == 'hit.' .. HIT.READY and hit.tpl == 'hit',
    '⑥-1 只有一个热区、hitId=mp.ready、层=touch、layout=hit.mp.ready',
    #hits .. '/' .. tostring(hit and hit.hitId))
  local hw, hh = S.hitBox(LAYOUT.btnW, LAYOUT.btnH)
  ok(hit and near(hit.size[1], hw * k) and near(hit.size[2], hh * k)
    and hit.size[1] + 0.01 >= KIT.MIN_W * k and hit.size[2] + 0.01 >= KIT.MIN_H * k,
    '⑥-2 热区尺寸 = S.hitBox(按钮) × k，且 ≥ UI_KIT 下限 ×k（96×56×k）',
    string.format('%.1fx%.1f', hit and hit.size[1] or -1, hit and hit.size[2] or -1))
  local bx0, by0, bx1, by1 = unionRect(byPrefix(N_HOST, 'mpPlayBtn'))
  local hx0, hy0, hx1, hy1 = V.rect(hit)
  ok(hx0 <= bx0 + 0.51 and hx1 >= bx1 - 0.51 and hy0 <= by0 + 0.51 and hy1 >= by1 - 0.51,
    '⑥-3 热区矩形 ⊇ 按钮可视件（看得见就点得到）',
    string.format('hit %.0f,%.0f~%.0f,%.0f btn %.0f,%.0f~%.0f,%.0f',
      hx0, hy0, hx1, hy1, bx0, by0, bx1, by1))
  local nP = S.gate(M_HOST, { canvas = CV, press = HIT.READY })
  local pb = {}
  for i = 1, #nP do if tostring(nP[i].key):sub(1, 9) == 'mpPlayBtn' then pb[#pb + 1] = nP[i] end end
  local px0, py0, px1, py1 = unionRect(pb)
  local phx0, phy0, phx1, phy1 = V.rect(hitNodes(nP)[1])
  ok(phx0 <= px0 + 0.51 and phx1 >= px1 - 0.51 and phy0 <= py0 + 0.51 and phy1 >= py1 - 0.51,
    '⑥-4 按下态（按钮上浮）热区仍 ⊇ 按钮（不会露出点不到的边）')
  ok(hit.container == true and hit.hitEnabled == true,
    '⑥-5 热区带 container=true（布局重叠判据豁免）且 hitEnabled=true')

  -- 回调：5 个光标事件逐事件转交 hitId
  local got = {}
  local nCb = S.gate(M_MIRROR, { canvas = CV,
    onActivate = function(id) got[#got + 1] = 'click:' .. tostring(id) end,
    onHover = function(id, on) got[#got + 1] = 'hover:' .. tostring(id) .. ':' .. tostring(on) end,
    onPress = function(id, on) got[#got + 1] = 'press:' .. tostring(id) .. ':' .. tostring(on) end })
  local cbh = hitNodes(nCb)[1]
  local kindsOK = cbh and type(cbh.on.CursorClick) == 'function'
    and type(cbh.on.CursorEnter) == 'function' and type(cbh.on.CursorExit) == 'function'
    and type(cbh.on.CursorDown) == 'function' and type(cbh.on.CursorUp) == 'function'
  ok(kindsOK and #cbh.cursor == 5 and cbh.cursor[1] == 'CursorEnter' and cbh.cursor[2] == 'CursorExit'
    and cbh.cursor[3] == 'CursorDown' and cbh.cursor[4] == 'CursorUp' and cbh.cursor[5] == 'CursorClick',
    '⑥-6 给回调时 hit 带 5 个光标事件（Enter/Exit/Down/Up/Click 顺序固定）',
    cbh and table.concat(cbh.cursor, ','))
  if kindsOK then
    cbh.on.CursorClick()
    cbh.on.CursorEnter()
    cbh.on.CursorExit()
    cbh.on.CursorDown()
    cbh.on.CursorUp()
  end
  ok(got[1] == 'click:mp.ready' and got[2] == 'hover:mp.ready:true' and got[3] == 'hover:mp.ready:false'
    and got[4] == 'press:mp.ready:true' and got[5] == 'press:mp.ready:false',
    '⑥-7 回调只转交 hitId（闭包只捕获字符串，hover/press 附布尔值）', table.concat(got, ','))
  local hit0 = hitNodes(N_MIRROR)[1]
  ok(hit0 ~= nil and #hit0.cursor == 0 and next(hit0.on) == nil,
    '⑥-8 不给回调 ⇒ cursor/on 空表（控件仍然出，headless 出图不受影响）')
  ok(#hitNodes(N_SPEC) == 0 and nodeOf(N_SPEC, 'mpPlayHit') == nil,
    '⑥-9 观战者不出热区（不能点）')
end
sec6()

----------------------------------------------------------------------------
-- ⑦ 观战者：只 5 个节点，保留就绪计数，按钮/热区全部不画
----------------------------------------------------------------------------
local function sec7()
  ok(#N_SPEC == 5 and keysEqual(N_SPEC, KEYS_SPEC),
    '⑦-1 观战者只有 5 个节点（胶囊 4 + 操作说明 1）', #N_SPEC)
  ok(textOf(N_SPEC, 'mpPlayHintT') == CFG.COPY.mp.play.spectator
    and textOf(N_SPEC, 'mpPlayStatusT') == string.format(CFG.COPY.mp.play.statusFmt, 1, 2),
    '⑦-2 观战者仍显示已就绪计数，操作说明换成观战文案',
    tostring(textOf(N_SPEC, 'mpPlayStatusT')) .. '/' .. tostring(textOf(N_SPEC, 'mpPlayHintT')))
  ok(#byPrefix(N_SPEC, 'mpPlayBtn') == 0 and #byPrefix(N_SPEC, 'mpPlayHit') == 0,
    '⑦-3 观战者没有按钮件（mpPlayBtn*）也没有热区（mpPlayHit）')
  local nSpecReady = gate({ spectator = 1, myNo = 1, myReady = true, readyCount = 2, total = 2 }, CV)
  ok(#nSpecReady == 5 and textOf(nSpecReady, 'mpPlayHintT') == CFG.COPY.mp.play.spectator,
    '⑦-4 观战者即使 myReady 也不画按钮（观战不参与准备）')
  local bad = 0
  for _, c in ipairs(CANVAS) do
    for _, dev in ipairs(DEVICES) do
      local nodes = gate(M_SPEC, { W = c[1], H = c[2] }, dev)
      if #nodes ~= 5 then bad = bad + 1 end
      if textOf(nodes, 'mpPlayHintT') == nil then bad = bad + 1 end
      if #hitNodes(nodes) ~= 0 then bad = bad + 1 end
      if #S.lint(nodes, { canvas = { W = c[1], H = c[2] } }) > 0 then bad = bad + 1 end
      if #V.lint(nodes) > 0 then bad = bad + 1 end
    end
  end
  ok(bad == 0, '⑦-5 观战者 3 画布 × 2 设备：5 节点 / 有提示 / 无热区 / lint 0', bad)
end

sec7()

----------------------------------------------------------------------------
-- ⑧ 全矩阵：3 画布 × 2 设备 × 7 model
----------------------------------------------------------------------------
local function sec8()
  local countBad, outBad, outKey = 0, 0, nil
  local alphaBad, redBad, wBad, hBad = 0, 0, 0, 0
  local sBad, vBad, ovBad, detail = 0, 0, 0, nil
  for _, pair in ipairs(MATRIX) do
    local name, model = pair[1], pair[2]
    local isSpec = (name == 'spec')
    for _, c in ipairs(CANVAS) do
      local W, H = c[1], c[2]
      local cv = { W = W, H = H }
      for _, dev in ipairs(DEVICES) do
        local nodes = gate(model, cv, dev)
        local wantN = isSpec and #KEYS_SPEC or #KEYS_FULL
        if #nodes ~= wantN then
          countBad = countBad + 1
          if detail == nil then detail = name .. '/' .. W .. ' n=' .. #nodes end
        end
        for i = 1, #nodes do
          local n = nodes[i]
          if not n.container then
            local x0, y0, x1, y1 = V.rect(n)
            if x0 < -W / 2 - 0.01 or x1 > W / 2 + 0.01 or y0 < -H / 2 - 0.01 or y1 > H / 2 + 0.01 then
              outBad = outBad + 1
              if outKey == nil then outKey = name .. '/' .. W .. 'x' .. H .. ' ' .. tostring(n.key) end
            end
          end
          if n.color ~= nil and alpha(n.color) ~= 255 then alphaBad = alphaBad + 1 end
          if n.fcolor ~= nil and alpha(n.fcolor) ~= 255 then alphaBad = alphaBad + 1 end
          if n.color ~= nil and MP.isRed(n.color) then redBad = redBad + 1 end
          if n.fcolor ~= nil and MP.isRed(n.fcolor) then redBad = redBad + 1 end
          if n.text and n.text ~= '' then
            local needH, best = V.textNeed(n.text, n.font or 16, n.size and n.size[1] or 0)
            if best > (n.size and n.size[1] or 0) + 0.01 then
              wBad = wBad + 1
              if detail == nil then detail = name .. ' wide ' .. tostring(n.key) end
            end
            if (n.size and n.size[2] or 0) + 0.01 < needH then
              hBad = hBad + 1
              if detail == nil then detail = name .. ' tall ' .. tostring(n.key) end
            end
          end
        end
        local sIssues = S.lint(nodes, { canvas = cv })
        if #sIssues > 0 then
          sBad = sBad + 1
          if detail == nil then detail = 'S ' .. name .. '/' .. W .. ' ' .. sIssues[1].code .. ' ' .. tostring(sIssues[1].key) end
        end
        local vIssues = V.lint(nodes)
        if #vIssues > 0 then
          vBad = vBad + 1
          if detail == nil then detail = 'V ' .. name .. '/' .. W .. ' ' .. vIssues[1].code .. ' ' .. tostring(vIssues[1].key) end
        end
        for i = 1, #nodes do
          for j = i + 1, #nodes do
            local a, b = nodes[i], nodes[j]
            if not a.container and not b.container and a.layout ~= b.layout
              and a.layout ~= nil and b.layout ~= nil and MP.overlap(a, b) > 0 then
              ovBad = ovBad + 1
              if detail == nil then detail = 'overlap ' .. tostring(a.key) .. ' x ' .. tostring(b.key) end
            end
          end
        end
      end
    end
  end
  ok(countBad == 0, '⑧-1 全矩阵节点数正确（非观战 10 / 观战 5）', countBad .. ' ' .. tostring(detail))
  ok(outBad == 0, '⑧-2 全矩阵非容器节点都在画布内（3 画布 × 2 设备）', outBad .. ' ' .. tostring(outKey))
  ok(alphaBad == 0, '⑧-3 全矩阵形状/文字色 alpha=255（真机 A 通道不可靠，必须不透明预混）', alphaBad)
  ok(redBad == 0, '⑧-4 全矩阵无红色（红字/红形状都不得出现）', redBad)
  ok(wBad == 0 and hBad == 0, '⑧-5 全矩阵文字不超宽、框高够（不会被裁字/整条不画）',
    wBad .. '/' .. hBad .. ' ' .. tostring(detail))
  ok(sBad == 0, '⑧-6 全矩阵 S.lint 0 issue（热区/文字/红色/重叠/预算）', sBad .. ' ' .. tostring(detail))
  ok(vBad == 0, '⑧-7 全矩阵框架 V.lint（L1–L6）0 issue', vBad .. ' ' .. tostring(detail))
  ok(ovBad == 0, '⑧-8 全矩阵不同 layout 的非容器节点零重叠', ovBad .. ' ' .. tostring(detail))

  -- k 缩放与提示位置：设计坐标逐项 ×k；PC 贴底、移动端顶部
  local posBad = 0
  for _, c in ipairs(CANVAS) do
    local k = kOf(c[1], c[2])
    local nPc = gate(M_HOST, { W = c[1], H = c[2] }, 'pc')
    local nMb = gate(M_HOST, { W = c[1], H = c[2] }, 'mobile')
    if not near(nodeOf(nPc, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * k)
      or not near(nodeOf(nPc, 'mpPlayStatusPillB').pos[2], LAYOUT.pillY * k)
      or not near(nodeOf(nPc, 'mpPlayHintT').pos[2], LAYOUT.hintYPc * k)
      or not near(nodeOf(nMb, 'mpPlayHintT').pos[2], LAYOUT.hintYMb * k)
      or not near(nodeOf(nPc, 'mpPlayBtnB').pos[1], LAYOUT.btnX * k) then
      posBad = posBad + 1
    end
  end
  ok(posBad == 0, '⑧-9 设计坐标全部 ×k：胶囊/按钮位置、PC 提示贴底、移动端提示在顶部', posBad)
  local nPcQ = gate(M_HOST, { W = 1600, H = 900 }, 'pc')
  local nMbQ = gate(M_HOST, { W = 1600, H = 900 }, 'mobile')
  ok(yOf(nPcQ, 'mpPlayHintT') < 0 and yOf(nMbQ, 'mpPlayHintT') > 0
    and yOf(nMbQ, 'mpPlayHintT') < yOf(nMbQ, 'mpPlayBtnB'),
    '⑧-10 设备差异只动提示行：PC 在底部（负 y），移动端在按钮下方（正 y 且低于按钮）',
    string.format('%.0f / %.0f', yOf(nPcQ, 'mpPlayHintT'), yOf(nMbQ, 'mpPlayHintT')))
  -- canvas 支持数组形态与缺省
  local nArr = S.gate(M_HOST, { canvas = { 1600, 900 } })
  local nDef = S.gate(M_HOST, {})
  ok(#nArr == #KEYS_FULL and near(yOf(nArr, 'mpPlayHintT'), LAYOUT.hintYPc * 1.25)
    and #nDef == #KEYS_FULL and near(yOf(nDef, 'mpPlayHintT'), LAYOUT.hintYPc * 1.25),
    '⑧-11 canvas 支持数组形态 {W,H}/{1600,900}；缺省 1600×900（与显式一致）')
  -- k 上下界
  local nSmall = S.gate(M_HOST, { canvas = { 800, 600 } })
  local nBig = S.gate(M_HOST, { canvas = { 2560, 1440 } })
  ok(near(nodeOf(nSmall, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * 1)
    and near(nodeOf(nBig, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * 2),
    '⑧-12 k 夹在 [1,2]：800×600⇒1（不缩小到看不清），2560×1440⇒2（不无限放大）')
end
sec8()

----------------------------------------------------------------------------
-- ⑨ 自检负例：种违规必须被抓（判据本身也要有测试）
----------------------------------------------------------------------------
local function sec9()
  local function one(n) return { n } end
  local mRedShape = { key = 'badRed', tpl = 'cell', pos = { 0, 0 }, size = { 10, 10 }, color = CFG.COL_RED }
  ok(hasCode(MP.lint(one(mRedShape)), 'N_RED'), '⑨-1 种一个红框 ⇒ N_RED 抓到（红色红线判据自检）')
  local mRedText = { key = 'badRedT', tpl = 'stext', pos = { 0, 0 }, size = { 100, 30 },
    text = '红字', font = 16, fcolor = CFG.COL_RED }
  ok(hasCode(MP.lint(one(mRedText)), 'N_RED'), '⑨-2 种一条红字 ⇒ N_RED 抓到')
  local mWide = { key = 'badWide', tpl = 'stext', pos = { 0, 0 }, size = { 10, 30 },
    text = '这是一段特别特别长的文字', font = 16, fcolor = INK }
  ok(hasCode(MP.lint(one(mWide)), 'N_TEXT_W'), '⑨-3 种一条超宽字 ⇒ N_TEXT_W 抓到')
  local mShort = { key = 'badShort', tpl = 'stext', pos = { 0, 0 }, size = { 200, 10 },
    text = 'hello', font = 16, fcolor = INK }
  ok(hasCode(MP.lint(one(mShort)), 'N_TEXT_H'), '⑨-4 种一个框高不足的文字 ⇒ N_TEXT_H 抓到')
  local mSmallHit = { key = 'badHit', tpl = 'hit', pos = { 0, 0 }, size = { 20, 20 },
    hitId = 'x', layout = 'hit.x' }
  ok(hasCode(MP.lint(one(mSmallHit)), 'N_HIT_SIZE'), '⑨-5 种一个 20×20 小热区 ⇒ N_HIT_SIZE 抓到（低于 96×56）')
  local mNoId = { key = 'badHitId', tpl = 'hit', pos = { 0, 0 }, size = { 200, 60 }, layout = 'hit.x' }
  ok(hasCode(MP.lint(one(mNoId)), 'N_HIT_ID'), '⑨-6 种一个缺 hitId 的热区 ⇒ N_HIT_ID 抓到')
  local mOvl = {
    { key = 'h1', tpl = 'hit', pos = { 0, 0 }, size = { 100, 60 }, hitId = 'a', layout = 'hit.a' },
    { key = 'h2', tpl = 'hit', pos = { 10, 0 }, size = { 100, 60 }, hitId = 'b', layout = 'hit.b' },
  }
  ok(hasCode(MP.lint(mOvl), 'N_HIT_OVERLAP'), '⑨-7 种两个重叠热区 ⇒ N_HIT_OVERLAP 抓到（同像素两个动作）')
  local many = {}
  for i = 1, 41 do
    many[i] = { key = 'n' .. i, tpl = 'cell', pos = { 0, 0 }, size = { 1, 1 }, color = CFG.THEME.card }
  end
  ok(hasCode(MP.lint(many), 'N_BUDGET'), '⑨-8 种 41 个节点 ⇒ N_BUDGET 抓到（默认预算 40）')
  local twoLayout = {
    { key = 'a', tpl = 'cell', pos = { 0, 0 }, size = { 100, 50 }, color = CFG.THEME.card, layout = 'A' },
    { key = 'b', tpl = 'cell', pos = { 0, 0 }, size = { 100, 50 }, color = CFG.THEME.card, layout = 'B' },
  }
  ok(hasCode(MP.lint(twoLayout), 'N_LAYOUT_OVERLAP'), '⑨-9 种两个不同 layout 的重叠件 ⇒ N_LAYOUT_OVERLAP 抓到')
  -- S.lint 按画布 k 缩放命中区下限：100×60 在 1600×900 下要 ≥120×70
  local midHit = { key = 'midHit', tpl = 'hit', pos = { 0, 0 }, size = { 100, 60 },
    hitId = 'mid', layout = 'hit.mid', container = true }
  ok(#MP.lint(one(midHit)) == 0 and hasCode(S.lint(one(midHit), { canvas = { 1600, 900 } }), 'N_HIT_SIZE'),
    '⑨-10 S.lint 按 k 缩放命中区下限（100×60 在 96×56 版 OK，在 1.25 倍画布上不够）')
  ok(#MP.lint(N_HOST) == 0, '⑨-11 真实一屏直接过 MP.lint（判据不误杀）')
  local bad = 0
  for _, c in ipairs(CANVAS) do
    for _, dev in ipairs(DEVICES) do
      local nodes = gate(M_HOST, { W = c[1], H = c[2] }, dev)
      if #S.lint(nodes, { canvas = { W = c[1], H = c[2] } }) ~= 0 then bad = bad + 1 end
    end
  end
  ok(bad == 0, '⑨-12 真实一屏 3 画布 × 2 设备：S.lint 全 0 issue', bad)
end
sec9()

----------------------------------------------------------------------------
-- ⑩ kit 注入与自建同形 / 无 kit 也过 lint / 层序收口
----------------------------------------------------------------------------
local function sec10()
  local diff, detail = 0, nil
  for _, pair in ipairs(MATRIX) do
    for _, c in ipairs(CANVAS) do
      for _, dev in ipairs(DEVICES) do
        local a = gate(pair[2], { W = c[1], H = c[2] }, dev)
        local b = SN.gate(pair[2], { canvas = { W = c[1], H = c[2] }, device = dev })
        if #a ~= #b then diff = diff + 1 end
        if keysStr(a) ~= keysStr(b) then diff = diff + 1 end
        for i = 1, math.min(#a, #b) do
          if a[i].key ~= b[i].key or a[i].text ~= b[i].text or a[i].font ~= b[i].font
            or a[i].size[1] ~= b[i].size[1] or a[i].size[2] ~= b[i].size[2]
            or a[i].fcolor ~= b[i].fcolor or a[i].role ~= b[i].role
            or a[i].layout ~= b[i].layout or a[i].layer ~= b[i].layer then
            diff = diff + 1
            if detail == nil then detail = pair[1] .. '/' .. c[1] .. '/' .. dev .. ' ' .. tostring(a[i].key) end
          end
        end
      end
    end
  end
  ok(diff == 0, '⑩-1 注入 kit 与自建缺省文字节点同形（key/文字/字号/框/颜色/role/layout 全等）',
    diff .. ' ' .. tostring(detail))
  local snBad = 0
  for _, c in ipairs(CANVAS) do
    for _, dev in ipairs(DEVICES) do
      local nodes = SN.gate(M_HOST, { canvas = { W = c[1], H = c[2] }, device = dev })
      if #S.lint(nodes, { canvas = { W = c[1], H = c[2] } }) ~= 0 then snBad = snBad + 1 end
      if #V.lint(nodes) ~= 0 then snBad = snBad + 1 end
    end
  end
  ok(snBad == 0, '⑩-2 不注入 kit 的实例 3 画布 × 2 设备：S.lint / V.lint 全 0 issue', snBad)
  ok(#hitNodes(SN.gate(M_HOST, { canvas = CV })) == 1
    and keysEqual(SN.gate(M_SPEC, { canvas = CV }), KEYS_SPEC),
    '⑩-3 无 kit 时热区/观战节点集合不变（描述层输出与注入无关）')
  ok(LAY.order(MP.LAYER.hit) > LAY.order(MP.LAYER.shape)
    and LAY.order(MP.LAYER.shape) == LAY.order(MP.LAYER.text),
    '⑩-4 层序：热区(touch) 在 形状/文字(card) 之上（先创建的不压后可点的）')
  -- 清空 model 的 gate 与 kit 组合都不崩
  local okAll = true
  for _, m in ipairs({ M_MIRROR, M_HOST, M_READY, M_SOLO, M_SPEC, M_EMPTY, M_PAIR3 }) do
    if type(S.gate(m, { canvas = CV })) ~= 'table' or type(SN.gate(m, { canvas = CV })) ~= 'table' then
      okAll = false
    end
  end
  ok(okAll, '⑩-5 7 种 model × 两实例（kit / 无 kit）gate 均返回节点数组（不崩）')
end
sec10()

----------------------------------------------------------------------------
print(string.format('\n== view_mpplay_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
