-- 准备闸 v3 回归：角色大字清单逐项打勾、技能实际效果、准备解锁、60 秒倒计时/超时、设备分流。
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
local function alpha(c) return (chans(c)) end
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
  return nil
end
local function countText(nodes, s)
  local n = 0
  for i = 1, #nodes do if nodes[i].text == s then n = n + 1 end end
  return n
end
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
local function btnColor(nodes) return nodeOf(nodes, 'mpPlayBtnB').color end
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
local BAND = MP.mix(CFG.THEME.card, CFG.THEME.gold, 0.14)
local INK = CFG.THEME.textMain
local SUB = CFG.THEME.textSub
local GREEN = CFG.COL_GREEN
local GRAY = CFG.COL_GRAY
local BTNBG = UCOL.btnBg
local BTNPRESS = UCOL.btnPress
local LAYOUT = MP.LAYOUT
local HIT = MP.HIT
local COPY = CFG.COPY.mp.play

-- ===== model 族（v3 字段：nextAction/steps/completed/practiceDone/secondsLeft/fullSeconds/timeout）=====
local HOST_STEPS = { 'left', 'right', 'soft', 'hard' }
local MIRROR_STEPS = { 'rot', 'hold', 'skill1' }
local function model(over)
  local m = {
    role = 1, myNo = 3, myReady = false, readyCount = 1, total = 2, pairIdx = 1,
    steps = { 'left', 'right', 'soft', 'hard' }, completed = 1, nextAction = 'right',
    practiceDone = false, secondsLeft = 45, fullSeconds = 60, timeout = false,
  }
  for k, v in pairs(over or {}) do m[k] = v end
  return m
end
local M_HOST = model()
local M_MIRROR = model { role = 0, myNo = 1, pairIdx = 0, readyCount = 0,
  steps = { 'rot', 'hold', 'skill1' }, completed = 0, nextAction = 'rot' }
local M_READY = model { myReady = true, readyCount = 2, steps = HOST_STEPS, completed = 4,
  nextAction = 'done', practiceDone = true }
local M_UNLOCK = model { readyCount = 1, steps = HOST_STEPS, completed = 4,
  nextAction = 'done', practiceDone = true, secondsLeft = 30 }
local M_DONELOCK = model { steps = HOST_STEPS, completed = 4, nextAction = 'done',
  practiceDone = false }
local M_SOLO = { solo = true, role = 1, myNo = 5, myReady = false, readyCount = 1, total = 2,
  pairIdx = 0, secondsLeft = 60, fullSeconds = 60 }
local M_SPEC = { spectator = 1, readyCount = 1, total = 2 }
local M_EMPTY = {}
local M_PAIR3 = model { role = 0, myNo = 7, pairIdx = 2, total = 4, readyCount = 3,
  steps = { 'rot', 'hold', 'skill1' }, completed = 2, nextAction = 'skill1' }
local M_TIMEOUT = model { steps = HOST_STEPS, completed = 2, nextAction = 'soft',
  practiceDone = false, secondsLeft = 0, timeout = true }

local CV = { W = 1600, H = 900 }
local N_MIRROR = gate(M_MIRROR, CV)
local N_HOST = gate(M_HOST, CV)
local N_READY = gate(M_READY, CV)
local N_UNLOCK = gate(M_UNLOCK, CV)
local N_SOLO = gate(M_SOLO, CV)
local N_SPEC = gate(M_SPEC, CV)
local N_EMPTY = gate(M_EMPTY, CV)
local N_PAIR3 = gate(M_PAIR3, CV)
local N_TIMEOUT = gate(M_TIMEOUT, CV)

local function keysFull(n)
  local t = { 'mpPlayBtnB', 'mpPlayBtnL', 'mpPlayBtnR', 'mpPlayBtnT', 'mpPlayHintT',
    'mpPlayHit', 'mpPlaySkillT', 'mpPlayStatusPillB', 'mpPlayStatusPillL',
    'mpPlayStatusPillR', 'mpPlayStatusT', 'mpPlayTimeT', 'mpPlayTipT', 'mpPlayTitleT' }
  for i = 1, n do t[#t + 1] = 'mpPlayStep' .. i .. 'T' end
  table.sort(t)
  return t
end
local KEYS_FULL = keysFull(4)
local KEYS_MIRROR = keysFull(3)
local KEYS_SOLO = keysFull(0)
local KEYS_SPEC = { 'mpPlayHintT', 'mpPlayStatusPillB', 'mpPlayStatusPillL',
  'mpPlayStatusPillR', 'mpPlayStatusT' }
local CANVAS = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }
local DEVICES = { 'pc', 'mobile' }
local function stepsOf(m)
  if type(m.steps) == 'table' then return #m.steps end
  if m.solo == true or m.solo == '1' then return 0 end
  return (tonumber(m.role) == 1) and 4 or 3
end
local MATRIX = {
  { 'mirror', M_MIRROR }, { 'host', M_HOST }, { 'ready', M_READY }, { 'unlock', M_UNLOCK },
  { 'donelock', M_DONELOCK }, { 'solo', M_SOLO }, { 'spec', M_SPEC }, { 'empty', M_EMPTY },
  { 'pair3', M_PAIR3 }, { 'timeout', M_TIMEOUT },
}
local roleSet = {}
for _, v in pairs(MP.ROLE) do roleSet[v] = true end

