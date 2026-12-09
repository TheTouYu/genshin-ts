--[[==========================================================================
 .scratch/mp-proto/render/mp_mpplay.lua —— L2 出图场景：多人对局屏「准备闸」
 ----------------------------------------------------------------------------
 SPEC（= shot-mpplay.mjs 的 matrix 第一列）＝ 一帧 model + 一组交互入参：
   gate-unready  未准备（0/2）：旋转手视角，按钮「我准备好了」
   gate-ready    全准备（2/2）：行动手视角，按钮「取消准备」
   gate-focus    一件准备（1/2）：旋转手视角 + 键盘焦点在按钮上（4 条对色描边）

 背景 = **已经渲染出来的两屏棋盘**（COMMON.background + 两块盘 + 堆叠 + 顶部条）——
 准备闸是叠在对局屏上的一层，不是整屏唯一内容；图上要能看出这一点。
 卡本身（几何/文案/三态/热区）**全部来自真模块 view_mpplay**，本场景只决定
 「哪一帧 + 哪个交互态」，不手画任何几何。

 自带描述层自检（MP_MPPLAY_AUDIT）：S.lint 0 issue、热区唯一且 id=mp.ready、
 focus 时恰好 4 条描边——探针把这一行和快照层的描边件数一起打到控制台。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, MP
local nK = 0
local function key(tag) nK = nK + 1 return tag .. nK end

local CASE = {
  ['gate-unready'] = {
    mode = 'coop',
    model = { role = 0, pairTag = 'P12', myReady = false, mateReady = false,
      mateNo = 2, players = 2, mode = 0, pairIdx = 0 },
    o = {},
  },
  ['gate-ready'] = {
    mode = 'coop',
    model = { role = 1, pairTag = 'P34', myReady = true, mateReady = true,
      mateNo = 3, players = 2, mode = 0, pairIdx = 1 },
    o = {},
  },
  ['gate-focus'] = {
    mode = 'coop',
    model = { role = 0, pairTag = 'P12', myReady = false, mateReady = true,
      mateNo = 2, players = 2, mode = 0, pairIdx = 0 },
    o = { focus = 'mp.ready' },
  },
}

local function audit(nodes, cs)
  local issues = MP.lint(nodes, { canvas = { W, H } })
  local hits, rim, hitId = 0, 0, nil
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' then hits = hits + 1; hitId = n.hitId end
    if tostring(n.key):sub(1, 14) == 'mpPlayFocusRim' then rim = rim + 1 end
  end
  local wantRim = (cs.o.focus ~= nil) and 4 or 0
  local bad = {}
  if #issues > 0 then
    bad[#bad + 1] = issues[1].code .. ':' .. tostring(issues[1].key) .. ':' .. tostring(issues[1].msg)
  end
  if hits ~= 1 or hitId ~= 'mp.ready' then
    bad[#bad + 1] = 'hits=' .. hits .. ' id=' .. tostring(hitId)
  end
  if rim ~= wantRim then bad[#bad + 1] = 'rims=' .. rim .. '(期望 ' .. wantRim .. ')' end
  local head = string.format('spec=%s n=%d hits=%d rim=%d focus=%s hover=%s press=%s',
    SPEC, #nodes, hits, rim, tostring(cs.o.focus), tostring(cs.o.hover), tostring(cs.o.press))
  if #bad > 0 then
    print('MP_MPPLAY_ERR :: ' .. head .. ' || ' .. table.concat(bad, ' ; '))
  else
    print('MP_MPPLAY_AUDIT :: ' .. head)
  end
end

-- 「两屏棋盘已经渲染出来」：只画背景/盘/堆叠/顶部条，不画任何闸的结构
local function drawBoards()
  C.background()
  local L = C.layout { playerCols = 10 }
  local PITCH, CELL = C.PITCH, C.CELL
  local SH = CFG.SHAPES
  local names = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, CFG.MODE_THEME['ai-battle'].frame, L)
  local function rowCells(cx, cols, row, from, to, color)
    local bw = cols * PITCH
    for c = from, to do
      C.rect(key('stk'), cx - bw / 2 + (c + 0.5) * PITCH,
        L.topY - (row + 0.5) * PITCH, CELL, CELL, color, nil, 'board')
    end
  end
  for c = 0, 9 do
    rowCells(L.ax0, L.plCols, 19, c, c, SH[names[(c % 7) + 1]].color)
    rowCells(L.bx0, L.aiCols, 19, c, c, CFG.COL_GRAY)
  end
  for c = 2, 8 do rowCells(L.bx0, L.aiCols, 18, c, c, SH[names[(c % 7) + 1]].color) end
  C.piece(L.ax0, L.plCols, L, 16, 4, SH.T.cells, CFG.COL_PURPLE, 'pcA')
  C.piece(L.bx0, L.aiCols, L, 16, 3, SH.S.cells, CFG.COL_GREEN, 'pcB')
  C.topBar(L, { clock = '对局 · 准备中' })
end

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_mpplay: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = cs.mode or 'coop', render = RD }
  MP = MPPL.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }

  drawBoards()
  local nodes = MP.gate(cs.model, {
    canvas = { W, H }, device = 'pc',
    focus = cs.o.focus, hover = cs.o.hover, press = cs.o.press,
  })
  audit(nodes, cs)
  C.push(nodes)
  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_mpplay: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_MPPLAY_ERR :: build 失败 ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
