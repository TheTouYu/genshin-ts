--[[==========================================================================
 .scratch/mp-proto/render/mp_mpplay.lua —— L2 出图场景：多人对局屏「准备闸」v2.0
 ----------------------------------------------------------------------------
 2026-12-10 用户裁决后：准备闸不再用大卡片盖棋盘 —— 只有「已就绪胶囊 + 就绪按钮 +
 一行按角色裁剪的操作说明」，棋盘本身照常渲染在下面（且可直接操作，本图只画静态一帧）。
 SPEC（shot-mpplay.mjs matrix 第一列）：
   gate-host          合作 · 行动手 P1 · 未准备 0/2（底部只写移动/软降/空格直落）
   gate-mirror-ready  合作 · 旋转手 P2 · 已准备 1/2（按钮变「取消准备」，只写 W/G/Z）
   gate-solo          1v1 · P1 · 全操作文案（硬降=空格）
   gate-focus         键盘焦点：只改填充色、不画方框（用户「又是方框，不要再出现了」）
 自检 MP_MPPLAY_AUDIT：S.lint 0 issue / 唯一热区 id=mp.ready / 方形描边 0 / 底部说明非空。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, MP
local nK = 0
local function key(tag) nK = nK + 1 return tag .. nK end

local CASE = {
  ['gate-host'] = {
    mode = 'coop',
    model = { role = 1, solo = false, myNo = 1, myReady = false, readyCount = 0, total = 2, pairIdx = 0 },
    o = {},
  },
  ['gate-mirror-ready'] = {
    mode = 'coop',
    model = { role = 0, solo = false, myNo = 2, myReady = true, readyCount = 1, total = 2, pairIdx = 0 },
    o = {},
  },
  ['gate-solo'] = {
    mode = 'pvp',
    model = { role = 0, solo = true, myNo = 1, myReady = false, readyCount = 0, total = 2, pairIdx = 0 },
    o = {},
  },
  ['gate-focus'] = {
    mode = 'coop',
    model = { role = 1, solo = false, myNo = 1, myReady = false, readyCount = 0, total = 2, pairIdx = 0 },
    o = { focus = 'mp.ready' },
  },
}

local LAST_NODES, LAST_SPEC = nil, nil

local function audit(nodes, cs)
  local issues = MP.lint(nodes, { canvas = { W, H } })
  local hits, hitId, rim, hintText, statusText = 0, nil, 0, nil, nil
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' then hits = hits + 1; hitId = n.hitId end
    if tostring(n.key):find('Rim') then rim = rim + 1 end
    if n.key == 'mpPlayHintT' then hintText = n.text end
    if n.key == 'mpPlayStatusT' then statusText = n.text end
  end
  local bad = {}
  if #issues > 0 then
    bad[#bad + 1] = issues[1].code .. ':' .. tostring(issues[1].key) .. ':' .. tostring(issues[1].msg)
  end
  if hits ~= 1 or hitId ~= 'mp.ready' then bad[#bad + 1] = 'hits=' .. hits .. ' id=' .. tostring(hitId) end
  if rim ~= 0 then bad[#bad + 1] = '方形描边残留 rims=' .. rim end
  if not hintText or hintText == '' then bad[#bad + 1] = '操作说明缺失' end
  local head = string.format('spec=%s n=%d hits=%d rims=%d status=%s hint=%s', SPEC, #nodes,
    hits, rim, tostring(statusText), tostring(hintText))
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
  -- 底部两种盘各铺一行 + 中间几块，让两张盘都像「开局状态、可直接操作」
  for c = 0, 9 do
    rowCells(L.ax0, L.plCols, 19, c, c, SH[names[(c % 7) + 1]].color)
    rowCells(L.bx0, L.aiCols, 19, c, c, CFG.COL_GRAY)
  end
  for c = 2, 8 do rowCells(L.bx0, L.aiCols, 18, c, c, SH[names[(c % 7) + 1]].color) end
  -- 两个活动块（和正式对局一样：块已经在场上、还没落）
  C.piece(L.ax0, L.plCols, L, 16, 4, SH.T.cells, CFG.COL_PURPLE, 'pcA')
  C.piece(L.bx0, L.aiCols, L, 16, 3, SH.S.cells, CFG.COL_GREEN, 'pcB')
  C.topBar(L, { mp = true, clock = '准备中 · 试玩操作' })
end

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_mpplay: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = cs.mode or 'coop', render = RD }
  MP = MPPL.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }

  drawBoards()
  -- v2.1（2026-12-10 移动端文案分叉）：出图矩阵没有 device 通道，按画布宽判 ——
  -- pc-16-9 = 1600×900、mobile-16-9 = 1280×720（见 shot-lib 的 canvas 表）。真机移动端更宽，
  -- 但这里只验「文案选择走的是 mobile 分支」，不验具体像素。
  local device = cs.device or ((W >= 1500) and 'pc' or 'mobile')
  local nodes = MP.gate(cs.model, {
    canvas = { W, H }, device = device,
    focus = cs.o.focus, hover = cs.o.hover, press = cs.o.press,
  })
  LAST_NODES, LAST_SPEC = nodes, SPEC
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
