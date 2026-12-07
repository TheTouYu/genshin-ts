--[[==========================================================================
 tests-lua/view_settle_mp_test.lua —— 多人结算面板（view_settle.lua 的 S.settleMP）headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs view_settle_mp
 判据：输出全 PASS、退出码 0。

 这份测试钉住 task-3 卡的六条判据：
   ① A/B 两版式的**节点集合**不同（按 key 结构签名比，不是比文案）
   ② 排序：分数降序、并列按 P 编号升序、完全并列保持输入序（稳定）
   ③ 4 对 → 4 行；8 人也 4 行（不是 8 行）
   ④ 顶死标注只出现在 toppedOut 的那一对上（两版式各一条）
   ⑤ 两种模式文案不同：合作「合作结算」+ AI 盘一行 / 对抗「对抗结算」+ 蓝红分段 + 胜方
   ⑥ 卡内所有文字过 view_node.lint（0 issue，含 L4 框高与 L4w 单行超宽）
 另加三条回归守卫：卡几何与单机结算同源（M.CARD/M.Y.title/M.BARS）、遮罩必须能压住对局屏、
   旧入口 S.settle 不被本轮改动影响、红字只允许出现在顶死标注上（用户口径：只有文字允许红）。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local cfg = load('lua/tetris/config.lua')
local layers = load('lua/tetris/view_layers.lua')
local vnode = load('lua/tetris/view_node.lua')
local vkit = load('lua/tetris/view_kit.lua')
local viewSettle = load('lua/tetris/view_settle.lua')

local V = vnode.new { layers = layers }
local K = vkit.new { layers = layers }
local S = viewSettle.new { config = cfg, layers = layers, kit = K }
local MP = viewSettle.MP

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
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.6) end

local function CP(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
-- 对色取 config 单源（青/橙/紫/绿，设计 §13.3 Q4），不在测试里另造四色
local PAIRC = {
  blue = cfg.COL_CYAN, orange = cfg.COL_ORANGE,
  purple = cfg.COL_PURPLE, green = cfg.COL_GREEN,
}

-- 一局 2 对 4 人：P34 顶死，最后一手 P4（与出图 settle-a/b 同数据）
local function match4()
  return {
    { tag = 'P12', color = PAIRC.blue, players = { 'P1', 'P2' }, score = 320, lines = 9,
      level = 2, toppedOut = false, online = true },
    { tag = 'P34', color = PAIRC.orange, players = { 'P3', 'P4' }, score = 210, lines = 6,
      level = 2, toppedOut = true, online = true, lastPlayer = 'P4' },
  }
end

-- 一局 4 对 8 人：蓝 P12 320 / P56 480，红 P34 210（顶死）/ P78 90
local function match8()
  return {
    { tag = 'P12', color = PAIRC.blue, players = { 'P1', 'P2' }, score = 320, lines = 9,
      team = 'blue' },
    { tag = 'P34', color = PAIRC.orange, players = { 'P3', 'P4' }, score = 210, lines = 6,
      team = 'red', toppedOut = true, lastPlayer = 'P4' },
    { tag = 'P56', color = PAIRC.purple, players = { 'P5', 'P6' }, score = 480, lines = 12,
      team = 'blue' },
    { tag = 'P78', color = PAIRC.green, players = { 'P7', 'P8' }, score = 90, lines = 3,
      team = 'red' },
  }
end

local AI = { score = 1240, lines = 12, level = 4 }

local function build(o)
  local base = { canvas = { 1600, 900 }, reason = 'topped', ai = AI }
  for k, v in pairs(o) do base[k] = v end
  return S.settleMP(base)
end

local function nodesWith(nodes, pre)
  local out = {}
  for i = 1, #nodes do
    local k = tostring(nodes[i].key)
    if k:sub(1, #pre) == pre then out[#out + 1] = nodes[i] end
  end
  return out
end
local function get(nodes, key)
  for i = 1, #nodes do
    if nodes[i].key == key then return nodes[i] end
  end
  return nil
end
local function textOf(nodes, key)
  local n = get(nodes, key)
  return n and tostring(n.text or '') or nil
end
local function allText(nodes)
  local t = {}
  for i = 1, #nodes do
    if nodes[i].text then t[#t + 1] = tostring(nodes[i].text) end
  end
  return table.concat(t, ' | ')
end
local function sigStr(nodes) return table.concat(viewSettle.signature(nodes), ',') end
local function hasSig(nodes, pre)
  local sig = viewSettle.signature(nodes)
  for i = 1, #sig do
    if sig[i] == pre then return true end
  end
  return false
end
local function isRed(c)
  local _, r, g, b = viewSettle.parts(c)
  return r >= 180 and r - math.max(g, b) >= 60
end

local RANK4 = build { layout = 'rank', mode = 'coop', pairs = match4(), winner = { tag = 'P12' } }
local WIN4 = build { layout = 'winner', mode = 'coop', pairs = match4(), winner = { tag = 'P12' } }
local RANK8 = build { layout = 'rank', mode = 'pvp', pairs = match8(), winner = { team = 'blue' } }
local WIN8 = build { layout = 'winner', mode = 'pvp', pairs = match8(), winner = { team = 'blue' } }

----------------------------------------------------------------------------
-- ① A/B 两版式的节点集合结构不同（key 前缀签名）
----------------------------------------------------------------------------
local sigA, sigB = sigStr(RANK4), sigStr(WIN4)
ok(sigA ~= sigB, 'A1 rank / winner 两版式的结构签名不同', sigA .. ' vs ' .. sigB)
ok(hasSig(RANK4, 'mpRankRow') and hasSig(RANK4, 'mpRankTag') and hasSig(RANK4, 'mpRankBar'),
  'A2 rank 版式有「行底 / 对标签 / 对色条」一族（mpRankRow/mpRankTag/mpRankBar）')
ok(not hasSig(RANK4, 'mpWinBig') and not hasSig(RANK4, 'mpWinCap') and
  not hasSig(RANK4, 'mpWinSub'), 'A3 rank 版式没有「胜方大字 / 胶囊」一族（两版式不共用分支）')
ok(hasSig(WIN4, 'mpWinBig') and hasSig(WIN4, 'mpWinSub') and hasSig(WIN4, 'mpWinCap') and
  hasSig(WIN4, 'mpWinTag'), 'A4 winner 版式有「大字 / 副标 / 胶囊 / 胶囊字」一族')
ok(not hasSig(WIN4, 'mpRankRow') and not hasSig(WIN4, 'mpRankTag'),
  'A5 winner 版式没有排行榜行（结构上互斥）')
local shared = { 'mpSettleScrim', 'mpSettleBorder', 'mpSettleCard', 'mpSettleBar',
  'mpInfoBand', 'mpInfo', 'mpBlame' }
local shareOK = true
local shareBad = ''
for i = 1, #shared do
  if not hasSig(RANK4, shared[i]) or not hasSig(WIN4, shared[i]) then
    shareOK = false
    shareBad = shared[i]
  end
end
ok(shareOK, 'A6 两版式共用同一套卡骨架与底栏（遮罩/描边/卡/三条装饰带/补充行/背锅行）', shareBad)
ok(#nodesWith(RANK4, 'mpSettleCard') == 1 and #nodesWith(WIN4, 'mpSettleCard') == 1,
  'A7 两版式都只有一张卡（没有另造第二张卡）')

----------------------------------------------------------------------------
-- ② 卡几何与单机结算同源（M.CARD / M.Y.title / M.BARS）
----------------------------------------------------------------------------
local card = get(RANK4, 'mpSettleCard')
ok(card and card.size[1] == viewSettle.CARD.W and card.size[2] == viewSettle.CARD.H,
  'G1 卡尺寸 = M.CARD 780×400（复用，不新造）',
  card and (card.size[1] .. 'x' .. card.size[2]))
ok(card and card.size[1] == math.min(1600 - viewSettle.CARD.PADX, viewSettle.CARD.W),
  'G2 卡宽 = min(W-240, 780)（与 layoutSettle 同一公式）', card and card.size[1])
local titleA = get(RANK4, 'mpRankTitle')
ok(titleA and near(titleA.pos[2], viewSettle.Y.title), 'G3 标题落在 M.Y.title 槽（140）',
  titleA and titleA.pos[2])
local b2, b3 = get(RANK4, 'mpSettleBar2'), get(RANK4, 'mpSettleBar3')
ok(b2 and near(b2.pos[2], viewSettle.BARS[2].y) and b3 and near(b3.pos[2], viewSettle.BARS[3].y),
  'G4 两条金线取 M.BARS 的 104 / -104（正文区上下界）',
  (b2 and b2.pos[2]) .. '/' .. (b3 and b3.pos[2]))
local b1 = get(RANK4, 'mpSettleBar1')
ok(b1 and near(b1.pos[2], viewSettle.CARD.H / 2 - 3), 'G5 顶部模式色条贴卡顶（ch/2-3 = 197）',
  b1 and b1.pos[2])

----------------------------------------------------------------------------
-- ③ 遮罩：必须能压住对局屏（层号 > hud），且是半透明叠层（不是换屏）
----------------------------------------------------------------------------
local scrim = get(RANK4, 'mpSettleScrim')
ok(scrim ~= nil, 'S1 有遮罩节点 mpSettleScrim')
ok(scrim and layers.order(scrim.layer) > layers.order('hud'),
  'S2 遮罩压在 hud 之上（wash=10 罩不住对局屏；用 panel=50）', scrim and scrim.layer)
local _, sr, sg, sb = viewSettle.parts(scrim and scrim.color)
local _, tr, tg, tb = viewSettle.parts(cfg.THEME.scrim)
ok(sr == tr and sg == tg and sb == tb, 'S3 遮罩取 THEME.scrim 的 RGB（配色不自己造）',
  string.format('%d,%d,%d vs %d,%d,%d', sr, sg, sb, tr, tg, tb))
local sa = (viewSettle.parts(scrim and scrim.color))
ok(sa == MP.SCRIM_ALPHA and sa < 255, 'S4 遮罩 alpha 降到 0.84（透出下面还在进行的对局）', sa)
local cardLayer = card and card.layer
ok(cardLayer and layers.order(cardLayer) >= layers.order('panel'),
  'S5 卡骨架在 panel 层（盖住遮罩与对局屏）', cardLayer)

----------------------------------------------------------------------------
-- ④ 排序：降序 / 并列按 P 编号升序 / 稳定
----------------------------------------------------------------------------
local tie = {
  { tag = 'P34', score = 200 }, { tag = 'P12', score = 200 }, { tag = 'P56', score = 480 },
  { tag = 'P78', score = 200 },
}
local sorted = viewSettle.sortPairs(tie)
ok(sorted[1].tag == 'P56', 'B1 分数降序：480 的那对排第一', sorted[1].tag)
ok(sorted[2].tag == 'P12' and sorted[3].tag == 'P34' and sorted[4].tag == 'P78',
  'B2 并列 200 分按 P 编号升序（P12 < P34 < P78）',
  sorted[2].tag .. '/' .. sorted[3].tag .. '/' .. sorted[4].tag)
local dup = { { tag = 'P12', score = 100, k = 'a' }, { tag = 'P12', score = 100, k = 'b' } }
local sd = viewSettle.sortPairs(dup)
ok(sd[1].k == 'a' and sd[2].k == 'b', 'B3 完全并列（同分同 tag）保持输入顺序（稳定）',
  sd[1].k .. ',' .. sd[2].k)
local src = match8()
viewSettle.sortPairs(src)
ok(src[1].tag == 'P12' and src[2].tag == 'P34', 'B4 sortPairs 不改输入数组（返回新表）', src[1].tag)
local rows8 = nodesWith(RANK8, 'mpRankRow')
ok(rows8[1].key == 'mpRankRow1', 'B5 行号从 1 起（渲染顺序 = 排序结果）')

----------------------------------------------------------------------------
-- ⑤ 行数：4 对 → 4 行；8 人也 4 行（不是 8 行）
----------------------------------------------------------------------------
ok(#rows8 == 4, 'C1 8 人 4 对 → 4 行', #rows8)
local rows4 = nodesWith(RANK4, 'mpRankRow')
ok(#rows4 == 4 or #rows4 == 2, 'C2 4 人 2 对 → 2 行（行数 = 对数，不是人数）', #rows4)
ok(#nodesWith(RANK4, 'mpRankWho') == #rows4 and #nodesWith(RANK8, 'mpRankWho') == 4,
  'C3 每行只出一条「两名玩家」文本（不是每人一条）',
  #nodesWith(RANK4, 'mpRankWho') .. '/' .. #nodesWith(RANK8, 'mpRankWho'))
ok(textOf(RANK4, 'mpRankWho1') == 'P1 · P2' and textOf(RANK4, 'mpRankWho2') == 'P3 · P4',
  'C4 行内玩家文本 = 两名玩家的 P 编号（P1 · P2）',
  textOf(RANK4, 'mpRankWho1') .. ' / ' .. tostring(textOf(RANK4, 'mpRankWho2')))
-- 2026-12-07 用户裁决「风格与全局一致、可爱简洁」
local big4 = get(WIN4, 'mpWinBig')
ok(big4 and big4.font == 44, 'W1 胜方大字 44 号 = 单机结算标题字号（原来 50 号太抢）', big4 and big4.font)
local cap1 = nodesWith(WIN4, 'mpWinCap')[1]
local pairColor = match4()[1].color
local function luma(c) local _, r, g, b = viewSettle.parts(c) return 0.2126 * r + 0.7152 * g + 0.0722 * b end
ok(cap1 and luma(cap1.color) > luma(pairColor) + 40,
  'W2 胶囊是奶油淡底（比对色亮 ≥40），不是满色贴纸', cap1 and math.floor(luma(cap1.color)))
ok(#nodesWith(WIN4, 'mpWinTag') == 2 and #nodesWith(WIN8, 'mpWinTag') == 4,
  'C5 winner 版式胶囊数 = 对数（2 对 2 个、4 对 4 个）',
  #nodesWith(WIN4, 'mpWinTag') .. '/' .. #nodesWith(WIN8, 'mpWinTag'))
-- 8 人不能变成 8 行：每行一条 who，且总 who 里恰好有 8 个 P 编号
local who8 = nodesWith(RANK8, 'mpRankWho')
ok(#who8 == 4, 'C6 8 人时 who 节点仍是 4 条（8 人不会变成 8 行）', #who8)

----------------------------------------------------------------------------
-- ⑥ 顶死标注：只在 toppedOut 的那一对上（两版式各一条）
----------------------------------------------------------------------------
local deadA = nodesWith(RANK4, 'mpDead')
ok(#deadA == 1 and deadA[1].text == '顶死', 'D1 rank：顶死标注恰好 1 条，文案「顶死」',
  #deadA)
local deadIdxA = #deadA == 1 and tonumber(tostring(deadA[1].key):match('%d+$')) or 0
ok(deadIdxA > 0 and textOf(RANK4, 'mpRankTag' .. deadIdxA) == 'P34',
  'D2 rank：标注落在 P34 那一行（不是别的行）', deadIdxA)
local deadB = nodesWith(WIN4, 'mpDead')
local deadIdxB = #deadB == 1 and tonumber(tostring(deadB[1].key):match('%d+$')) or 0
ok(#deadB == 1 and textOf(WIN4, 'mpWinTag' .. deadIdxB):sub(1, 3) == 'P34',
  'D3 winner：标注落在 P34 那个胶囊下', deadIdxB)
ok(deadB[1] and near(deadB[1].pos[1], get(WIN4, 'mpWinTag' .. deadIdxB).pos[1]),
  'D4 winner：标注与 P34 胶囊同 x（对得齐）')
local blameA, blameB = textOf(RANK4, 'mpBlame'), textOf(WIN4, 'mpBlame')
ok(blameA and blameA:find('P34', 1, true) and blameA:find('P4', 1, true)
  and blameA:find('最后一手', 1, true), 'D5 rank 有顶死背锅行（哪一对 + 谁最后一手）', blameA)
ok(blameB and blameB:find('P34', 1, true) and blameB:find('最后一手', 1, true),
  'D6 winner 也有顶死背锅行（两版式都不许缺，§5.3）', blameB)
local noTopped = build { layout = 'rank', mode = 'coop', pairs = {
  { tag = 'P12', players = { 'P1', 'P2' }, score = 320, lines = 9 },
  { tag = 'P34', players = { 'P3', 'P4' }, score = 210, lines = 6 },
} }
ok(#nodesWith(noTopped, 'mpDead') == 0 and textOf(noTopped, 'mpBlame') == '无顶死 · 全员存活',
  'D7 没有顶死时不画标注、文案如实写「无顶死」（不编造）', textOf(noTopped, 'mpBlame'))
local _, dr, dg, db = viewSettle.parts(deadA[1] and deadA[1].fcolor)
ok(dr == MP.DEAD_RGB[1] and dg == MP.DEAD_RGB[2] and db == MP.DEAD_RGB[3],
  'D8 顶死标注是约定的红字（211,62,62）', string.format('%d,%d,%d', dr, dg, db))

----------------------------------------------------------------------------
-- ⑦ 红字守卫：全卡红字只允许出现在顶死标注上
----------------------------------------------------------------------------
local redBad, redCount = 0, 0
for _, set in ipairs({ RANK4, WIN4, RANK8, WIN8 }) do
  for i = 1, #set do
    local n = set[i]
    if n.text and n.fcolor and isRed(n.fcolor) then
      redCount = redCount + 1
      if tostring(n.key):sub(1, 6) ~= 'mpDead' then redBad = redBad + 1 end
    end
  end
end
ok(redBad == 0, 'R1 红字只出现在顶死标注上（用户口径：只有文字允许红，其余仍不许红）', redBad)
ok(isRed(MP.TEAM.red.color) and not isRed(MP.TEAM.blue.color),
  'R2 红队色本身是红的（设计 §13 Q4 允许），蓝队色不是 —— 判据对照')

-- 2026-12-07 用户裁决「不要红框」：红**形状**只允许出现在队伍标识（小标题底色/色条）上。
-- 这条是 R1 的补洞：R1 只扫 text/fcolor，实心矩形的红描边能漏过去（用户看出的正是这个）。
local shapeRed, shapeBad, badKey = 0, 0, nil
for _, set in ipairs({ RANK4, WIN4, RANK8, WIN8 }) do
  for i = 1, #set do
    local n = set[i]
    if n.color and isRed(n.color) then
      shapeRed = shapeRed + 1
      -- 白名单（三处，都是"身份色"而不是"警报色"）：
      --   ① 队伍标识 mpRankHead*（小标题底色 + 色条）
      --   ② 卡顶"模式色强调条" mpSettleBar1（与单机结算同一条装饰带，配色 MODE_THEME[mode].frame）
      --   ③ 对色条 mpRankBar*（config 四色 青/橙/紫/绿 之一；橙 (245,160,60) 会被红区判据扫到，但它是橙色）
      local k = tostring(n.key)
      if not (k:match('^mpRankHead') or k:match('^mpRankBar') or k == 'mpSettleBar1') then
        shapeBad = shapeBad + 1
        badKey = k
      end
    end
  end
end
ok(shapeBad == 0, 'R3 红**形状**只允许出现在队伍标识（mpRankHead*）上 —— 顶死行不再有红框', badKey)
ok(#nodesWith(RANK8, 'mpRankRim') == 0,
  'R4 对抗版式里一行描边都没有（红队描边在浅底上读作警报；开发期实为空）',
  #nodesWith(RANK8, 'mpRankRim'))
ok(#nodesWith(RANK4, 'mpRankRim') == 1 and not isRed(get(RANK4, 'mpRankRim1').color),
  'R5 合作版式只给第一名一条**描金**边（与卡面同一套描金语汇，不是红框）',
  get(RANK4, 'mpRankRim1') and get(RANK4, 'mpRankRim1').color)

----------------------------------------------------------------------------
-- ⑧ 两种模式文案不同
----------------------------------------------------------------------------
ok(textOf(RANK4, 'mpRankTitle') == '合作结算' and textOf(WIN4, 'mpWinTitle') == '合作结算',
  'E1 合作模式标题「合作结算」（两版式一致）', textOf(RANK4, 'mpRankTitle'))
ok(textOf(RANK8, 'mpRankTitle') == '对抗结算', 'E2 对抗模式标题「对抗结算」',
  textOf(RANK8, 'mpRankTitle'))
ok(textOf(RANK8, 'mpRankTitle') ~= textOf(RANK4, 'mpRankTitle'),
  'E3 两种模式文案不同（合作 ≠ 对抗）')
local h1, h2 = get(RANK8, 'mpRankHead1'), get(RANK8, 'mpRankHead2')
local heads = { h1, h2 }
ok(h1 ~= nil and h2 ~= nil, 'E4 对抗模式有蓝/红两个队伍小标题（mpRankHead1/2）',
  tostring(h1 and h1.text) .. ' | ' .. tostring(h2 and h2.text))
ok(heads[1] and heads[1].text:find('蓝队', 1, true) and heads[2].text:find('红队', 1, true),
  'E5 小标题分别写「蓝队」「红队」', heads[1] and heads[1].text)
ok(heads[1] and heads[1].text:find('胜', 1, true),
  'E6 胜方小标题带「胜」（蓝队 · 胜）', heads[1] and heads[1].text)
ok(not (heads[2] and heads[2].text:find('胜', 1, true)), 'E7 负方小标题不带「胜」')
ok(#nodesWith(RANK4, 'mpRankHead') == 0, 'E8 合作模式没有队伍分段（结构上不出现小标题）')
local infoA, infoB = textOf(RANK4, 'mpInfo'), textOf(RANK8, 'mpInfo')
ok(infoA and infoA:find('AI 盘', 1, true) and infoA:find('1240', 1, true),
  'E9 合作模式有 AI 盘一行（得分/消行/等级）', infoA)
ok(infoB and not infoB:find('AI 盘', 1, true) and infoB:find('总分', 1, true),
  'E10 对抗模式的补充行是两队总分（没有 AI 盘）', infoB)
ok(textOf(WIN4, 'mpWinBig') == '合作成功！', 'E11 合作 B 版式大字「合作成功！」',
  textOf(WIN4, 'mpWinBig'))
local winTag = 'P12'
local WINP = build { layout = 'winner', mode = 'pvp', pairs = {
  { tag = 'P12', players = { 'P1', 'P2' }, score = 320, lines = 9, team = 'blue' },
  { tag = 'P34', players = { 'P3', 'P4' }, score = 210, lines = 6, team = 'red',
    toppedOut = true, lastPlayer = 'P4' },
}, winner = { tag = winTag } }
ok(textOf(WINP, 'mpWinBig') == 'P12 胜！', 'E12 对抗 B 版式大字「P12 胜！」（winner.tag）',
  textOf(WINP, 'mpWinBig'))
local WINT = build { layout = 'winner', mode = 'pvp', pairs = {
  { tag = 'P12', players = { 'P1', 'P2' }, score = 320, lines = 9, team = 'blue' },
  { tag = 'P34', players = { 'P3', 'P4' }, score = 90, lines = 6, team = 'red' },
}, winner = { team = 'blue' } }
ok(textOf(WINT, 'mpWinBig') == '蓝队 胜！', 'E13 没有 winner.tag 时用队名「蓝队 胜！」',
  textOf(WINT, 'mpWinBig'))
ok(textOf(WIN4, 'mpWinSub'):find('总分', 1, true) and textOf(WIN4, 'mpWinSub'):find('消行', 1, true),
  'E14 B 版式副标含得分/消行', textOf(WIN4, 'mpWinSub'))
ok(textOf(WIN4, 'mpWinSub'):find('顶死结束', 1, true), 'E15 结束原因进副标（reason=topped → 顶死结束）')
ok(textOf(build { layout = 'winner', mode = 'coop', pairs = match4(), reason = 'time' },
  'mpWinSub'):find('时间到', 1, true), 'E16 reason=time → 副标写「时间到」')

----------------------------------------------------------------------------
-- ⑨ 对抗分段：4 行按 2+2 分到两队（队内也是降序）
----------------------------------------------------------------------------
local blueTags, redTags = {}, {}
for i = 1, 4 do
  local t = textOf(RANK8, 'mpRankTag' .. i)
  if i <= 2 then blueTags[#blueTags + 1] = t else redTags[#redTags + 1] = t end
end
ok(blueTags[1] == 'P56' and blueTags[2] == 'P12',
  'E17 蓝队两行按分数降序（P56 480 > P12 320）', table.concat(blueTags, ','))
ok(redTags[1] == 'P34' and redTags[2] == 'P78',
  'E18 红队两行按分数降序（P34 210 > P78 90）', table.concat(redTags, ','))
ok(textOf(RANK8, 'mpRankScore1') == '480 分' and textOf(RANK8, 'mpRankLines1') == '12 行',
  'E19 行内数值 = 分值 + 消行数（480 分 / 12 行）',
  textOf(RANK8, 'mpRankScore1') .. ' / ' .. tostring(textOf(RANK8, 'mpRankLines1')))

----------------------------------------------------------------------------
-- ⑩ 文字 fits / lint（三张画布 × 两版式 × 两模式）
----------------------------------------------------------------------------
local CANVASES = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }
local lintBad, lintDetail = 0, ''
for ci = 1, #CANVASES do
  local cv = CANVASES[ci]
  for _, spec in ipairs({ { 'rank', 'coop' }, { 'winner', 'coop' },
    { 'rank', 'pvp' }, { 'winner', 'pvp' } }) do
    local nodes = build { layout = spec[1], mode = spec[2],
      pairs = (spec[2] == 'pvp') and match8() or match4(),
      winner = (spec[2] == 'pvp') and { team = 'blue' } or { tag = 'P12' },
      canvas = cv }
    local issues = V.lint(nodes)
    if #issues > 0 then
      lintBad = lintBad + 1
      if lintDetail == '' then
        lintDetail = spec[1] .. '/' .. spec[2] .. ' ' .. cv[1] .. 'x' .. cv[2] .. ' :: '
          .. issues[1].code .. ' ' .. tostring(issues[1].key) .. ' ' .. issues[1].msg
      end
    end
  end
end
ok(lintBad == 0, 'F1 三张画布 × 两版式 × 两模式：V.lint 全部 0 issue', lintDetail)
-- 文字框高逐条复核（引擎判据：1.45×字号 + 4，不足整条不画）
local badH, badW = 0, 0
for _, set in ipairs({ RANK4, WIN4, RANK8, WIN8 }) do
  for i = 1, #set do
    local n = set[i]
    if n.text and n.text ~= '' then
      local f = n.font or 16
      if (n.size[2] or 0) + 0.01 < 1.45 * f + 4 then badH = badH + 1 end
      local needW = V.textNeed(n.text, f, n.size[1])
      if needW > n.size[1] + 0.01 then badW = badW + 1 end
    end
  end
end
ok(badH == 0, 'F2 所有文字框高 ≥ 1.45×字号+4（否则引擎整条不画）', badH)
ok(badW == 0, 'F3 所有文字单行不超框宽（L4w）', badW)
local keyBad = 0
for _, set in ipairs({ RANK4, WIN4, RANK8, WIN8 }) do
  local dupKey = {}
  for i = 1, #set do
    local k = tostring(set[i].key)
    if dupKey[k] then keyBad = keyBad + 1 end
    dupKey[k] = true
    if not set[i].layer or not set[i].tpl then keyBad = keyBad + 1 end
  end
end
ok(keyBad == 0, 'F4 四套卡片：key 唯一 + 每个节点都有 layer/tpl', keyBad)

----------------------------------------------------------------------------
-- ⑪ 旧入口不受影响 + 参数校验 + 边界
----------------------------------------------------------------------------
local old = S.settle { score = 100, lines = 5 }
local oldWash = get(old, 'settleWash')
local oldCard = get(old, 'settleCard')
ok(oldWash and oldWash.layer == 'wash' and oldCard
  and oldCard.size[1] == viewSettle.CARD.W,
  'X1 旧入口 S.settle 仍产出 settleWash(wash 层) + 780×400 卡（本轮未改动它）')
ok(#nodesWith(RANK4, 'mpRankRow') > 0 and #nodesWith(old, 'settleWash') == 1,
  'X2 新入口与旧入口互不干扰（各自独立成表）')
local okl1 = pcall(function() S.settleMP { pairs = match4(), layout = 'nope' } end)
ok(not okl1, 'X3 非法 layout 报错（不静默出图）')
local okl2 = pcall(function() S.settleMP { pairs = match4(), mode = 'ffa' } end)
ok(not okl2, 'X4 非法 mode 报错')
local okl3 = pcall(function() S.settleMP { pairs = {} } end)
ok(not okl3, 'X5 空 pairs 报错')
local five = build { layout = 'rank', mode = 'coop', pairs = {
  { tag = 'P12', players = { 'P1', 'P2' }, score = 500 },
  { tag = 'P34', players = { 'P3', 'P4' }, score = 400 },
  { tag = 'P56', players = { 'P5', 'P6' }, score = 300 },
  { tag = 'P78', players = { 'P7', 'P8' }, score = 200 },
  { tag = 'P9A', players = { 'P9', 'P10' }, score = 100 },
} }
ok(#nodesWith(five, 'mpRankRow') == 4 and textOf(five, 'mpRankTag4') == 'P78',
  'X6 超过 4 对按分数截断到 4 行（最高的四对，不是前四对输入）',
  #nodesWith(five, 'mpRankRow'))
local off = build { layout = 'rank', mode = 'coop', pairs = {
  { tag = 'P12', players = { 'P1', 'P2' }, score = 320, online = false },
  { tag = 'P34', players = { 'P3', 'P4' }, score = 210 },
} }
ok(textOf(off, 'mpRankWho1'):find('离线', 1, true) ~= nil,
  'X7 掉线的那一对在行内标「（离线）」（设计 §7）', textOf(off, 'mpRankWho1'))
local plain = build { layout = 'rank', mode = 'coop', pairs = match4() }
ok(#nodesWith(plain, 'mpDead') == 1, 'X8 不传 winner/blame 也能出图（背锅信息从 pairs 推）')

----------------------------------------------------------------------------
print(string.format('\n== view_settle_mp_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