---------------------------------------------------------------------------
-- ① 模块契约：纯描述纪律 / 常量与 config 单源 / 文案点路径 / v1.2 卡片 API 已删
---------------------------------------------------------------------------
local function sec1()
  ok(type(MP.VERSION) == 'string' and MP.VERSION:match('^v3%.') ~= nil
    and MP.VERSION:find('mpplay', 1, true) ~= nil,
    '①-1 M.VERSION = v3.x-mpplay（验证式引导版）', MP.VERSION)
  ok(MP.BASE.W == 1280 and MP.BASE.H == 720 and MP.BASE.KMIN == 1 and MP.BASE.KMAX == 2,
    '①-2 M.BASE = 1280×720 设计板 / k∈[1,2]', tostring(MP.BASE.W) .. 'x' .. tostring(MP.BASE.H))
  ok(MP.HIT.READY == 'mp.ready' and MP.HIT.MIN_W == KIT.MIN_W and MP.HIT.MIN_H == KIT.MIN_H
    and MP.HIT.PRESS_DY == KIT.PRESS_DY,
    '①-3 M.HIT 的命中区下限/下沉量与 config.NUM.UI_KIT 单源')
  local needLay = { 'pillX', 'pillY', 'pillW', 'pillH', 'btnX', 'btnY', 'btnW', 'btnH',
    'hintYPc', 'hintYMb', 'hintW', 'colX', 'colW', 'titleY', 'itemY', 'itemStep', 'timeX', 'timeY' }
  local layOK = true
  for _, kk in ipairs(needLay) do if type(LAYOUT[kk]) ~= 'number' then layOK = false end end
  ok(layOK and LAYOUT.pillW > LAYOUT.pillH and LAYOUT.btnW > LAYOUT.btnH
    and LAYOUT.hintYPc < 0 and LAYOUT.hintYMb > 0
    and LAYOUT.colX - LAYOUT.colW / 2 > 152 and LAYOUT.timeX + LAYOUT.colW / 2 < -152
    and LAYOUT.itemStep > 0,
    '①-4 M.LAYOUT：胶囊/按钮/提示/左右列数值齐全；左右列在棋盘(±152)之外', table.concat(needLay, ','))
  local layerOK = true
  for _, name in pairs(MP.LAYER) do
    if type(name) ~= 'string' or LAY.L[name] == nil then layerOK = false end
  end
  ok(layerOK and LAY.order(MP.LAYER.hit) > LAY.order(MP.LAYER.shape),
    '①-5 M.LAYER 三个语义层都取自 view_layers（层序单源），热区层在形状/文字之上')
  ok(MP.STATE.NORMAL == 'normal' and MP.STATE.HOVER == 'hover'
    and MP.STATE.FOCUS == 'focus' and MP.STATE.PRESS == 'press',
    '①-6 M.STATE 四态词表（normal/hover/focus/press）')
  ok(MP.LAYER.shape == 'card' and MP.LAYER.text == 'card' and MP.LAYER.hit == 'touch',
    '①-7 层映射：形状/文字 = card（60），热区 = touch（70）')
  ok(MP.CARD == nil, '①-8 v1.2 卡片 API（M.CARD）已删除', tostring(MP.CARD))
  local src = assert(io.open(ROOT .. '/lua/tetris/view_mpplay.lua', 'r')):read('a')
  ok(src:find('return%s+M%s*$') ~= nil, '①-9 模块以 return M 结尾（assemble.mjs A2 判据）')
  ok(src:find('require%s*%(') == nil, '①-10 模块里没有 require(')
  ok(src:find('[^%w_]print%s*%(') == nil, '①-11 模块里没有 print(')
  ok(src:find('game%.[A-Za-z_]') == nil, '①-12 模块里没有 game.* 调用')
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
  ok(nk == 40 and nt == 40, '①-13 M.COPY_KEY 40 条点路径（v3 新增 10 条），M.TEXT 也 40 条',
    nk .. '/' .. nt)
  ok(#missing == 0 and #badPath == 0 and not dup,
    '①-14 COPY_KEY 每条都在 M.TEXT 有缺省、全为 mp.play.* 且不重复',
    table.concat(missing, ',') .. '|' .. table.concat(badPath, ','))
  ok(S.copy(MP.COPY_KEY.btnReady) == CFG.COPY.mp.play.btnReady
    and S.copy('mp.play.doesNotExist') == nil,
    '①-15 S.copy：注入 config.COPY 后取到同一文案；未知路径返回 nil')
  local cfgMiss = {}
  for _, path in pairs(keys) do
    if type(MP.resolve(CFG.COPY, path)) ~= 'string' then cfgMiss[#cfgMiss + 1] = path end
  end
  ok(#cfgMiss == 0, '①-16 config.COPY.mp.play 覆盖全部 40 条文案键（单一来源）',
    table.concat(cfgMiss, ','))
  ok(MP.resolve(CFG.COPY, 'mp.play.btnReady') == CFG.COPY.mp.play.btnReady
    and MP.resolve(CFG.COPY, 'mp.play.nope') == nil,
    '①-17 M.resolve 点路径逐段解析，缺段返回 nil')
  local fPc = S.fontOf(10, 1, 'pc')
  local fMb = S.fontOf(10, 1, 'mobile')
  local fK = S.fontOf(MP.FONT.hint, 1.25, 'pc')
  ok(fPc == MP.FONT_MIN.pc and fMb == MP.FONT_MIN.mobile
    and fK == math.floor(MP.FONT.hint * 1.25 + 0.5),
    '①-18 S.fontOf：按 k 缩放 + 设备最小字号夹住', fPc .. '/' .. fMb .. '/' .. fK)
  local hw, hh, gx, gy = S.hitBox(LAYOUT.btnW, LAYOUT.btnH)
  local hw2, hh2 = S.hitBox(80, 40)
  ok(near(hw, LAYOUT.btnW) and near(hh, KIT.MIN_H) and near(gx, 0)
    and near(gy, (KIT.MIN_H - LAYOUT.btnH) / 2) and near(hw2, KIT.MIN_W) and near(hh2, KIT.MIN_H),
    '①-19 S.hitBox：主按钮 250×48 ⇒ 250×56，80×40 ⇒ 96×56')
end
sec1()

---------------------------------------------------------------------------
-- ② 文案单一来源：config.COPY.mp.play 驱动，deepCopy 改文案输出跟着变，局部注入回落
---------------------------------------------------------------------------
local function sec2()
  ok(textOf(N_HOST, 'mpPlayStatusT') == string.format(COPY.statusFmt, 1, 2),
    '②-1 就绪胶囊文字 = config.statusFmt 填充 readyCount/total')
  ok(textOf(N_HOST, 'mpPlayBtnT') == COPY.btnLocked
    and textOf(N_UNLOCK, 'mpPlayBtnT') == COPY.btnReady
    and textOf(N_READY, 'mpPlayBtnT') == COPY.btnCancel,
    '②-2 按钮文案：未解锁=btnLocked、已解锁未备=btnReady、已备=btnCancel',
    tostring(textOf(N_HOST, 'mpPlayBtnT')) .. '/' .. tostring(textOf(N_UNLOCK, 'mpPlayBtnT')))
  ok(textOf(N_HOST, 'mpPlayHintT') == string.format(COPY.hintHost, 'P3')
    and textOf(N_MIRROR, 'mpPlayHintT') == string.format(COPY.hintMirror, 'P1')
    and textOf(N_SOLO, 'mpPlayHintT') == string.format(COPY.hintSolo, 'P5')
    and textOf(N_SPEC, 'mpPlayHintT') == COPY.spectator,
    '②-3 角色裁剪的 4 条操作说明逐字 = config')
  local copyBad = 0
  for _, path in pairs(MP.leaves(MP.COPY_KEY)) do
    if S.copy(path) ~= MP.resolve(CFG.COPY, path) then copyBad = copyBad + 1 end
  end
  ok(copyBad == 0, '②-4 40 条键 S.copy 全部优先取 config.COPY（不取模块缺省）', copyBad)
  ok(textOf(N_HOST, 'mpPlayTitleT') == COPY.titleAct
    and textOf(N_MIRROR, 'mpPlayTitleT') == COPY.titleRot
    and textOf(N_SOLO, 'mpPlayTitleT') == COPY.titleSolo,
    '②-5 角色标题 = config.titleAct / titleRot / titleSolo')
  ok(textOf(N_HOST, 'mpPlaySkillT'):gsub('\n', '') == COPY.skillEffect
    and textOf(N_HOST, 'mpPlayTimeT'):gsub('\n', '') == string.format(COPY.timeFmt, 45, 60)
    and textOf(N_TIMEOUT, 'mpPlayTimeT'):gsub('\n', '') == string.format(COPY.timeout, 60),
    '②-6 技能效果（仅插入换行，不截断/不改写）、倒计时、超时文案均取自 config',
    tostring(textOf(N_HOST, 'mpPlaySkillT')))
  local cfg2 = deepCopy(CFG)
  local p2 = cfg2.COPY.mp.play
  p2.statusFmt = '就绪 %d/%d|cfg'
  p2.btnLocked = '锁|cfg'
  p2.btnReady = '备|cfg'
  p2.btnCancel = '撤|cfg'
  p2.hintHost = 'H %s|cfg'
  p2.hintMirror = 'M %s|cfg'
  p2.hintMirrorMobile = 'MM %s|cfg'
  p2.titleAct = 'T|cfg'
  p2.markDone = 'D!'
  p2.markTodo = 'O!'
  p2.skillEffect = 'S|cfg'
  p2.timeFmt = 'R %d/%d|cfg'
  p2.timeout = 'X %d|cfg'
  p2.step_left = 'L|cfg'
  p2.step_soft = 'Sft|cfg'
  p2.stepMobile_soft = 'MSft|cfg'
  p2.stepMobile_skill1 = 'MSkill|cfg'
  p2.done = 'Done|cfg'
  local S2 = MP.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
  local n2h = S2.gate(M_HOST, { canvas = CV })
  local n2u = S2.gate(M_UNLOCK, { canvas = CV })
  local n2r = S2.gate(M_READY, { canvas = CV })
  local n2t = S2.gate(M_TIMEOUT, { canvas = CV })
  local n2m = S2.gate(M_MIRROR, { canvas = CV, device = 'mobile' })
  ok(textOf(n2h, 'mpPlayStatusT') == '就绪 1/2|cfg'
    and textOf(n2h, 'mpPlayBtnT') == '锁|cfg'
    and textOf(n2u, 'mpPlayBtnT') == '备|cfg'
    and textOf(n2r, 'mpPlayBtnT') == '撤|cfg'
    and textOf(n2h, 'mpPlayHintT') == 'H P3|cfg'
    and textOf(n2m, 'mpPlayHintT') == 'MM P1|cfg'
    and textOf(n2h, 'mpPlayTitleT') == 'T|cfg'
    and textOf(n2h, 'mpPlayStep1T') == 'D! L|cfg'
    and textOf(n2h, 'mpPlayStep3T') == 'O! Sft|cfg'
    and textOf(n2m, 'mpPlayStep3T') == 'O! MSkill|cfg'
    and textOf(n2h, 'mpPlaySkillT') == 'S|cfg'
    and textOf(n2h, 'mpPlayTimeT') == 'R 45/60|cfg'
    and textOf(n2t, 'mpPlayTimeT') == 'X 60|cfg'
    and textOf(n2r, 'mpPlayTipT') == 'Done|cfg',
    '②-7 deepCopy(config) 改 16 条文案 ⇒ 标题/清单/技能/倒计时/按钮/说明全部跟着变',
    tostring(textOf(n2h, 'mpPlayStep1T')))
  local SP = MP.new { config = CFG, layers = LAY, kit = KITI,
    copy = { mp = { play = { hintMirror = '局部 %s' } } } }
  local nSP = SP.gate(M_MIRROR, { canvas = CV })
  ok(textOf(nSP, 'mpPlayHintT') == '局部 P1'
    and textOf(nSP, 'mpPlayBtnT') == MP.TEXT.mp.play.btnLocked
    and textOf(nSP, 'mpPlayTitleT') == MP.TEXT.mp.play.titleRot,
    '②-8 局部 copy 注入：给了用给的、没给回落 M.TEXT 缺省')
  local emptyText = 0
  for _, v in pairs(MP.leaves(MP.TEXT)) do
    if type(v) ~= 'string' or v == '' then emptyText = emptyText + 1 end
  end
  ok(emptyText == 0 and MP.TEXT.mp.play.hint == COPY.hint,
    '②-9 M.TEXT 40 条缺省全为非空字符串', emptyText)
  ok(MP.resolve(CFG.COPY, 'mp.play.title') ~= nil
    and countText(N_MIRROR, CFG.COPY.mp.play.title) == 0,
    '②-10 登记遗留：config.mp.play.title 仍不绘制（标题改由 titleAct/Rot/Solo 表达）')
  ok(S.copy(MP.COPY_KEY.subtitle) == CFG.COPY.mp.play.subtitle
    and countText(N_HOST, CFG.COPY.mp.play.subtitle) == 0,
    '②-11 登记遗留：subtitle 可解析但无绘制路径（v1.2 副标题遗留）')
  ok(textOf(N_HOST, 'mpPlayTipT') == COPY.step_right
    and textOf(N_UNLOCK, 'mpPlayTipT') == COPY.done
    and textOf(N_SOLO, 'mpPlayTipT') == COPY.hint
    and #byPrefix(N_SPEC, 'mpPlayTip') == 0,
    '②-12 参与者引导：当前步骤/完成/旧 solo 通用引导；观战不画引导')
end
sec2()

---------------------------------------------------------------------------
-- ③ model 语义与角色裁剪：计数/越界/对色/空 model 全防御
---------------------------------------------------------------------------
local function sec3()
  local hostHint = textOf(N_HOST, 'mpPlayHintT') or ''
  local mirrorHint = textOf(N_MIRROR, 'mpPlayHintT') or ''
  local soloHint = textOf(N_SOLO, 'mpPlayHintT') or ''
  local specHint = textOf(N_SPEC, 'mpPlayHintT') or ''
  ok(hostHint == string.format(COPY.hintHost, 'P3')
    and hostHint:find('左移', 1, true) and hostHint:find('右移', 1, true)
    and hostHint:find('加速下落', 1, true) and hostHint:find('直接落下', 1, true),
    '③-1 合作行动手说明 = config 新词表（左移/右移/加速下落/直接落下）', hostHint)
  ok(mirrorHint == string.format(COPY.hintMirror, 'P1')
    and mirrorHint:find('旋转', 1, true) and mirrorHint:find('存取方块', 1, true)
    and mirrorHint:find('技能', 1, true),
    '③-2 合作旋转手说明 = config 分工词表（旋转/存取方块/技能）', mirrorHint)
  ok(soloHint == string.format(COPY.hintSolo, 'P5') and not soloHint:find('旋转手', 1, true)
    and not soloHint:find('行动手', 1, true), '③-3 单人对抗具备全部键位', soloHint)
  ok(specHint == COPY.spectator and specHint:find('观战', 1, true) ~= nil,
    '③-4 观战者只写观战文案', specHint)
  local function hintRole(m) return textOf(S.gate(m, { canvas = CV }), 'mpPlayHintT') end
  ok(hintRole({ role = '1', solo = false, myNo = 2 }) == string.format(COPY.hintHost, 'P2')
    and hintRole({ role = 2, myNo = 2 }) == string.format(COPY.hintMirror, 'P2')
    and hintRole({ myNo = 2 }) == string.format(COPY.hintMirror, 'P2'),
    '③-5 role 语义：1/"1"=行动手，其他/缺省 = 旋转手')
  ok(hintRole({ solo = '1', role = 1, myNo = 5 }) == string.format(COPY.hintSolo, 'P5')
    and hintRole({ solo = 0, role = 0, myNo = 1 }) == string.format(COPY.hintMirror, 'P1'),
    '③-6 solo 判定先于 role（1v1 全操作），solo=0 回落角色文案')
  local function nSpec(m) return #gate(m, CV) end
  ok(nSpec({ spectator = true }) == #KEYS_SPEC and nSpec({ spectator = 1 }) == #KEYS_SPEC
    and nSpec({ spectator = '0' }) == #KEYS_MIRROR and nSpec({ spectator = false }) == #KEYS_MIRROR
    and nSpec({}) == #KEYS_MIRROR,
    '③-7 spectator 判定：true/1 为真；0/false/缺省为假（不误判观战）')
  ok(hintRole({ role = 0, myNo = 3 }):find('P3', 1, true) ~= nil
    and hintRole({ role = 0, myNo = 0 }):find('P0', 1, true) == nil
    and hintRole({ role = 0, myNo = '7' }):find('P7', 1, true) ~= nil
    and hintRole({ role = 0, myNo = -2 }):find('P%-2') == nil,
    '③-8 myNo→pTag：3⇒P3、字符串 7⇒P7、0/负数⇒「你」')
  ok(keysEqual(N_EMPTY, KEYS_MIRROR)
    and textOf(N_EMPTY, 'mpPlayStatusT') == string.format(COPY.statusFmt, 0, 2)
    and textOf(N_EMPTY, 'mpPlayBtnT') == COPY.btnLocked
    and textOf(N_EMPTY, 'mpPlayHintT') == string.format(COPY.hintMirror, '你')
    and textOf(N_EMPTY, 'mpPlayTitleT') == COPY.titleRot
    and textOf(N_EMPTY, 'mpPlayTimeT') == string.format(COPY.timeFmt, 60, 60)
    and textOf(N_EMPTY, 'mpPlayTipT') == COPY.step_rot,
    '③-9 空 model：默认旋转手清单/未解锁/60 秒全量倒计时安全缺省',
    tostring(textOf(N_EMPTY, 'mpPlayTipT')))
  ok((textOf(N_EMPTY, 'mpPlayHintT') or ''):find('你是 你', 1, true) ~= nil,
    '③-10 登记缺口：空 model 拼出「你是 你」（pTag 与模板重复用词）')
  ok(textOf(gate({ role = 0 }, CV), 'mpPlayStatusT') == string.format(COPY.statusFmt, 0, 2)
    and textOf(gate({ role = 0, total = 0 }, CV), 'mpPlayStatusT')
      == string.format(COPY.statusFmt, 0, 1)
    and textOf(gate({ role = 0, myReady = true }, CV), 'mpPlayStatusT')
      == string.format(COPY.statusFmt, 1, 2),
    '③-11 total 缺省 2 / 下限 1；readyCount 缺省 = myReady')
  ok(textOf(gate({ role = 0, total = 2, readyCount = 5 }, CV), 'mpPlayStatusT')
      == string.format(COPY.statusFmt, 2, 2)
    and textOf(gate({ role = 0, total = 2, readyCount = -3 }, CV), 'mpPlayStatusT')
      == string.format(COPY.statusFmt, 0, 2),
    '③-12 readyCount clamp 到 [0,total]')
  local pillReady = nodeOf(N_READY, 'mpPlayStatusPillB')
  local pillHost = nodeOf(N_HOST, 'mpPlayStatusPillB')
  ok(pillReady.color == MP.mix(BAND, GREEN, 0.45)
    and pillHost.color == MP.mix(BAND, PAIRC[2], 0.30),
    '③-13 胶囊底色：全员就绪=奶油底向绿混 45%，否则向对色混 30%')
  local btnReady = nodeOf(N_READY, 'mpPlayBtnB')
  local btnHost = nodeOf(N_HOST, 'mpPlayBtnB')
  local btnUnlock = nodeOf(N_UNLOCK, 'mpPlayBtnB')
  ok(btnReady.color == MP.mix(BAND, GREEN, 0.45)
    and btnHost.color == MP.mix(BTNBG, GRAY, 0.30)
    and btnUnlock.color == MP.mix(BTNBG, PAIRC[2], 0.24),
    '③-14 按钮底色：已备=绿、未解锁=btnBg 向石板灰混 30%、已解锁=btnBg 向对色混 24%',
    tostring(btnHost.color) .. '/' .. tostring(btnUnlock.color))
  local nAll = gate({ role = 0, steps = MIRROR_STEPS, myNo = 1, myReady = false, readyCount = 2,
    total = 2, pairIdx = 0, completed = 0, practiceDone = false }, CV)
  ok(nodeOf(nAll, 'mpPlayStatusPillB').color == MP.mix(BAND, GREEN, 0.45)
    and nodeOf(nAll, 'mpPlayBtnB').color == MP.mix(BTNBG, GRAY, 0.30),
    '③-15 全员就绪但自己未准备：胶囊变绿、按钮仍是未解锁灰（状态不串）')
  ok(S.pairColor(1) == PAIRC[1] and S.pairColor(2) == PAIRC[2]
    and S.pairColor(3) == PAIRC[3] and S.pairColor(4) == PAIRC[4]
    and S.pairColor(0) == PAIRC[1],
    '③-16 S.pairColor(1..4) = config 四色，0 夹到 1')
  local function unlockOf(pi)
    return gate(model({ pairIdx = pi, completed = 4, nextAction = 'done', practiceDone = true }), CV)
  end
  ok(nodeOf(unlockOf(0), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[1], 0.24)
    and nodeOf(unlockOf(1), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[2], 0.24)
    and nodeOf(unlockOf(2), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[3], 0.24)
    and nodeOf(unlockOf(3), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[4], 0.24)
    and nodeOf(unlockOf(5), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[4], 0.24)
    and nodeOf(unlockOf(-1), 'mpPlayBtnB').color == MP.mix(BTNBG, PAIRC[1], 0.24),
    '③-17 pairIdx 0..3 映射四套对色，越界 clamp')
  local function labelOf(m) return textOf(gate(m, CV), 'mpPlayBtnT') end
  local base = { practiceDone = true, completed = 4, steps = HOST_STEPS }
  ok(labelOf({ role = 0, myReady = 1, practiceDone = true }) == COPY.btnCancel
    and labelOf({ role = 0, myReady = '1', practiceDone = true }) == COPY.btnCancel
    and labelOf({ role = 0, myReady = 'yes', practiceDone = true }) == COPY.btnReady,
    '③-18 myReady truthy：1/"1"=已准备，"yes"=未准备')
end
sec3()

---------------------------------------------------------------------------
-- ④ 练习清单/准备解锁/技能实际效果/60 秒超时/设备分流（v3 核心）
---------------------------------------------------------------------------
local function sec4()
  -- 清单按角色步骤数组落节点
  ok(keysEqual(N_HOST, KEYS_FULL) and keysEqual(N_MIRROR, KEYS_MIRROR)
    and keysEqual(N_SOLO, KEYS_SOLO),
    '④-1 清单节点数由 steps 决定：行动手 4 项/旋转手 3 项/solo 无清单',
    #N_HOST .. '/' .. #N_MIRROR .. '/' .. #N_SOLO)
  local steps4 = { textOf(N_HOST, 'mpPlayStep1T'), textOf(N_HOST, 'mpPlayStep2T'),
    textOf(N_HOST, 'mpPlayStep3T'), textOf(N_HOST, 'mpPlayStep4T') }
  ok(steps4[1] == COPY.markDone .. ' ' .. COPY.step_left
    and steps4[2] == COPY.markTodo .. ' ' .. COPY.step_right
    and steps4[3] == COPY.markTodo .. ' ' .. COPY.step_soft
    and steps4[4] == COPY.markTodo .. ' ' .. COPY.step_hard,
    '④-2 大字清单逐项打勾：completed=1 ⇒ 第 1 项 √、其余 ○，文字=步骤文案',
    table.concat(steps4, ' | '))
  local function countMark(nodes, mk)
    local n = 0
    for _, nd in ipairs(byPrefix(nodes, 'mpPlayStep')) do
      if tostring(nd.text):sub(1, #mk) == mk then n = n + 1 end
    end
    return n
  end
  ok(countMark(N_HOST, COPY.markDone) == 1 and countMark(N_HOST, COPY.markTodo) == 3
    and countMark(N_MIRROR, COPY.markDone) == 0 and countMark(N_MIRROR, COPY.markTodo) == 3
    and countMark(N_UNLOCK, COPY.markDone) == 4 and countMark(N_UNLOCK, COPY.markTodo) == 0,
    '④-3 打勾数 = completed：host 1/4、mirror 0/3、unlock 4/4')
  local text4 = { nodeOf(N_HOST, 'mpPlayStep1T').text, nodeOf(N_HOST, 'mpPlayStep2T').text,
    nodeOf(N_HOST, 'mpPlayStep3T').text, nodeOf(N_HOST, 'mpPlayStep4T').text }
  ok(text4[1]:find(COPY.markDone, 1, true) == 1 and text4[2]:find(COPY.markTodo, 1, true) == 1,
    '④-4 已完成项前缀 markDone、未完成项前缀 markTodo')
  -- completed 缺省/越界/nextAction 推导/practiceDone 显式值
  local function stepMarks(m)
    local n = gate(m, CV)
    return countMark(n, COPY.markDone), countMark(n, COPY.markTodo)
  end
  local d1, t1 = stepMarks({ role = 1, steps = HOST_STEPS, completed = 99 })
  local d2, t2 = stepMarks({ role = 1, steps = HOST_STEPS, completed = -5 })
  local d3 = stepMarks({ role = 1, steps = HOST_STEPS, nextAction = 'right' })
  local d4 = stepMarks({ role = 1, steps = HOST_STEPS, nextAction = 'done' })
  local d5 = stepMarks({ role = 1, steps = HOST_STEPS, completed = 2, practiceDone = true })
  ok(d1 == 4 and t1 == 0 and d2 == 0 and t2 == 4 and d3 == 1 and d4 == 4 and d5 == 2,
    '④-5 completed 越界 clamp / 缺省按 nextAction 推导 / practiceDone 不影响已完成打勾',
    string.format('%d/%d/%d/%d/%d', d1, d2, d3, d4, d5))
  local nD4 = gate({ role = 1, steps = HOST_STEPS, nextAction = 'done' }, CV)
  ok(textOf(nD4, 'mpPlayBtnT') == COPY.btnReady and nodeOf(nD4, 'mpPlayHit').hitEnabled == true,
    '④-6 nextAction=done 且无显式 practiceDone ⇒ 推导完成并解锁准备')
  local nLk = gate(M_DONELOCK, CV)
  ok(textOf(nLk, 'mpPlayBtnT') == COPY.btnLocked and nodeOf(nLk, 'mpPlayHit').hitEnabled == false
    and countMark(nLk, COPY.markDone) == 4,
    '④-7 显式 practiceDone=false 即使 completed=全 ⇒ 仍锁定准备（以控制器为准）')
  -- 准备解锁/锁定交互
  local function cbModel(m)
    local got = {}
    local n = gate(m, CV, 'pc', {
      onActivate = function(id) got[#got + 1] = 'click:' .. tostring(id) end,
      onHover = function(id, on) got[#got + 1] = 'hover:' .. tostring(id) .. ':' .. tostring(on) end,
      onPress = function(id, on) got[#got + 1] = 'press:' .. tostring(id) .. ':' .. tostring(on) end,
    })
    return n, got
  end
  local nLk2, gotLk = cbModel(M_HOST)
  local hLk = nodeOf(nLk2, 'mpPlayHit')
  ok(hLk.hitEnabled == false and next(hLk.on) == nil and #hLk.cursor == 0 and #gotLk == 0,
    '④-8 未完成练习：准备热区禁用（无回调/无 cursor 事件）')
  local lkHover = gate(M_HOST, CV, 'pc', { hover = HIT.READY })
  local lkPress = gate(M_HOST, CV, 'pc', { press = HIT.READY })
  local lkFocus = gate(M_HOST, CV, 'pc', { focus = HIT.READY })
  local lockColor = MP.mix(BTNBG, GRAY, 0.30)
  ok(btnColor(lkHover) == lockColor and btnColor(lkPress) == lockColor
    and btnColor(lkFocus) == lockColor
    and near(yOf(lkPress, 'mpPlayBtnB'), LAYOUT.btnY * kOf(CV.W, CV.H)),
    '④-9 锁定态 hover/press/focus 都不变色、不按下沉')
  local nUl, gotUl = cbModel(M_UNLOCK)
  local hUl = nodeOf(nUl, 'mpPlayHit')
  ok(hUl.hitEnabled == true and #hUl.cursor == 5 and #gotUl == 0
    and type(hUl.on.CursorClick) == 'function' and type(hUl.on.CursorEnter) == 'function',
    '④-10 完成练习解锁：热区启用并注册 5 个光标事件（事件转发在 ⑦ 实测）')
  local nCancel, gotCancel = cbModel(model({ myReady = true, practiceDone = false, completed = 0 }))
  ok(textOf(nCancel, 'mpPlayBtnT') == COPY.btnCancel
    and nodeOf(nCancel, 'mpPlayHit').hitEnabled == true
    and #nodeOf(nCancel, 'mpPlayHit').cursor == 5,
    '④-11 已准备时即使未完成练习也允许取消准备（可点）')
  for _, ready in ipairs({ false, true }) do
    local nP = gate(model({ myReady = ready, practiceDone = true, completed = 4,
      nextAction = 'done', pendingReady = true }), CV, 'pc', {
      press = HIT.READY, hover = HIT.READY, focus = HIT.READY,
      onActivate = function() error('pending activated') end,
      onHover = function() error('pending hovered') end,
      onPress = function() error('pending pressed') end })
    local h = nodeOf(nP, 'mpPlayHit')
    ok(h.hitEnabled == false and next(h.on) == nil and #h.cursor == 0
      and textOf(nP, 'mpPlayBtnT') == COPY.pending
      and nodeOf(nP, 'mpPlayBtnB').color == S.COLOR.track
      and near(yOf(nP, 'mpPlayBtnB'), LAYOUT.btnY * kOf(CV.W, CV.H)),
      '④-12 等待服务器确认禁用全部事件且显示 pending myReady=' .. tostring(ready))
  end
  -- 引导提示：nextAction / done / 设备
  ok(textOf(N_HOST, 'mpPlayTipT') == COPY.step_right
    and textOf(N_UNLOCK, 'mpPlayTipT') == COPY.done
    and textOf(gate(M_HOST, CV, 'mobile'), 'mpPlayTipT') == COPY.stepMobile_right
    and textOf(gate(M_UNLOCK, CV, 'mobile'), 'mpPlayTipT') == COPY.doneMobile,
    '④-13 当前步骤引导与完成引导都按设备取文案')
  local nDerived = gate({ role = 1, steps = HOST_STEPS, completed = 2 }, CV)
  ok(textOf(nDerived, 'mpPlayTipT') == COPY.step_soft,
    '④-14 nextAction 缺省时按 steps[completed+1] 推导引导', tostring(textOf(nDerived, 'mpPlayTipT')))
  -- 技能实际效果
  for _, pair in ipairs({ { 'host', M_HOST }, { 'mirror', M_MIRROR }, { 'unlock', M_UNLOCK } }) do
    local nodes = gate(pair[2], CV)
    local t = textOf(nodes, 'mpPlaySkillT') or ''
    ok(t:gsub('\n', '') == COPY.skillEffect and t ~= '',
      '④-15 技能实际效果逐字来自 config（' .. pair[1] .. '）')
  end
  local nSolo = gate(M_SOLO, CV)
  ok(textOf(nSolo, 'mpPlaySkillT'):gsub('\n', '') == COPY.skillSolo
    and textOf(nSolo, 'mpPlayTitleT') == COPY.titleSolo,
    '④-16 solo 也展示技能效果与 solo 标题')
  -- 60 秒倒计时与超时
  ok(textOf(N_HOST, 'mpPlayTimeT') == string.format(COPY.timeFmt, 45, 60)
    and textOf(N_UNLOCK, 'mpPlayTimeT') == string.format(COPY.timeFmt, 30, 60),
    '④-17 倒计时文字 = timeFmt(secondsLeft, fullSeconds)')
  local nDefTime = gate({ role = 1, steps = HOST_STEPS, completed = 1, nextAction = 'right' }, CV)
  local nClampHi = gate(model({ role = 1, steps = HOST_STEPS, completed = 1,
    secondsLeft = 99, fullSeconds = 60 }), CV)
  local nClampLo = gate(model({ role = 1, steps = HOST_STEPS, completed = 1,
    secondsLeft = -3, fullSeconds = 60 }), CV)
  local nHalf = gate(model({ role = 1, steps = HOST_STEPS, completed = 1,
    secondsLeft = 12, fullSeconds = 30 }), CV)
  ok(textOf(nDefTime, 'mpPlayTimeT') == string.format(COPY.timeFmt, 60, 60)
    and textOf(nClampHi, 'mpPlayTimeT') == string.format(COPY.timeFmt, 60, 60)
    and textOf(nClampLo, 'mpPlayTimeT') == string.format(COPY.timeFmt, 0, 60)
    and textOf(nHalf, 'mpPlayTimeT') == string.format(COPY.timeFmt, 12, 30),
    '④-18 倒计时：缺省 60/60；secondsLeft clamp [0,full]；fullSeconds 可配 30')
  ok(textOf(N_TIMEOUT, 'mpPlayTimeT'):gsub('\n', '') == string.format(COPY.timeout, 60)
    and textOf(gate(model({ role = 1, steps = HOST_STEPS, completed = 1, secondsLeft = 30,
      fullSeconds = 30, timeout = '1' }), CV), 'mpPlayTimeT'):gsub('\n', '')
      == string.format(COPY.timeout, 30)
    and textOf(gate(model({ role = 1, steps = HOST_STEPS, completed = 1, timeout = false }), CV),
      'mpPlayTimeT'):gsub('\n', '') == string.format(COPY.timeFmt, 45, 60),
    '④-19 timeout 真值 ⇒ 超时文案（原因里带 fullSeconds）；timeout=false 维持倒计时',
    tostring(textOf(N_TIMEOUT, 'mpPlayTimeT')))
  -- 设备分流（步骤/提示/按键文案）
  local nPcM = gate(M_HOST, CV, 'pc')
  local nMbM = gate(M_HOST, CV, 'mobile')
  ok(textOf(nPcM, 'mpPlayStep1T') == COPY.markDone .. ' ' .. COPY.step_left
    and textOf(nMbM, 'mpPlayStep1T') == COPY.markDone .. ' ' .. COPY.stepMobile_left
    and textOf(nPcM, 'mpPlayStep3T') == COPY.markTodo .. ' ' .. COPY.step_soft
    and textOf(nMbM, 'mpPlayStep3T') == COPY.markTodo .. ' ' .. COPY.stepMobile_soft
    and textOf(nPcM, 'mpPlayHintT') == string.format(COPY.hintHost, 'P3')
    and textOf(nMbM, 'mpPlayHintT') == string.format(COPY.hintHostMobile, 'P3'),
    '④-20 设备分流：PC 取 step_*/hintHost，移动端取 stepMobile_*/hintHostMobile')
  ok((COPY.stepMobile_soft or ''):find('加速', 1, true) ~= nil
    and (COPY.stepMobile_hard or ''):find('直落', 1, true) ~= nil
    and (COPY.stepMobile_hold or ''):find('存取', 1, true) ~= nil
    and (COPY.hintSoloMobile or ''):find('加速', 1, true) ~= nil
    and (COPY.hintSoloMobile or ''):find('直落', 1, true) ~= nil
    and (COPY.hintSoloMobile or ''):find('存取', 1, true) ~= nil,
    '④-21 触屏词表：加速/直落/存取（stepMobile_* 与 hint*Mobile 同词表）',
    tostring(COPY.stepMobile_soft) .. ' | ' .. tostring(COPY.hintSoloMobile))
  ok((MP.TEXT.mp.play.stepMobile_soft or ''):find('加速', 1, true) ~= nil
    and (MP.TEXT.mp.play.stepMobile_hard or ''):find('直落', 1, true) ~= nil
    and (MP.TEXT.mp.play.stepMobile_hold or ''):find('存取', 1, true) ~= nil,
    '④-22 兜底文案同词表：加速/直落/存取')
  -- 观战隔离
  ok(#byPrefix(N_SPEC, 'mpPlayStep') == 0 and #byPrefix(N_SPEC, 'mpPlayTitle') == 0
    and #byPrefix(N_SPEC, 'mpPlaySkill') == 0 and #byPrefix(N_SPEC, 'mpPlayTime') == 0
    and #byPrefix(N_SPEC, 'mpPlayBtn') == 0 and #hitNodes(N_SPEC) == 0
    and #byPrefix(N_SPEC, 'mpPlayTip') == 0,
    '④-23 观战者不画清单/标题/技能/倒计时/按钮/热区/引导')
end
sec4()

---------------------------------------------------------------------------
-- ⑤ 结构契约与节点清单：key 集合、tpl/layer/role/layout、胶囊几何、不挡棋盘
---------------------------------------------------------------------------
local function sec5()
  ok(keysEqual(N_MIRROR, KEYS_MIRROR) and keysEqual(N_HOST, KEYS_FULL)
    and keysEqual(N_READY, KEYS_FULL) and keysEqual(N_UNLOCK, KEYS_FULL)
    and keysEqual(N_SOLO, KEYS_SOLO) and keysEqual(N_EMPTY, KEYS_MIRROR)
    and keysEqual(N_PAIR3, KEYS_MIRROR) and keysEqual(N_TIMEOUT, KEYS_FULL),
    '⑤-1 各 model 的 key 集合恰好等于 14+steps（观战 5）', keysStr(N_HOST))
  ok(keysEqual(N_SPEC, KEYS_SPEC), '⑤-2 观战者 key 集合恰好 5 个', keysStr(N_SPEC))
  local v12Bad = 0
  local v12Pre = { 'mpPlayCard', 'mpPlaySub', 'mpPlayRole', 'mpPlayMate',
    'mpPlayStatusBar', 'mpPlayFocusRim', 'mpPlayBar', 'mpPlayProgress' }
  for _, pair in ipairs(MATRIX) do
    local nodes = gate(pair[2], CV)
    for i = 1, #nodes do
      for _, pre in ipairs(v12Pre) do
        if tostring(nodes[i].key):sub(1, #pre) == pre then v12Bad = v12Bad + 1 end
      end
    end
  end
  ok(v12Bad == 0, '⑤-3 不残留 v1.2 卡片版节点前缀', v12Bad)
  local layerBad, roleBad, layoutBad, tplBad = 0, 0, 0, 0
  for _, pair in ipairs(MATRIX) do
    local nodes = gate(pair[2], CV)
    for i = 1, #nodes do
      local n = nodes[i]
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
  ok(layerBad == 0 and roleBad == 0 and layoutBad == 0 and tplBad == 0,
    '⑤-4 每个节点 layer/role/layout/tpl/pos/size 完整合法',
    string.format('%d/%d/%d/%d', layerBad, roleBad, layoutBad, tplBad))
  local seenRole = {}
  for i = 1, #N_HOST do seenRole[N_HOST[i].role] = true end
  local needRoles = { 'statusPill', 'statusText', 'button', 'buttonText', 'hint', 'hit',
    'tip', 'stepsTitle', 'step', 'skill', 'time' }
  local roleMiss = {}
  for _, r in ipairs(needRoles) do
    if not seenRole[MP.ROLE[r]] then roleMiss[#roleMiss + 1] = r end
  end
  ok(#roleMiss == 0, '⑤-5 关键 role 全部出现（含 stepsTitle/step/skill/time）',
    table.concat(roleMiss, ','))
  local specSeen = {}
  for i = 1, #N_SPEC do specSeen[N_SPEC[i].role] = true end
  ok(specSeen[MP.ROLE.button] == nil and specSeen[MP.ROLE.hit] == nil
    and specSeen[MP.ROLE.tip] == nil and specSeen[MP.ROLE.step] == nil
    and specSeen[MP.ROLE.skill] == nil and specSeen[MP.ROLE.time] == nil
    and specSeen[MP.ROLE.stepsTitle] == nil,
    '⑤-6 观战者没有 button/hit/tip/step/skill/time/stepsTitle role')
  local layBad = 0
  for _, group in ipairs({ N_HOST, N_MIRROR, N_UNLOCK, N_SOLO, N_TIMEOUT }) do
    for i = 1, #group do
      local n = group[i]
      local k = n.key
      local want
      if k:sub(1, 12) == 'mpPlayStatus' then want = 'statusPill'
      elseif k:sub(1, 9) == 'mpPlayBtn' then want = 'button'
      elseif k == 'mpPlayHintT' then want = 'hint'
      elseif k == 'mpPlayTipT' then want = 'tip'
      elseif k == 'mpPlayHit' then want = 'hit.mp.ready'
      elseif k == 'mpPlayTitleT' then want = 'stepsTitle'
      elseif k:sub(1, 10) == 'mpPlayStep' then want = 'steps'
      elseif k == 'mpPlaySkillT' then want = 'skill'
      elseif k == 'mpPlayTimeT' then want = 'time'
      end
      if want and n.layout ~= want then layBad = layBad + 1 end
    end
  end
  ok(layBad == 0, '⑤-7 layout 分区：胶囊/按钮/提示/清单/技能/倒计时/热区各归其 layout', layBad)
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
    '⑤-8 就绪胶囊 = 中段矩形+左右圆，坐标/尺寸全部 ×k')
  ok(pillGeom(N_MIRROR, 'mpPlayBtn', LAYOUT.btnX, LAYOUT.btnY, LAYOUT.btnW, LAYOUT.btnH),
    '⑤-9 就绪按钮 = 同一条胶囊公式')
  local stT, btnT, hintT = nodeOf(N_HOST, 'mpPlayStatusT'), nodeOf(N_HOST, 'mpPlayBtnT'),
    nodeOf(N_HOST, 'mpPlayHintT')
  local tipT, titleT = nodeOf(N_HOST, 'mpPlayTipT'), nodeOf(N_HOST, 'mpPlayTitleT')
  local stepT, skillT, timeT = nodeOf(N_HOST, 'mpPlayStep1T'), nodeOf(N_HOST, 'mpPlaySkillT'),
    nodeOf(N_HOST, 'mpPlayTimeT')
  ok(near(stT.size[1], (LAYOUT.pillW - 16) * k) and stT.font == S.fontOf(MP.FONT.status, k, 'pc')
    and near(btnT.size[1], (LAYOUT.btnW - 20) * k) and btnT.font == S.fontOf(MP.FONT.btn, k, 'pc')
    and near(hintT.size[1], LAYOUT.hintW * k) and hintT.font == S.fontOf(MP.FONT.hint, k, 'pc')
    and near(tipT.size[1], LAYOUT.hintW * k) and tipT.font == S.fontOf(MP.FONT.tip, k, 'pc')
    and near(titleT.size[1], LAYOUT.colW * k) and titleT.font == S.fontOf(MP.FONT.title, k, 'pc')
    and near(stepT.size[1], LAYOUT.colW * k) and stepT.font == S.fontOf(MP.FONT.step, k, 'pc')
    and near(skillT.size[1], LAYOUT.colW * k) and skillT.font == S.fontOf(MP.FONT.skill, k, 'pc')
    and near(timeT.size[1], LAYOUT.colW * k) and timeT.font == S.fontOf(MP.FONT.time, k, 'pc'),
    '⑤-10 文字框宽/字号全部走 LAYOUT 与 S.fontOf（状态/按钮/说明/引导/标题/步骤/技能/时间）')
  local fitBad = 0
  for _, pair in ipairs({ { 'st', stT }, { 'btn', btnT }, { 'hint', hintT }, { 'tip', tipT },
    { 'title', titleT }, { 'step', stepT }, { 'skill', skillT }, { 'time', timeT } }) do
    local n = pair[2]
    local needH, best = V.textNeed(n.text, n.font, n.size[1])
    if best > n.size[1] + 0.01 or n.size[2] + 0.01 < needH then fitBad = fitBad + 1 end
  end
  ok(fitBad == 0, '⑤-11 八类文字都不超宽、框高 ≥ 1.45×字号+4（引擎判据，不会整条不画）', fitBad)
  ok(stT.fcolor == INK and btnT.fcolor == UCOL.btnText and hintT.fcolor == SUB
    and tipT.fcolor == INK and titleT.fcolor == INK and timeT.fcolor == INK,
    '⑤-12 文字颜色单源：胶囊/标题/引导/时间=THEME.textMain、按钮=UI_COL.btnText、说明/技能=textSub')
  local shapeCount, areaSum, coverCenter, maxShapeW = 0, 0, 0, 0
  for i = 1, #N_HOST do
    local n = N_HOST[i]
    if n.tpl == 'cell' and n.color ~= nil then
      shapeCount = shapeCount + 1
      areaSum = areaSum + n.size[1] * n.size[2]
      if n.size[1] > maxShapeW then maxShapeW = n.size[1] end
      local x0, y0, x1, y1 = V.rect(n)
      if x0 <= 0 and x1 >= 0 and y0 <= 0 and y1 >= 0 then coverCenter = coverCenter + 1 end
    end
  end
  local ratio = areaSum / (CV.W * CV.H)
  ok(shapeCount == 6 and coverCenter == 0 and ratio < 0.05 and maxShapeW < CV.W / 2,
    '⑤-13 不挡棋盘：实心件只有 6 个胶囊片，总面积 < 画布 5%，中心无覆盖',
    string.format('%d shapes / %.1f%%', shapeCount, ratio * 100))
  local colBad = 0
  for _, c in ipairs(CANVAS) do
    local kk = kOf(c[1], c[2])
    for _, dev in ipairs(DEVICES) do
      local nodes = gate(M_HOST, { W = c[1], H = c[2] }, dev)
      for _, pre in ipairs({ 'mpPlayTitle', 'mpPlayStep', 'mpPlaySkill' }) do
        for _, nd in ipairs(byPrefix(nodes, pre)) do
          local x0 = nd.pos[1] - nd.size[1] / 2
          if x0 < 388 * kk - 0.01 then colBad = colBad + 1 end
        end
      end
      local t = nodeOf(nodes, 'mpPlayTimeT')
      if t.pos[1] + t.size[1] / 2 > -388 * kk + 0.01 then colBad = colBad + 1 end
    end
  end
  ok(colBad == 0, '⑤-14 左右两列全部落在双盘外沿（±388×k）之外，不压左右两盘', colBad)
  local interBad = 0
  for i = 1, #N_HOST do
    local n = N_HOST[i]
    local inter = n.on ~= nil or n.cursor ~= nil
    if n.key == 'mpPlayHit' then
      if not inter or n.hitEnabled ~= false then interBad = interBad + 1 end
    else
      if inter or n.hitEnabled ~= nil then interBad = interBad + 1 end
    end
  end
  ok(interBad == 0, '⑤-15 唯一交互节点 = mpPlayHit；锁定态 hitEnabled=false，其余节点不绑事件', interBad)
end
sec5()

---------------------------------------------------------------------------
-- ⑥ 三态：四色公式 / 亮度单调 / 优先级 / 按下下沉 / 焦点零描边（用已解锁 model）
---------------------------------------------------------------------------
local function sec6()
  local function screens(pi, st)
    local m = model({ role = 0, myNo = 1, pairIdx = pi, steps = MIRROR_STEPS, completed = 3,
      nextAction = 'done', practiceDone = true })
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
    local cN, cF, cH, cP = btnColor(screens(pi, 'normal')), btnColor(screens(pi, 'focus')),
      btnColor(screens(pi, 'hover')), btnColor(screens(pi, 'press'))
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
      if worst == '' then worst = 'delta pi=' .. pi end
    end
  end
  ok(allFormula, '⑥-1 常态/焦点/悬停填充 = mix(UI_COL.btnBg, 对色, 0.24/0.34/0.40)')
  ok(allDistinct, '⑥-2 四态填充色两两不同')
  ok(allMono, '⑥-3 亮度单调：常态 > 焦点 > 悬停')
  ok(allDelta, '⑥-4 悬停比常态暗 ≥ 8、焦点比常态暗 ≥ 2')
  local cPress = btnColor(screens(0, 'press'))
  local pressSame = true
  for pi = 0, 3 do if btnColor(screens(pi, 'press')) ~= cPress then pressSame = false end end
  ok(cPress == MP.mix(BTNPRESS, INK, 0.10) and pressSame,
    '⑥-5 按下填充 = mix(UI_COL.btnPress, textMain, 0.10)，与对色无关')
  local m = model({ role = 0, myNo = 1, pairIdx = 0, steps = MIRROR_STEPS, completed = 3,
    nextAction = 'done', practiceDone = true })
  local nPrio = S.gate(m, { canvas = CV, press = HIT.READY, hover = HIT.READY, focus = HIT.READY })
  local nHF = S.gate(m, { canvas = CV, hover = HIT.READY, focus = HIT.READY })
  local nBad = S.gate(m, { canvas = CV, focus = 'something.else', press = true })
  ok(btnColor(nPrio) == cPress and near(yOf(nPrio, 'mpPlayBtnB'), (LAYOUT.btnY - KIT.PRESS_DY) * kOf(CV.W, CV.H))
    and btnColor(nHF) == MP.mix(BTNBG, PAIRC[1], 0.40)
    and btnColor(nBad) == MP.mix(BTNBG, PAIRC[1], 0.24),
    '⑥-6 优先级 press>hover>focus；非法状态值不误触发')
  local k = kOf(CV.W, CV.H)
  local nN, nH, nF, nP = screens(0, 'normal'), screens(0, 'hover'), screens(0, 'focus'),
    screens(0, 'press')
  local sinkOK = true
  for _, key in ipairs({ 'mpPlayBtnB', 'mpPlayBtnL', 'mpPlayBtnR', 'mpPlayBtnT' }) do
    if not near(yOf(nN, key) - yOf(nP, key), KIT.PRESS_DY * k) then sinkOK = false end
    if not near(yOf(nN, key), yOf(nH, key)) or not near(yOf(nN, key), yOf(nF, key)) then sinkOK = false end
  end
  ok(sinkOK, '⑥-7 按下态整颗按钮下沉 PRESS_DY×k，悬停/焦点不下沉')
  ok(near(nodeOf(nP, 'mpPlayHit').pos[2], LAYOUT.btnY * k)
    and near(nodeOf(nP, 'mpPlayHit').pos[1], LAYOUT.btnX * k),
    '⑥-8 热区不随按下下沉（命中框固定在松开位置）')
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
    '⑥-9 焦点只改按钮 B/L/R 填充色，其余节点零变化（不画方形描边）',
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
  ok(hoverBad == 0 and rimHit == 0, '⑥-10 悬停同样只改按钮色；全矩阵无 Rim/描边节点')
  local rModel = model({ role = 1, myNo = 1, myReady = true, readyCount = 1, total = 2, pairIdx = 0,
    steps = HOST_STEPS, completed = 4, nextAction = 'done', practiceDone = true })
  local rN = S.gate(rModel, { canvas = CV })
  local rH = S.gate(rModel, { canvas = CV, hover = HIT.READY })
  local rP = S.gate(rModel, { canvas = CV, press = HIT.READY })
  ok(btnColor(rN) == MP.mix(BAND, GREEN, 0.45) and btnColor(rH) == MP.mix(BAND, GREEN, 0.45)
    and btnColor(rP) == MP.mix(BAND, GREEN, 0.45)
    and near(yOf(rN, 'mpPlayBtnB') - yOf(rP, 'mpPlayBtnB'), KIT.PRESS_DY * k),
    '⑥-11 登记缺口：已就绪态 hover/focus/press 填充色恒为绿，按下仍有下沉')
  ok(#S.gate(nil) == #keysFull(3) and #S.gate(nil, nil) == #keysFull(3),
    '⑥-12 gate(nil)/gate(nil,nil) 安全缺省（空 model 不崩）')
end
sec6()

---------------------------------------------------------------------------
-- ⑦ 热区与回调：唯一 / 尺寸下限 / ⊇ 按钮 / 5 事件只转交 hitId
---------------------------------------------------------------------------
local function sec7()
  local nodes = N_UNLOCK
  local hits = hitNodes(nodes)
  local hit = hits[1]
  local k = kOf(CV.W, CV.H)
  ok(#hits == 1 and hit and hit.hitId == HIT.READY and hit.layer == MP.LAYER.hit
    and hit.layout == 'hit.' .. HIT.READY and hit.tpl == 'hit',
    '⑦-1 只有一个热区、hitId=mp.ready、层=touch、layout=hit.mp.ready')
  local hw, hh = S.hitBox(LAYOUT.btnW, LAYOUT.btnH)
  ok(hit and near(hit.size[1], hw * k) and near(hit.size[2], hh * k)
    and hit.size[1] + 0.01 >= KIT.MIN_W * k and hit.size[2] + 0.01 >= KIT.MIN_H * k,
    '⑦-2 热区尺寸 = S.hitBox(按钮) × k，且 ≥ UI_KIT 下限 ×k')
  local bx0, by0, bx1, by1 = unionRect(byPrefix(nodes, 'mpPlayBtn'))
  local hx0, hy0, hx1, hy1 = V.rect(hit)
  ok(hx0 <= bx0 + 0.51 and hx1 >= bx1 - 0.51 and hy0 <= by0 + 0.51 and hy1 >= by1 - 0.51,
    '⑦-3 热区矩形 ⊇ 按钮可视件')
  local nP = S.gate(M_UNLOCK, { canvas = CV, press = HIT.READY })
  local pb = byPrefix(nP, 'mpPlayBtn')
  local px0, py0, px1, py1 = unionRect(pb)
  local phx0, phy0, phx1, phy1 = V.rect(hitNodes(nP)[1])
  ok(phx0 <= px0 + 0.51 and phx1 >= px1 - 0.51 and phy0 <= py0 + 0.51 and phy1 >= py1 - 0.51,
    '⑦-4 按下态（按钮上浮）热区仍 ⊇ 按钮')
  ok(hit.container == true and hit.hitEnabled == true,
    '⑦-5 热区带 container=true 且已解锁 hitEnabled=true')
  local got = {}
  local nCb = S.gate(M_UNLOCK, { canvas = CV,
    onActivate = function(id) got[#got + 1] = 'click:' .. tostring(id) end,
    onHover = function(id, on) got[#got + 1] = 'hover:' .. tostring(id) .. ':' .. tostring(on) end,
    onPress = function(id, on) got[#got + 1] = 'press:' .. tostring(id) .. ':' .. tostring(on) end })
  local cbh = hitNodes(nCb)[1]
  local kindsOK = cbh and type(cbh.on.CursorClick) == 'function'
    and type(cbh.on.CursorEnter) == 'function' and type(cbh.on.CursorExit) == 'function'
    and type(cbh.on.CursorDown) == 'function' and type(cbh.on.CursorUp) == 'function'
  ok(kindsOK and #cbh.cursor == 5 and cbh.cursor[1] == 'CursorEnter'
    and cbh.cursor[2] == 'CursorExit' and cbh.cursor[3] == 'CursorDown'
    and cbh.cursor[4] == 'CursorUp' and cbh.cursor[5] == 'CursorClick',
    '⑦-6 给回调时 hit 带 5 个光标事件（顺序固定）')
  if kindsOK then
    cbh.on.CursorClick()
    cbh.on.CursorEnter()
    cbh.on.CursorExit()
    cbh.on.CursorDown()
    cbh.on.CursorUp()
  end
  ok(got[1] == 'click:mp.ready' and got[2] == 'hover:mp.ready:true' and got[3] == 'hover:mp.ready:false'
    and got[4] == 'press:mp.ready:true' and got[5] == 'press:mp.ready:false',
    '⑦-7 回调只转交 hitId', table.concat(got, ','))
  local hit0 = hitNodes(N_UNLOCK)[1]
  ok(hit0 ~= nil and #hit0.cursor == 0 and next(hit0.on) == nil,
    '⑦-8 不给回调 ⇒ cursor/on 空表')
  ok(#hitNodes(N_SPEC) == 0 and nodeOf(N_SPEC, 'mpPlayHit') == nil,
    '⑦-9 观战者不出热区（不能点）')
end
sec7()

---------------------------------------------------------------------------
-- ⑧ 观战者：只 5 个节点，保留就绪计数，按钮/热区/清单全部不画
---------------------------------------------------------------------------
local function sec8()
  ok(#N_SPEC == 5 and keysEqual(N_SPEC, KEYS_SPEC),
    '⑧-1 观战者只有 5 个节点（胶囊 4 + 操作说明 1）', #N_SPEC)
  ok(textOf(N_SPEC, 'mpPlayHintT') == COPY.spectator
    and textOf(N_SPEC, 'mpPlayStatusT') == string.format(COPY.statusFmt, 1, 2),
    '⑧-2 观战者仍显示已就绪计数，操作说明换成观战文案')
  ok(#byPrefix(N_SPEC, 'mpPlayStep') == 0 and #byPrefix(N_SPEC, 'mpPlayTitle') == 0
    and #byPrefix(N_SPEC, 'mpPlaySkill') == 0 and #byPrefix(N_SPEC, 'mpPlayTime') == 0,
    '⑧-3 观战者无清单/标题/技能/倒计时节点')
  local nSpecReady = gate({ spectator = 1, myNo = 1, myReady = true, readyCount = 2, total = 2,
    secondsLeft = 12, timeout = true, steps = HOST_STEPS, completed = 2 }, CV)
  ok(#nSpecReady == 5 and textOf(nSpecReady, 'mpPlayHintT') == COPY.spectator,
    '⑧-4 观战者即使 myReady/超时也不画按钮与清单')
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
  ok(bad == 0, '⑧-5 观战者 3 画布 × 2 设备：5 节点 / 有提示 / 无热区 / lint 0', bad)
end
sec8()

---------------------------------------------------------------------------
-- ⑨ 全矩阵：3 画布 × 2 设备 × 10 model
---------------------------------------------------------------------------
local function sec9()
  local countBad, outBad, outKey = 0, 0, nil
  local alphaBad, redBad, wBad, hBad = 0, 0, 0, 0
  local sBad, vBad, ovBad, detail = 0, 0, 0, nil
  for _, pair in ipairs(MATRIX) do
    local name, m = pair[1], pair[2]
    local isSpec = (m.spectator == 1 or m.spectator == true)
    local wantN = isSpec and #KEYS_SPEC or (#keysFull(stepsOf(m)))
    for _, c in ipairs(CANVAS) do
      local W, H = c[1], c[2]
      local cv = { W = W, H = H }
      for _, dev in ipairs(DEVICES) do
        local nodes = gate(m, cv, dev)
        if #nodes ~= wantN then
          countBad = countBad + 1
          if detail == nil then detail = name .. '/' .. W .. ' n=' .. #nodes .. ' want ' .. wantN end
        end
        for i = 1, #nodes do
          local n = nodes[i]
          if not n.container then
            local x0, y0, x1, y1 = V.rect(n)
            if x0 < -W / 2 - 0.01 or x1 > W / 2 + 0.01 or y0 < -H / 2 - 0.01
              or y1 > H / 2 + 0.01 then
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
              if detail == nil then detail = name .. ' wide ' .. tostring(n.key) .. ' ' .. tostring(best) end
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
  ok(countBad == 0, '⑨-1 全矩阵节点数正确（14+steps / 观战 5）', countBad .. ' ' .. tostring(detail))
  ok(outBad == 0, '⑨-2 全矩阵非容器节点都在画布内（3 画布 × 2 设备）', outBad .. ' ' .. tostring(outKey))
  ok(alphaBad == 0, '⑨-3 全矩阵形状/文字色 alpha=255（不透明预混）', alphaBad)
  ok(redBad == 0, '⑨-4 全矩阵无红色（红字/红形状都不得出现）', redBad)
  ok(wBad == 0 and hBad == 0, '⑨-5 全矩阵文字不超宽、框高够（含技能效果换行）',
    wBad .. '/' .. hBad .. ' ' .. tostring(detail))
  ok(sBad == 0, '⑨-6 全矩阵 S.lint 0 issue', sBad .. ' ' .. tostring(detail))
  ok(vBad == 0, '⑨-7 全矩阵框架 V.lint（L1–L6）0 issue', vBad .. ' ' .. tostring(detail))
  ok(ovBad == 0, '⑨-8 全矩阵不同 layout 的非容器节点零重叠', ovBad .. ' ' .. tostring(detail))
  local posBad = 0
  for _, c in ipairs(CANVAS) do
    local kk = kOf(c[1], c[2])
    local nPc = gate(M_HOST, { W = c[1], H = c[2] }, 'pc')
    local nMb = gate(M_HOST, { W = c[1], H = c[2] }, 'mobile')
    if not near(nodeOf(nPc, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * kk)
      or not near(nodeOf(nPc, 'mpPlayStatusPillB').pos[2], LAYOUT.pillY * kk)
      or not near(nodeOf(nPc, 'mpPlayHintT').pos[2], LAYOUT.hintYPc * kk)
      or not near(nodeOf(nMb, 'mpPlayHintT').pos[2], LAYOUT.hintYMb * kk)
      or not near(nodeOf(nPc, 'mpPlayBtnB').pos[1], LAYOUT.btnX * kk)
      or not near(nodeOf(nPc, 'mpPlayTimeT').pos[1], LAYOUT.timeX * kk)
      or not near(nodeOf(nPc, 'mpPlayTimeT').pos[2], LAYOUT.timeY * kk)
      or not near(nodeOf(nPc, 'mpPlayTitleT').pos[1], LAYOUT.colX * kk)
      or not near(nodeOf(nPc, 'mpPlayStep4T').pos[2],
        (LAYOUT.itemY - 3 * LAYOUT.itemStep) * kk) then
      posBad = posBad + 1
    end
  end
  ok(posBad == 0, '⑨-9 设计坐标全部 ×k：胶囊/按钮/提示/时间列/清单列位置', posBad)
  local nPcQ = gate(M_HOST, { W = 1600, H = 900 }, 'pc')
  local nMbQ = gate(M_HOST, { W = 1600, H = 900 }, 'mobile')
  ok(yOf(nPcQ, 'mpPlayHintT') < 0 and yOf(nMbQ, 'mpPlayHintT') > 0
    and yOf(nMbQ, 'mpPlayHintT') < yOf(nMbQ, 'mpPlayBtnB'),
    '⑨-10 设备差异只动提示行：PC 在底部（负 y），移动端在按钮下方（正 y 且低于按钮）')
  local nArr = S.gate(M_HOST, { canvas = { 1600, 900 } })
  local nDef = S.gate(M_HOST, {})
  ok(#nArr == #KEYS_FULL and near(yOf(nArr, 'mpPlayHintT'), LAYOUT.hintYPc * 1.25)
    and #nDef == #KEYS_FULL and near(yOf(nDef, 'mpPlayHintT'), LAYOUT.hintYPc * 1.25),
    '⑨-11 canvas 支持数组形态 {W,H}/{1600,900}；缺省 1600×900')
  local nSmall = S.gate(M_HOST, { canvas = { 800, 600 } })
  local nBig = S.gate(M_HOST, { canvas = { 2560, 1440 } })
  ok(near(nodeOf(nSmall, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * 1)
    and near(nodeOf(nBig, 'mpPlayStatusPillB').pos[1], LAYOUT.pillX * 2),
    '⑨-12 k 夹在 [1,2]：800×600⇒1，2560×1440⇒2')
end
sec9()

---------------------------------------------------------------------------
-- ⑩ 自检负例：种违规必须被抓（判据本身也要有测试）
---------------------------------------------------------------------------
local function sec10()
  local function one(n) return { n } end
  local mRedShape = { key = 'badRed', tpl = 'cell', pos = { 0, 0 }, size = { 10, 10 }, color = CFG.COL_RED }
  ok(hasCode(MP.lint(one(mRedShape)), 'N_RED'), '⑩-1 种一个红框 ⇒ N_RED 抓到')
  local mRedText = { key = 'badRedT', tpl = 'stext', pos = { 0, 0 }, size = { 100, 30 },
    text = '红字', font = 16, fcolor = CFG.COL_RED }
  ok(hasCode(MP.lint(one(mRedText)), 'N_RED'), '⑩-2 种一条红字 ⇒ N_RED 抓到')
  local mWide = { key = 'badWide', tpl = 'stext', pos = { 0, 0 }, size = { 10, 30 },
    text = '这是一段特别特别长的文字', font = 16, fcolor = INK }
  ok(hasCode(MP.lint(one(mWide)), 'N_TEXT_W'), '⑩-3 种一条超宽字 ⇒ N_TEXT_W 抓到')
  local mShort = { key = 'badShort', tpl = 'stext', pos = { 0, 0 }, size = { 200, 10 },
    text = 'hello', font = 16, fcolor = INK }
  ok(hasCode(MP.lint(one(mShort)), 'N_TEXT_H'), '⑩-4 种一个框高不足的文字 ⇒ N_TEXT_H 抓到')
  local mSmallHit = { key = 'badHit', tpl = 'hit', pos = { 0, 0 }, size = { 20, 20 },
    hitId = 'x', layout = 'hit.x' }
  ok(hasCode(MP.lint(one(mSmallHit)), 'N_HIT_SIZE'), '⑩-5 种一个 20×20 小热区 ⇒ N_HIT_SIZE 抓到')
  local mNoId = { key = 'badHitId', tpl = 'hit', pos = { 0, 0 }, size = { 200, 60 }, layout = 'hit.x' }
  ok(hasCode(MP.lint(one(mNoId)), 'N_HIT_ID'), '⑩-6 种一个缺 hitId 的热区 ⇒ N_HIT_ID 抓到')
  local mOvl = {
    { key = 'h1', tpl = 'hit', pos = { 0, 0 }, size = { 100, 60 }, hitId = 'a', layout = 'hit.a' },
    { key = 'h2', tpl = 'hit', pos = { 10, 0 }, size = { 100, 60 }, hitId = 'b', layout = 'hit.b' },
  }
  ok(hasCode(MP.lint(mOvl), 'N_HIT_OVERLAP'), '⑩-7 种两个重叠热区 ⇒ N_HIT_OVERLAP 抓到')
  local many = {}
  for i = 1, 41 do
    many[i] = { key = 'n' .. i, tpl = 'cell', pos = { 0, 0 }, size = { 1, 1 }, color = CFG.THEME.card }
  end
  ok(hasCode(MP.lint(many), 'N_BUDGET'), '⑩-8 种 41 个节点 ⇒ N_BUDGET 抓到')
  local twoLayout = {
    { key = 'a', tpl = 'cell', pos = { 0, 0 }, size = { 100, 50 }, color = CFG.THEME.card, layout = 'A' },
    { key = 'b', tpl = 'cell', pos = { 0, 0 }, size = { 100, 50 }, color = CFG.THEME.card, layout = 'B' },
  }
  ok(hasCode(MP.lint(twoLayout), 'N_LAYOUT_OVERLAP'), '⑩-9 种两个不同 layout 的重叠件 ⇒ N_LAYOUT_OVERLAP 抓到')
  local midHit = { key = 'midHit', tpl = 'hit', pos = { 0, 0 }, size = { 100, 60 },
    hitId = 'mid', layout = 'hit.mid', container = true }
  ok(#MP.lint(one(midHit)) == 0
    and hasCode(S.lint(one(midHit), { canvas = { 1600, 900 } }), 'N_HIT_SIZE'),
    '⑩-10 S.lint 按 k 缩放命中区下限')
  ok(#MP.lint(N_HOST) == 0, '⑩-11 真实一屏直接过 MP.lint（判据不误杀）')
  local bad = 0
  for _, c in ipairs(CANVAS) do
    for _, dev in ipairs(DEVICES) do
      local nodes = gate(M_HOST, { W = c[1], H = c[2] }, dev)
      if #S.lint(nodes, { canvas = { W = c[1], H = c[2] } }) ~= 0 then bad = bad + 1 end
    end
  end
  ok(bad == 0, '⑩-12 真实一屏 3 画布 × 2 设备：S.lint 全 0 issue', bad)
end
sec10()

---------------------------------------------------------------------------
-- ⑪ kit 注入与自建同形 / 无 kit 也过 lint / 层序收口
---------------------------------------------------------------------------
local function sec11()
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
  ok(diff == 0, '⑪-1 注入 kit 与自建缺省文字节点同形', diff .. ' ' .. tostring(detail))
  local snBad = 0
  for _, c in ipairs(CANVAS) do
    for _, dev in ipairs(DEVICES) do
      local nodes = SN.gate(M_HOST, { canvas = { W = c[1], H = c[2] }, device = dev })
      if #S.lint(nodes, { canvas = { W = c[1], H = c[2] } }) ~= 0 then snBad = snBad + 1 end
      if #V.lint(nodes) ~= 0 then snBad = snBad + 1 end
    end
  end
  ok(snBad == 0, '⑪-2 不注入 kit 的实例 3 画布 × 2 设备：S.lint / V.lint 全 0 issue', snBad)
  ok(#hitNodes(SN.gate(M_UNLOCK, { canvas = CV })) == 1
    and keysEqual(SN.gate(M_SPEC, { canvas = CV }), KEYS_SPEC),
    '⑪-3 无 kit 时热区/观战节点集合不变')
  ok(LAY.order(MP.LAYER.hit) > LAY.order(MP.LAYER.shape)
    and LAY.order(MP.LAYER.shape) == LAY.order(MP.LAYER.text),
    '⑪-4 层序：热区(touch) 在 形状/文字(card) 之上')
  local okAll = true
  for _, pair in ipairs(MATRIX) do
    local m = pair[2]
    if type(S.gate(m, { canvas = CV })) ~= 'table' or type(SN.gate(m, { canvas = CV })) ~= 'table' then
      okAll = false
    end
  end
  ok(okAll, '⑪-5 全 matrix × 两实例（kit / 无 kit）gate 均返回节点数组（不崩）')
end
sec11()

---------------------------------------------------------------------------
-- ⑫ 逐步引导 × 设备 × 画布；自定义文案；未知步骤回落
---------------------------------------------------------------------------
for _, device in ipairs(DEVICES) do
  for _, action in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1', 'done' }) do
    for _, c in ipairs(CANVAS) do
      local cv = { W = c[1], H = c[2] }
      local m = { role = 1, practiceDone = (action == 'done'), nextAction = action,
        steps = (action == 'done') and HOST_STEPS or { action }, completed = 0,
        secondsLeft = 40, fullSeconds = 60 }
      local n = gate(m, cv, device)
      local key = action == 'done' and (device == 'mobile' and 'doneMobile' or 'done')
        or ((device == 'mobile' and 'stepMobile_' or 'step_') .. action)
      ok(textOf(n, 'mpPlayTipT') == COPY[key]
        and #S.lint(n, { canvas = cv }) == 0 and #V.lint(n) == 0,
        '逐步引导 ' .. device .. '/' .. action .. '/' .. cv.W)
      local spec = gate({ spectator = true, nextAction = action, steps = { action } },
        cv, device)
      ok(textOf(spec, 'mpPlayTipT') == nil and #spec == 5,
        '观战隔离引导 ' .. device .. '/' .. action .. '/' .. cv.W)
    end
  end
end
local custom = deepCopy(CFG.COPY)
custom.mp.play.step_rot = '自定义旋转步骤'
local customView = MP.new { config = CFG, layers = LAY, copy = custom }
ok(textOf(customView.gate({ role = 0, steps = MIRROR_STEPS, completed = 0, practiceDone = false,
  nextAction = 'rot' }, { canvas = CV }), 'mpPlayTipT') == custom.mp.play.step_rot,
  '逐步引导取注入文案')
ok(textOf(gate({ nextAction = 'unknown' }, CV), 'mpPlayTipT') == COPY.hint,
  '未知步骤回落通用引导')

print(string.format('\n== view_mpplay_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)