--[[==========================================================================
 tests-lua/view_mpplay_test.lua —— 多人对局屏「准备闸」纯描述（view_mpplay.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs mpplay
 判据：输出全 PASS、退出码 0（≥ 25 条断言）。

 本卡钉住的判据（对应任务书的六条）：
   ① 模块契约：纯描述（无 require / print / game.*）、return M、层名/词表齐全、
      copy 点路径与 M.TEXT 一一对应（14 条）
   ② 文案：标题/副标题/两种角色行/队友两种状态/待补位/状态行 0-2/按钮两态/提示；
      model.mode==1 且 players<4 时**不画**「人数不足」（大厅屏职责，本屏不越界）
   ③ 几何：卡 760×300×k、三画布×两设备×三种 model 全部卡内不出卡 / 文字不超框 /
      热区唯一且 id 正确 / 热区 ⊇ 按钮且 ≥ 96×56×k / 节点预算 ≤ 60 / 全不透明无红色
   ④ 三态：press>hover>focus 优先级、常态 = UI_COL.btnBg、悬停 Δlum≥8、按下更暗≥12、
      按下下沉 PRESS_DY×k、focus 才画 4 条描边（hover/press 不画）
   ⑤ 回调：5 个光标事件 + 逐事件函数 + 只转交 hitId；不给回调时 cursor 空表
   ⑥ 自检：S.lint 0 issue；种红框/超宽字/出卡/小热区/重叠热区/超预算都能被抓到；
      框架 V.lint(L1–L6) 也 0 issue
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
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
  return nil
end
local function countText(nodes, s)
  local n = 0
  for i = 1, #nodes do if nodes[i].text == s then n = n + 1 end end
  return n
end
local function byPrefix(nodes, pre)
  local out = {}
  for i = 1, #nodes do
    if tostring(nodes[i].key):sub(1, #pre) == pre then out[#out + 1] = nodes[i] end
  end
  return out
end
local function yOf(nodes, key)
  for i = 1, #nodes do
    if nodes[i].key == key then return nodes[i].pos and nodes[i].pos[2] end
  end
end
local function deepCopy(v)
  if type(v) ~= 'table' then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepCopy(x) end
  return o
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
local function hasCode(issues, code)
  for i = 1, #issues do if issues[i].code == code then return true end end
  return false
end
local function hitNodes(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then t[#t + 1] = nodes[i] end end
  return t
end

-- 三种 model：未准备 / 一对一准备 / 全准备（+ 队友号与对色各不同）
local M_ROT = { role = 0, pairTag = 'P12', myReady = false, mateReady = false, mateNo = 2,
  players = 2, mode = 0, pairIdx = 0 }
local M_HALF = { role = 0, pairTag = 'P12', myReady = false, mateReady = true, mateNo = 2,
  players = 2, mode = 0, pairIdx = 0 }
local M_READY = { role = 1, pairTag = 'P34', myReady = true, mateReady = true, mateNo = 3,
  players = 2, mode = 0, pairIdx = 1 }
-- 任务书示例：队友 P7（行动手）· 已准备（对号/队友号由服务端座位表给，本屏只格式化）
local M_MATE7 = { role = 0, pairTag = 'P12', myReady = false, mateReady = true, mateNo = 7,
  players = 2, mode = 0, pairIdx = 0 }
local M_NOMATE = { role = 0, pairIdx = 1, myReady = false, mateReady = false, mateNo = 0,
  players = 2, mode = 0 }

local N_ROT = S.gate(M_ROT, { canvas = { 1600, 900 } })
local N_HALF = S.gate(M_HALF, { canvas = { 1600, 900 } })
local N_READY = S.gate(M_READY, { canvas = { 1600, 900 } })
local N_MATE7 = S.gate(M_MATE7, { canvas = { 1600, 900 } })
local N_NOMATE = S.gate(M_NOMATE, { canvas = { 1600, 900 } })
local N_FOCUS = S.gate(M_ROT, { canvas = { 1600, 900 }, focus = MP.HIT.READY })
local N_HOVER = S.gate(M_ROT, { canvas = { 1600, 900 }, hover = MP.HIT.READY })
local N_PRESS = S.gate(M_ROT, { canvas = { 1600, 900 }, press = MP.HIT.READY })

local CANVAS = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }
local MODELS = {
  { 'rot', M_ROT }, { 'half', M_HALF }, { 'ready', M_READY },
  { 'mate7', M_MATE7 }, { 'nomate', M_NOMATE },
}
local roleSet = {}
for _, v in pairs(MP.ROLE) do roleSet[v] = true end

----------------------------------------------------------------------------
-- ① 模块契约（纯描述 / 层名 / 词表 / 文案点路径）
----------------------------------------------------------------------------
local function sec1()
  ok(type(MP.VERSION) == 'string' and #MP.VERSION > 0, '①-1 M.VERSION 非空')
  ok(MP.CARD.W == 760 and MP.CARD.H == 300 and MP.CARD.BASE_W == 1280
    and MP.CARD.BASE_H == 720, '①-2 M.CARD = 760×300 设计单位 / 1280×720 基准')
  ok(MP.HIT.READY == 'mp.ready' and MP.HIT.MIN_W == 96 and MP.HIT.MIN_H == 56,
    '①-3 M.HIT：hitId 词表 + 命中区下限 96×56（config.NUM.UI_KIT 口径）')
  local layerOK = true
  for _, name in pairs(MP.LAYER) do if not LAY.L[name] then layerOK = false end end
  ok(layerOK, '①-4 M.LAYER 四个层名都在 view_layers.L（层序单源）')

  local src = assert(io.open(ROOT .. '/lua/tetris/view_mpplay.lua', 'r')):read('a')
  ok(src:find('return%s+M%s*$') ~= nil, '①-5 模块以 return M 结尾（assemble.mjs A2 判据）')
  ok(src:find('require%s*%(') == nil, '①-6 模块里没有 require(（纯描述、不依赖 tetris 模块）')
  ok(src:find('[^%w_]print%s*%(') == nil, '①-7 模块里没有 print(（不往日志写东西）')
  ok(src:find('game%.[A-Za-z_]') == nil, '①-8 模块里没有 game.* 调用（只碰描述层）')

  local keys = MP.leaves(MP.COPY_KEY)
  local texts = MP.leaves(MP.TEXT)
  local nk, nt, missing = 0, 0, {}
  for _, path in pairs(keys) do
    nk = nk + 1
    if type(texts[path]) ~= 'string' then missing[#missing + 1] = path end
  end
  for _ in pairs(texts) do nt = nt + 1 end
  ok(nk == 18 and nt == 18, '①-9 M.COPY_KEY 18 条点路径（v1.2 含 solo 4 键），M.TEXT 也 18 条（一一对应）',
    nk .. '/' .. nt)
  ok(#missing == 0, '①-10 COPY_KEY 每条路径在 M.TEXT 里有缺省（契约不漂）',
    table.concat(missing, ','))
  ok(S.copy(MP.COPY_KEY.title) == '准备开始' and S.copy(MP.COPY_KEY.hint) == '点按钮或按回车'
    and S.copy('mp.play.doesNotExist') == nil,
    '①-11 S.copy：注入 config.COPY 后取到同一文案；未知路径返回 nil（不编造）')
  -- v1.2：config.COPY.mp.play 是唯一文案源 ⇒ 18 条键必须全部在 config 里（缺一条就回落模块缺省，
  -- 那等于"改文案要改两处"，正是本项目反复踩的坑）
  local cfgMiss = {}
  for _, path in pairs(keys) do
    if type(MP.resolve(CFG.COPY, path)) ~= 'string' then cfgMiss[#cfgMiss + 1] = path end
  end
  ok(#cfgMiss == 0, '①-12 v1.2：config.COPY.mp.play 覆盖全部 18 条文案键（单一来源）',
    table.concat(cfgMiss, ','))
end

----------------------------------------------------------------------------
-- ② 文案（标题/角色行/队友行/状态行/按钮/提示；越界内容不画）
----------------------------------------------------------------------------
local function sec2()
  ok(textOf(N_ROT, 'mpPlayTitleT') == '准备开始', '②-1 标题「准备开始」',
    textOf(N_ROT, 'mpPlayTitleT'))
  ok(textOf(N_ROT, 'mpPlaySubT') == '两屏已就绪 · 全员准备好后正式开始', '②-2 副标题逐字一致',
    textOf(N_ROT, 'mpPlaySubT'))
  ok(textOf(N_ROT, 'mpPlayRoleT') == '你是 旋转手 P12 · W 旋转 / G 暂存 / Z 技能',
    '②-3 旋转手角色行（第一人称 + 键位）', textOf(N_ROT, 'mpPlayRoleT'))
  ok(textOf(N_READY, 'mpPlayRoleT') == '你是 行动手 P34 · ←→ 移动 / ↓ 软降 / X 直落',
    '②-4 行动手角色行（同一模板的另一分支）', textOf(N_READY, 'mpPlayRoleT'))
  ok(textOf(N_MATE7, 'mpPlayMateT') == '队友 P7（行动手）· 已准备',
    '②-5 队友行（已准备；mateNo 来自服务端座位表）', textOf(N_MATE7, 'mpPlayMateT'))
  ok(textOf(N_ROT, 'mpPlayMateT') == '队友 P2（行动手）· 未准备',
    '②-6 队友行（未准备）', textOf(N_ROT, 'mpPlayMateT'))
  ok(textOf(N_NOMATE, 'mpPlayMateT') == '队友 待补位 · 未准备',
    '②-7 队友没补位（mateNo=0）⇒ 待补位，不编 P0', textOf(N_NOMATE, 'mpPlayMateT'))
  ok(textOf(N_ROT, 'mpPlayStatusT') == '已准备 0/2 人'
    and textOf(N_HALF, 'mpPlayStatusT') == '已准备 1/2 人'
    and textOf(N_READY, 'mpPlayStatusT') == '已准备 2/2 人',
    '②-8 状态行按 myReady+mateReady 计数（0/1/2 三态）',
    tostring(textOf(N_ROT, 'mpPlayStatusT')) .. '/' .. tostring(textOf(N_HALF, 'mpPlayStatusT')))
  ok(textOf(N_ROT, 'mpPlayBtnT') == '我准备好了' and textOf(N_READY, 'mpPlayBtnT') == '取消准备',
    '②-9 主按钮 myReady 两态文案（未备/已备）',
    tostring(textOf(N_ROT, 'mpPlayBtnT')) .. '/' .. tostring(textOf(N_READY, 'mpPlayBtnT')))
  ok(textOf(N_ROT, 'mpPlayHintT') == '点按钮或按回车', '②-10 底部提示逐字一致',
    textOf(N_ROT, 'mpPlayHintT'))
  -- 越界内容：人数不足提示是大厅屏职责，本屏不画（任务书明确「这里不画」）
  local mPvpShort = { role = 0, pairTag = 'P12', myReady = false, mateReady = false,
    mateNo = 2, players = 2, mode = 1, pairIdx = 0 }
  local nShort = S.gate(mPvpShort, { canvas = { 1600, 900 } })
  ok(countText(nShort, '人数不足') == 0 and #nShort == #N_ROT,
    '②-11 mode=1 且 players<4 不追加「人数不足」（大厅屏职责，节点数不变）',
    countText(nShort, '人数不足') .. '/' .. #nShort)
  -- 缺字段安全缺省：空 model 也能出完整一屏（不崩、不编数据）
  local nEmpty = S.gate({}, { canvas = { 1600, 900 } })
  ok(#nEmpty == #N_ROT and textOf(nEmpty, 'mpPlayRoleT') == '你是 旋转手 P12 · W 旋转 / G 暂存 / Z 技能'
    and textOf(nEmpty, 'mpPlayMateT') == '队友 待补位 · 未准备',
    '②-12 空 model：role/pairTag/mateNo 全部安全缺省（P12 / 待补位），不崩',
    tostring(textOf(nEmpty, 'mpPlayRoleT')))
  -- pairIdx 缺省推 pairTag：pairIdx=2 ⇒ P56
  local nPair2 = S.gate({ role = 0, pairIdx = 2 }, { canvas = { 1600, 900 } })
  ok(textOf(nPair2, 'mpPlayRoleT') == '你是 旋转手 P56 · W 旋转 / G 暂存 / Z 技能',
    '②-13 pairTag 缺省按 pairIdx 反推（2 ⇒ P56）', textOf(nPair2, 'mpPlayRoleT'))

  -- 文案注入优先：deepCopy(config) 里补 mp.play 段 → 重建实例 → 输出逐字跟着变
  -- （config.COPY 目前没有 mp.play 段，这是本卡写域外；L0 用注入证明「改文案不用改模块」）
  local cfg2 = deepCopy(CFG)
  cfg2.COPY = cfg2.COPY or {}
  cfg2.COPY.mp = cfg2.COPY.mp or {}
  cfg2.COPY.mp.play = {
    title = '标题|cfg', subtitle = '副标|cfg',
    roleRot = '旋转手 %s|cfg', roleAct = '行动手 %s|cfg',
    roleNameRot = '旋|cfg', roleNameAct = '行|cfg',
    mateFmt = '队友 %d %s %s', mateEmpty = '待补 %s',
    yes = 'YES|cfg', no = 'NO|cfg', statusFmt = '已备 %d/%d|cfg',
    btnReady = '备|cfg', btnCancel = '撤|cfg', hint = '提示|cfg',
  }
  local S2 = MP.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
  local n2 = S2.gate(M_ROT, { canvas = { 1600, 900 } })
  ok(textOf(n2, 'mpPlayTitleT') == '标题|cfg' and textOf(n2, 'mpPlaySubT') == '副标|cfg'
    and textOf(n2, 'mpPlayRoleT') == '旋转手 P12|cfg'
    and textOf(n2, 'mpPlayMateT') == '队友 2 行|cfg NO|cfg'
    and textOf(n2, 'mpPlayStatusT') == '已备 0/2|cfg'
    and textOf(n2, 'mpPlayBtnT') == '备|cfg' and textOf(n2, 'mpPlayHintT') == '提示|cfg',
    '②-14 copy 注入优先：deepCopy(config) 补 mp.play 段 ⇒ 七处文案逐字跟着变',
    tostring(textOf(n2, 'mpPlayTitleT')) .. '/' .. tostring(textOf(n2, 'mpPlayMateT')))
  -- 局部注入：只给一条，其余回落 M.TEXT（迁移期分批补文案不会整屏空白）
  local SP = MP.new { config = CFG, layers = LAY, copy = { mp = { play = { title = 'X' } } } }
  local nSP = SP.gate(M_ROT, { canvas = { 1600, 900 } })
  ok(textOf(nSP, 'mpPlayTitleT') == 'X' and textOf(nSP, 'mpPlayHintT') == '点按钮或按回车',
    '②-15 局部 copy 注入：给了用给的、没给回落 M.TEXT 缺省',
    tostring(textOf(nSP, 'mpPlayTitleT')) .. '/' .. tostring(textOf(nSP, 'mpPlayHintT')))
end

----------------------------------------------------------------------------
-- ③ 几何：卡尺寸 / 卡内不出卡 / 文字不超框 / 热区
----------------------------------------------------------------------------
local function sec3()
  local card1600 = V.get(N_ROT, 'mpPlayCardB')
  local card1280 = V.get(S.gate(M_ROT, { canvas = { 1280, 720 } }), 'mpPlayCardB')
  local card2100 = V.get(S.gate(M_ROT, { canvas = { 2100, 900 } }), 'mpPlayCardB')
  ok(card1600 and near(card1600.size[2], 375, 0.6)
    and card1280 and near(card1280.size[2], 300, 0.6)
    and card2100 and near(card2100.size[2], 375, 0.6),
    '③-1 卡高 = 300 设计单位 × k（1600×900⇒375 / 1280×720⇒300 / 2100×900⇒375）',
    tostring(card1600 and card1600.size[2]) .. '/' .. tostring(card1280 and card1280.size[2]))

  -- 全矩阵：卡内不出卡 + 文字不超框/够高 + 颜色不透明
  local outBad, wideBad, tallBad, alphaBad = 0, 0, 0, 0
  local outKey, wideKey = nil, nil
  for _, pair in ipairs(MODELS) do
    for _, cv in ipairs(CANVAS) do
      for _, dev in ipairs({ 'pc', 'mobile' }) do
        local nodes = S.gate(pair[2], { canvas = cv, device = dev })
        local k = math.min(cv[1] / 1280, cv[2] / 720)
        if k < 1 then k = 1 elseif k > 2 then k = 2 end
        local cx0, cy0, cx1, cy1 = -380 * k, -150 * k, 380 * k, 150 * k
        for i = 1, #nodes do
          local n = nodes[i]
          if not n.container then
            local x0, y0, x1, y1 = V.rect(n)
            if x0 < cx0 - 0.5 or x1 > cx1 + 0.5 or y0 < cy0 - 0.5 or y1 > cy1 + 0.5 then
              outBad = outBad + 1
              if outKey == nil then outKey = pair[1] .. ' ' .. tostring(n.key) end
            end
          end
          if n.text and n.text ~= '' then
            local needH, best = V.textNeed(n.text, n.font or 16, n.size and n.size[1] or 0)
            if best > (n.size[1] or 0) + 0.01 then
              wideBad = wideBad + 1
              if wideKey == nil then wideKey = pair[1] .. ' ' .. tostring(n.key) end
            end
            if (n.size[2] or 0) + 0.01 < needH then tallBad = tallBad + 1 end
          end
          if n.color ~= nil and (V.unpack(n.color)) ~= 255 then alphaBad = alphaBad + 1 end
        end
      end
    end
  end
  ok(outBad == 0, '③-2 三画布×两设备×五 model：非容器节点全部落在 760×300×k 卡内',
    outBad .. ' ' .. tostring(outKey))
  ok(wideBad == 0, '③-3 全部单行文字不超框宽（按字号估算，不会被裁字）',
    wideBad .. ' ' .. tostring(wideKey))
  ok(tallBad == 0, '③-4 全部文字框高 ≥ 1.45×字号+4（引擎判据，不足整条不画）', tallBad)
  ok(alphaBad == 0, '③-5 全部图形色 alpha=255（不透明预混，真机 A 通道不可靠）', alphaBad)

  -- 热区：唯一 + id 正确 + 层 touch + 覆盖按钮 + ≥ 96×56×k
  local hits = hitNodes(N_ROT)
  ok(#hits == 1 and hits[1].hitId == MP.HIT.READY and hits[1].layer == MP.LAYER.hit,
    '③-6 只有一个热区、hitId=mp.ready、层=touch',
    #hits .. '/' .. tostring(hits[1] and hits[1].hitId))
  local bx0, by0, bx1, by1 = unionRect(byPrefix(N_ROT, 'mpPlayBtn'))
  local hx0, hy0, hx1, hy1 = V.rect(hits[1])
  ok(hx0 <= bx0 + 0.51 and hx1 >= bx1 - 0.51 and hy0 <= by0 + 0.51 and hy1 >= by1 - 0.51,
    '③-7 热区矩形 ⊇ 按钮可视件（看得见就点得到）',
    string.format('hit %.0f,%.0f~%.0f,%.0f btn %.0f,%.0f~%.0f,%.0f',
      hx0, hy0, hx1, hy1, bx0, by0, bx1, by1))
  local k125 = 1.25
  ok(hits[1].size[1] + 0.01 >= MP.HIT.MIN_W * k125
    and hits[1].size[2] + 0.01 >= MP.HIT.MIN_H * k125,
    '③-8 热区 ≥ 96×56 设计单位 × k（1600×900 ⇒ 120×70）',
    string.format('%.1fx%.1f', hits[1].size[1], hits[1].size[2]))
  ok(hx0 >= -380 * k125 and hx1 <= 380 * k125 and hy0 >= -150 * k125 and hy1 <= 150 * k125,
    '③-9 热区也在卡内（不越出卡面）')
  ok(#N_FOCUS == 31 and #N_ROT == 27 and #N_HALF == 28 and #N_READY == 28,
    '③-10 节点预算：未准备 27 / 一件准备 28 / 全准备 28 / focus 31，全部 ≤ 60',
    #N_ROT .. '/' .. #N_HALF .. '/' .. #N_READY .. '/' .. #N_FOCUS)
end

----------------------------------------------------------------------------
-- ④ 三态（press>hover>focus）：颜色两两不同 + 亮度门槛 + 下沉 + 描边
----------------------------------------------------------------------------
local function sec4()
  local function btnColor(nodes)
    local n = V.get(nodes, 'mpPlayBtnB')
    return n and n.color
  end
  local cN, cH, cF, cP = btnColor(N_ROT), btnColor(N_HOVER), btnColor(N_FOCUS), btnColor(N_PRESS)
  ok(cN == CFG.NUM.UI_COL.btnBg, '④-1 按钮常态 = config.NUM.UI_COL.btnBg（单一来源）')
  ok(cN ~= cH and cN ~= cF and cN ~= cP and cH ~= cF and cH ~= cP and cF ~= cP,
    '④-2 三态 + 常态四种颜色两两不同')
  local ln, lh, lf, lp = MP.lum(cN), MP.lum(cH), MP.lum(cF), MP.lum(cP)
  ok(math.abs(lh - ln) >= 8, '④-3 悬停亮度差 ≥ 8（浅底上「看不出来」是本项目踩过的坑）',
    string.format('%.1f -> %.1f', ln, lh))
  ok(ln - lp >= 12, '④-4 按下比常态暗 ≥ 12', string.format('%.1f -> %.1f', ln, lp))
  ok(math.abs(lh - lf) >= 3 and math.abs(lh - lp) >= 3 and math.abs(lf - lp) >= 3,
    '④-5 悬停/选中/按下三者亮度也两两可辨',
    string.format('h=%.1f f=%.1f p=%.1f', lh, lf, lp))
  local yN = yOf(N_ROT, 'mpPlayBtnB')
  local yP = yOf(N_PRESS, 'mpPlayBtnB')
  local yH = yOf(N_HOVER, 'mpPlayBtnB')
  local yF = yOf(N_FOCUS, 'mpPlayBtnB')
  ok(near((yN or 0) - (yP or 0), 4 * 1.25, 0.01),
    '④-6 按下态下沉 = NUM.UI_KIT.PRESS_DY × k（4×1.25=5）', (yN or 0) - (yP or 0))
  ok(near(yH, yN) and near(yF, yN), '④-7 悬停与选中不下沉（下沉只属于按下）')
  ok(#byPrefix(N_FOCUS, 'mpPlayFocusRim') == 4
    and #byPrefix(N_HOVER, 'mpPlayFocusRim') == 0
    and #byPrefix(N_PRESS, 'mpPlayFocusRim') == 0,
    '④-8 只有 focus 画 4 条选中描边，hover/press 不画',
    #byPrefix(N_FOCUS, 'mpPlayFocusRim'))
  ok(#N_HOVER == #N_ROT and #N_PRESS == #N_ROT and #N_FOCUS == #N_ROT + 4,
    '④-9 三态重放不改节点数（focus 只多 4 条描边）',
    #N_ROT .. '/' .. #N_HOVER .. '/' .. #N_PRESS .. '/' .. #N_FOCUS)
  -- 优先级：press 同时给了 hover/focus ⇒ 按按下态算（下沉 + 按下色）
  local nPrio = S.gate(M_ROT, { canvas = { 1600, 900 }, press = MP.HIT.READY,
    hover = MP.HIT.READY, focus = MP.HIT.READY })
  ok(btnColor(nPrio) == cP and near(yOf(nPrio, 'mpPlayBtnB'), yP)
    and #byPrefix(nPrio, 'mpPlayFocusRim') == 0,
    '④-10 press>hover>focus 优先级：三者同时给时按按下态（无描边）')
end

----------------------------------------------------------------------------
-- ⑤ 回调：5 个光标事件 + 只转交 hitId
----------------------------------------------------------------------------
local function sec5()
  local got = {}
  local nCb = S.gate(M_ROT, { canvas = { 1600, 900 },
    onActivate = function(id) got[#got + 1] = id end,
    onHover = function(id, on) got[#got + 1] = 'hover:' .. tostring(id) .. ':' .. tostring(on) end,
    onPress = function(id, on) got[#got + 1] = 'press:' .. tostring(id) .. ':' .. tostring(on) end })
  local hit = hitNodes(nCb)[1]
  local allFn = hit and type(hit.on.CursorClick) == 'function'
    and type(hit.on.CursorEnter) == 'function' and type(hit.on.CursorExit) == 'function'
    and type(hit.on.CursorDown) == 'function' and type(hit.on.CursorUp) == 'function'
  ok(hit ~= nil and #hit.cursor == 5 and allFn,
    '⑤-1 给回调时 hit 带 5 个光标事件 + 逐事件函数（render 建控件时按 cursor 表绑定）',
    hit and #hit.cursor)
  hit.on.CursorClick()
  hit.on.CursorEnter()
  hit.on.CursorDown()
  hit.on.CursorUp()
  hit.on.CursorExit()
  ok(got[1] == 'mp.ready' and got[2] == 'hover:mp.ready:true'
    and got[3] == 'press:mp.ready:true' and got[4] == 'press:mp.ready:false'
    and got[5] == 'hover:mp.ready:false',
    '⑤-2 回调只转交 hitId（闭包只捕获字符串，不带版本/下标歧义）', table.concat(got, ','))
  local hit0 = hitNodes(S.gate(M_ROT, { canvas = { 1600, 900 } }))[1]
  ok(hit0 ~= nil and #hit0.cursor == 0,
    '⑤-3 不给回调 ⇒ cursor 空表（headless 出图不受影响，控件仍然出）')
end

----------------------------------------------------------------------------
-- ⑥ 自检 S.lint + 框架 V.lint（判定本身也要有测试：种违规必须被抓）
----------------------------------------------------------------------------
local function sec6()
  local bad, vBad, detail, vDetail = 0, 0, nil, nil
  for _, pair in ipairs(MODELS) do
    for _, cv in ipairs(CANVAS) do
      for _, dev in ipairs({ 'pc', 'mobile' }) do
        local nodes = S.gate(pair[2], { canvas = cv, device = dev })
        local issues = S.lint(nodes, { canvas = cv })
        if #issues > 0 then
          bad = bad + 1
          if detail == nil then
            detail = pair[1] .. '/' .. cv[1] .. ' ' .. issues[1].code .. ' ' .. tostring(issues[1].key)
          end
        end
        local vIssues = V.lint(nodes)
        if #vIssues > 0 then
          vBad = vBad + 1
          if vDetail == nil then
            vDetail = pair[1] .. '/' .. cv[1] .. ' ' .. vIssues[1].code .. ' ' .. tostring(vIssues[1].key)
          end
        end
      end
    end
  end
  ok(bad == 0, '⑥-1 三画布×两设备×五 model：S.lint 全部 0 issue', tostring(detail))
  ok(vBad == 0, '⑥-2 同一矩阵：框架 V.lint（L1–L6）也全部 0 issue', tostring(vDetail))

  local cardK1 = { x = 0, y = 0, w = 760, h = 300 }
  ok(hasCode(S.lint({ { key = 'badRed', tpl = 'cell', pos = { 0, 0 }, size = { 10, 10 },
    color = CFG.COL_RED } }), 'N_RED'),
    '⑥-3 种一个红框 ⇒ N_RED 抓到（红色红线判据自检）')
  ok(hasCode(MP.lint({ { key = 'badOut', tpl = 'cell', pos = { 400, 0 }, size = { 10, 10 },
    color = CFG.THEME.card } }, { card = cardK1 }), 'N_CARD_OUT'),
    '⑥-4 种一个出卡节点 ⇒ N_CARD_OUT 抓到')
  ok(hasCode(S.lint({ { key = 'badWide', tpl = 'stext', pos = { 0, 0 }, size = { 10, 30 },
    text = '这是一段特别特别长的文字', font = 16, fcolor = CFG.THEME.textMain } }), 'N_TEXT_W'),
    '⑥-5 种一条超宽字 ⇒ N_TEXT_W 抓到')
  ok(hasCode(S.lint({ { key = 'badHit', tpl = 'hit', pos = { 0, 0 }, size = { 20, 20 },
    hitId = 'x', layout = 'hit.x' } }), 'N_HIT_SIZE'),
    '⑥-6 种一个 20×20 小热区 ⇒ N_HIT_SIZE 抓到（低于 96×56）')
  ok(hasCode(S.lint({
    { key = 'h1', tpl = 'hit', pos = { 0, 0 }, size = { 100, 60 }, hitId = 'a', layout = 'hit.a' },
    { key = 'h2', tpl = 'hit', pos = { 10, 0 }, size = { 100, 60 }, hitId = 'b', layout = 'hit.b' },
  }), 'N_HIT_OVERLAP'),
    '⑥-7 种两个重叠热区 ⇒ N_HIT_OVERLAP 抓到（同一像素两个动作）')
  local many = {}
  for i = 1, 61 do
    many[i] = { key = 'n' .. i, tpl = 'cell', pos = { 0, 0 }, size = { 1, 1 }, color = CFG.THEME.card }
  end
  ok(hasCode(S.lint(many), 'N_BUDGET'), '⑥-8 种 61 个节点 ⇒ N_BUDGET 抓到（预算 ≤ 60）')
end

----------------------------------------------------------------------------
-- ⑦ 结构契约：层/role/layout / kit 同形 / 不同 layout 零重叠
----------------------------------------------------------------------------
local function sec7()
  local layerOK, roleOK, layoutOK = true, true, true
  for _, list in ipairs({ N_ROT, N_HALF, N_READY, N_FOCUS, N_HOVER, N_PRESS }) do
    for i = 1, #list do
      local n = list[i]
      if not LAY.L[n.layer] then layerOK = false end
      if not n.role or not roleSet[n.role] then roleOK = false end
      if type(n.layout) ~= 'string' or n.layout == '' then layoutOK = false end
    end
  end
  ok(layerOK, '⑦-1 每个节点的 layer 都取自 view_layers.L')
  ok(roleOK, '⑦-2 每个节点都带合法 role（接线按 role 找节点，不靠 key 命名）')
  ok(layoutOK, '⑦-3 每个节点都带 layout（版面单元判据的数据基础）')
  ok(#SN.gate(M_ROT, { canvas = { 1600, 900 } }) == #N_ROT
    and textOf(SN.gate(M_ROT, { canvas = { 1600, 900 } }), 'mpPlayTitleT') == '准备开始',
    '⑦-4 注入 kit 与自建文字节点同形（同一份 node 契约）')
  local ovBad, ovKey = 0, nil
  for i = 1, #N_READY do
    local a = N_READY[i]
    for j = i + 1, #N_READY do
      local b = N_READY[j]
      if not a.container and not b.container and a.layout ~= b.layout and V.overlap(a, b) > 0 then
        ovBad = ovBad + 1
        if ovKey == nil then ovKey = tostring(a.key) .. ' x ' .. tostring(b.key) end
      end
    end
  end
  ok(ovBad == 0, '⑦-5 不同 layout 的非容器节点零重叠（同 layout 的胶囊+字允许叠）', tostring(ovKey))
  -- 角色行/队友行/状态行/按钮 的 role 齐全（接线与测试都靠它找件）
  local needRoles = { 'title', 'subtitle', 'roleText', 'mate', 'status', 'button', 'buttonText',
    'hint', 'hit', 'card' }
  local seenRole = {}
  for i = 1, #N_ROT do seenRole[N_ROT[i].role] = true end
  local roleMiss = {}
  for _, r in ipairs(needRoles) do
    if not seenRole[MP.ROLE[r]] then roleMiss[#roleMiss + 1] = r end
  end
  ok(#roleMiss == 0, '⑦-6 关键 role 全部出现在屏上（title/subtitle/roleText/mate/status/button/hint/hit）',
    table.concat(roleMiss, ','))
end

----------------------------------------------------------------------------
-- ⑧ v1.2 1v1 SOLO：同一张卡换成「你 / 对手」两行（不再画旋转手/行动手分工）
----------------------------------------------------------------------------
local function sec8()
  local M_SOLO = { solo = true, myNo = 5, oppNo = 6, myReady = false, mateReady = false,
    pairIdx = 0, pairTag = 'P5', mode = 1, players = 2 }
  local N_SOLO = S.gate(M_SOLO, { canvas = { 1600, 900 } })
  local roleText = textOf(N_SOLO, 'mpPlayRoleT') or ''
  local mateText = textOf(N_SOLO, 'mpPlayMateT') or ''
  ok(roleText:find('P5', 1, true) ~= nil and roleText:find('全操作', 1, true) ~= nil,
    '⑧-1 SOLO 角色行 = 「你是 P5 · 全操作…」', roleText)
  ok(roleText:find('旋转手', 1, true) == nil and roleText:find('行动手', 1, true) == nil,
    '⑧-2 SOLO 不出现旋转手/行动手分工（1v1 每名玩家全操作自己的盘）')
  ok(mateText:find('对手 P6', 1, true) ~= nil and mateText:find('未准备', 1, true) ~= nil,
    '⑧-3 SOLO 第二行 = 「对手 P6 · 未准备」', mateText)
  ok((textOf(N_SOLO, 'mpPlayStatusT') or ''):find('0/2', 1, true) ~= nil,
    '⑧-4 SOLO 准备进度 = 0/2 人', textOf(N_SOLO, 'mpPlayStatusT'))
  local issues = S.lint(N_SOLO, { canvas = { 1600, 900 } })
  ok(#issues == 0, '⑧-5 SOLO 卡 lint 0 issue（文案不出框/不出卡/无红色）',
    issues[1] and (issues[1].code .. ' ' .. tostring(issues[1].key)))
  local RK = S.gate { solo = true, myNo = 5, oppNo = 6, myReady = true, mateReady = true,
    pairIdx = 0, mode = 1, players = 2 }, { canvas = { 1600, 900 } }
  ok((textOf(RK, 'mpPlayBtnT') or '') == (CFG.COPY.mp.play.btnCancel or '取消准备'),
    '⑧-6 SOLO 自己已准备 ⇒ 按钮 = 取消准备', textOf(RK, 'mpPlayBtnT'))
  ok((textOf(RK, 'mpPlayMateT') or ''):find('已准备', 1, true) ~= nil,
    '⑧-7 SOLO 对手已准备 ⇒ 第二行写「已准备」', textOf(RK, 'mpPlayMateT'))
  local NE = S.gate { solo = true, myNo = 5, oppNo = 0, myReady = false, mateReady = false,
    pairIdx = 0, mode = 1, players = 2 }, { canvas = { 1600, 900 } }
  ok((textOf(NE, 'mpPlayMateT') or ''):find('待接入', 1, true) ~= nil,
    '⑧-8 SOLO 对手还没补位 ⇒ 「对手 待接入」（不编玩家号）', textOf(NE, 'mpPlayMateT'))
  -- 合作/旧形态不受影响：非 solo 模型仍画旋转手/队友
  local NC = S.gate(M_ROT, { canvas = { 1600, 900 } })
  ok((textOf(NC, 'mpPlayRoleT') or ''):find('旋转手', 1, true) ~= nil
    and (textOf(NC, 'mpPlayMateT') or ''):find('队友', 1, true) ~= nil,
    '⑧-9 非 solo 模型仍是旋转手/队友两行（旧形态不被误伤）')
end

sec1()
sec2()
sec3()
sec4()
sec5()
sec6()
sec7()
sec8()

print(string.format('\n== view_mpplay_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
