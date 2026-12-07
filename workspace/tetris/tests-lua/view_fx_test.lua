--[[==========================================================================
 tests-lua/view_fx_test.lua —— 多人对局屏特效（view_fx.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs view_fx
 判据：输出全 PASS、退出码 0。

 这份测试钉住四件事：
   ① 几何与棋盘同源：格心公式逐值等于 view_board（改 pitch 时特效跟着走，不会自己漂）
   ② 红线「不许红」：三个效果产出的任何颜色都不落在红区（用户 2026-12-07 否掉红块/红描边）
   ③ 时序可断言：包络在 0 / 平台 / 收尾三段的取值，以及"到点就消失"
   ④ 节点预算：单次特效节点数 ≤ M.CAP（真机 430 实例上限，见模块头注释）
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local cfg = load('lua/tetris/config.lua')
local layers = load('lua/tetris/view_layers.lua')
local vnode = load('lua/tetris/view_node.lua')
local viewFx = load('lua/tetris/view_fx.lua')
local viewSkill = load('lua/tetris/view_skill.lua')
local audio = load('lua/tetris/audio.lua')

local V = vnode.new { layers = layers }
local FX = viewFx.new { config = cfg, layers = layers }
-- 注入了单一来源的那份（出图场景就是这么建的）
local FXS = viewFx.new { config = cfg, layers = layers, skillColor = viewSkill.COLOR.green }
local FXA = viewFx.new { config = cfg, layers = layers, audio = audio }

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
local function near(a, b, eps)
  return math.abs((a or 0) - (b or 0)) <= (eps or 0.6)
end
local function A(c) return (c or 0) // 16777216 % 256 end
local function chans(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return v // 16777216 % 256, v // 65536 % 256, v // 256 % 256, v % 256
end

-- 12 列玩家盘（4 对）。pitch/cell 这里是**示例值**：几何全部由调用方注入，断言只验证"同源公式"。
-- 出图场景（mp_common）在 1600×900 实测是 PITCH=34 / CELL=31（top/band 也按 viewScale 缩放），
-- 与上一轮 mp_final 的 36/33 差 2px/列 —— 差异已在 docs/shots/t2-mp/README.md 里写清来源。
local BOARD = { cx = 0, cy = 0, cols = 12, rows = 20, pitch = 36, cell = 33 }

----------------------------------------------------------------------------
-- ① 格心几何：与 view_board 同一套公式
----------------------------------------------------------------------------
local x, y = FX.cellCenter(BOARD, 0, 0)
ok(near(x, -198) and near(y, 342), 'G1 cellCenter(col0,row0) = (-198, 342)（12 列 × pitch36 的半宽 216，顶行中心 342）', x .. ',' .. y)
x, y = FX.cellCenter(BOARD, 11, 19)
ok(near(x, 198) and near(y, -342), 'G2 cellCenter(col11,row19) = (198, -342)（右下角对称）', x .. ',' .. y)
ok(FX.boardW(BOARD) == 432 and FX.boardH(BOARD) == 720, 'G3 盘宽 432 / 盘高 720', FX.boardW(BOARD) .. 'x' .. FX.boardH(BOARD))

local xb, yb = FX.cellCenter({ cx = 100, cy = -50, cols = 10, rows = 20, pitch = 30, cell = 28 }, 0, 0)
ok(near(xb, 100 - 150 + 15) and near(yb, -50 + 300 - 15), 'G4 盘心平移/异列数同样成立', xb .. ',' .. yb)

----------------------------------------------------------------------------
-- ② 时间包络（0 / 平台 / 收尾）
----------------------------------------------------------------------------
ok(FX.env(0, 0.28, 0.90, 'clear') == 0, 'T1 包络 t=0 → 0（快起段从 0 开始）')
ok(near(FX.env(0.05, 0.28, 0.90, 'clear'), 0.90, 1e-6), 'T2 包络 t=0.05 落在平台 → 峰值 0.90', FX.env(0.05, 0.28, 0.90, 'clear'))
ok(FX.env(0.28, 0.28, 0.90, 'clear') == 0 and FX.env(0.40, 0.28, 0.90, 'clear') == 0,
  'T3 包络到点/超时 → 0（调用方据此整条不画）')
local a1 = FX.env(0.22, 0.28, 0.90, 'clear')
local a2 = FX.env(0.26, 0.28, 0.90, 'clear')
ok(a1 > a2 and a2 > 0, 'T4 收尾段单调下降（0.22 > 0.26 > 0）', string.format('%.3f > %.3f', a1, a2))
ok(FX.env(0.09, 0.18, 0.82, 'hit') > 0 and FX.env(0.18, 0.18, 0.82, 'hit') == 0, 'T5 hit 包络：中途有值、到点归零')
ok(FX.env(0.001, 0.55, 0.85, 'ring') > FX.env(0.4, 0.55, 0.85, 'ring'), 'T6 ring 包络：越接近结束越淡')

----------------------------------------------------------------------------
-- ③ 消行闪白（fx-clear）
----------------------------------------------------------------------------
local nd = FX.clear { board = BOARD, rows = { 18, 19 }, t = 0.05 }
ok(#nd == 6, 'C1 消 2 行 → 6 个节点（每行：主带 + 上下描金亮边）', #nd)
local band, rimT, rimB
for i = 1, #nd do
  if nd[i].key == 'fxClearBand1' then band = nd[i] end
  if nd[i].key == 'fxClearRimT1' then rimT = nd[i] end
  if nd[i].key == 'fxClearRimB1' then rimB = nd[i] end
end
ok(band and rimT and rimB, 'C2 键名齐（fxClearBand1 / fxClearRimT1 / fxClearRimB1）')
ok(band.size[1] == 438 and band.size[2] == 33, 'C3 主带 = 盘宽+6 × 格高（438×33）', band.size[1] .. 'x' .. band.size[2])
ok(rimT.size[1] == 442 and rimT.size[2] == viewFx.CLEAR_RIM, 'C4 亮边 = 盘宽+10 × 3px（442×3）',
  rimT.size[1] .. 'x' .. rimT.size[2])
ok(near(band.pos[1], 0) and near(band.pos[2], -306), 'C5 第 18 行(0基) 带心 y = -306', band.pos[1] .. ',' .. band.pos[2])
ok(near(rimT.pos[2], band.pos[2] + 17.5) and near(rimB.pos[2], band.pos[2] - 17.5),
  'C6 两条亮边贴住行的上下沿（±(格高/2+1) = ±17.5）', (rimT.pos[2] - band.pos[2]) .. '/' .. (rimB.pos[2] - band.pos[2]))
ok(A(band.color) == 204, 'C7 峰值 alpha = round(0.80×255) = 204（留 20% 块色，读作"被点亮"而不是"空了"）', A(band.color))
local _, br, bg_, bb = chans(band.color)
ok(br == 255 and bg_ == 255 and bb == 255, 'C8 闪白是纯白 (255,255,255)', br .. ',' .. bg_ .. ',' .. bb)
local _, rr, rg, rb = chans(rimT.color)
local _, er2, eg2, eb2 = chans(viewFx and FX.COL_RIM or 0)
ok(rr == er2 and rg == eg2 and rb == eb2 and A(rimT.color) < A(band.color),
  'C9 亮边取 THEME.gold 且比主带淡一点（0.95 档）', string.format('%d,%d,%d a=%d', rr, rg, rb, A(rimT.color)))
ok(#FX.clear { board = BOARD, rows = { 18, 19 }, t = 0.28 } == 0, 'C10 t 到点 → 0 节点')
ok(#FX.clear { board = BOARD, rows = { 2, 3, 4, 5, 6, 7 }, t = 0.05 } == viewFx.CAP.clear,
  'C11 6 行截断到 CAP.clear（12 = 4 行 × 3）', #FX.clear { board = BOARD, rows = { 2, 3, 4, 5, 6, 7 }, t = 0.05 })
ok(#FX.clear { board = BOARD, rows = { 16, 17, 18, 19 }, t = 0.05 } == 12, 'C12 四消 = 12 节点（正好上限）')

----------------------------------------------------------------------------
-- ④ 碰撞闪白（fx-collide）+ 轻抖
----------------------------------------------------------------------------
local hit = FX.collide { board = BOARD, cells = { { 5, 10 }, { 6, 10 } }, t = 0.03 }
ok(#hit == 5, 'H1 2 个接触格 → 5 个节点（每格：格白 + 白环，外加 1 枚冲击星）', #hit)
ok(hit[1].image.s == 'rect' and hit[2].image.s == 'ring' and hit[5].image.s == 'fourstar',
  'H2 格白 rect / 白环 ring / 冲击星 fourstar（都是引擎六类代理图元）')
local midx = (hit[1].pos[1] + hit[3].pos[1]) / 2
local midy = (hit[1].pos[2] + hit[3].pos[2]) / 2
ok(near(hit[5].pos[1], midx) and near(hit[5].pos[2], midy),
  'H2b 冲击星落在接触面中点（两格重心的正中）', hit[5].pos[1] .. ',' .. hit[5].pos[2])
ok(hit[1].size[1] == 37 and hit[1].size[2] == 37, 'H3 格白 = 格+4（37×37，压住 2px 格缝）', hit[1].size[1])
local hx, hy = FX.cellCenter(BOARD, 5, 10)
ok(near(hit[1].pos[1], hx) and near(hit[1].pos[2], hy), 'H4 闪白落在接触格中心（不偏格）', hit[1].pos[1] .. ',' .. hit[1].pos[2])
ok(A(hit[1].color) > 120 and A(hit[1].color) < 210, 'H5 起始 alpha 在 0.5~0.8 档（快起）', A(hit[1].color))
ok(#FX.collide { board = BOARD, cells = { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 5, 1 },
  { 6, 1 }, { 7, 1 }, { 8, 1 }, { 9, 1 }, { 10, 1 } }, t = 0.03 } <= viewFx.CAP.hit,
  'H6 10 格也截断到 ≤ CAP.hit（12）')
-- 传空格的坑（2026-12-07 出图实测）：白闪压在**空格**上 = 白压白，整条看不见。
-- 调用方必须传"接触的方块格"，不能传两块的中间空格。这里把它写成断言：空格底色 = COL_EMPTY。
local _, er, eg, eb = chans(cfg.COL_EMPTY)
ok(er >= 250 and eg >= 250 and eb >= 250 and A(hit[1].color) < 240,
  'H6b 记录在案：空格底色近白（' .. er .. ',' .. eg .. ',' .. eb .. '）⇒ 闪白只能压在方块格上')
-- 抖动：t=0 起振、到点归零、任何时刻幅度不超过衰减上界
local dx, dy = FX.shake { t = 0 }
ok(dx == 0 and near(dy, 2.4, 1e-6), 'H7 抖动 t=0 → (0, amp×0.8=2.4)')
local zx, zy = FX.shake { t = 0.16 }
ok(zx == 0 and zy == 0, 'H8 抖动到点 → (0,0)')
local boundOK = true
for i = 0, 16 do
  local tt = i * 0.01
  local ux, uy = FX.shake { t = tt }
  local cap = viewFx.SHAKE.amp * (1 - tt / viewFx.SHAKE.dur) + 1e-6
  if math.abs(ux) > cap or math.abs(uy) > cap then boundOK = false end
end
ok(boundOK, 'H9 抖动幅度恒 ≤ amp×(1-t/dur)（线性衰减，不会越抖越大）')

----------------------------------------------------------------------------
-- ⑤ 技能释放光环（fx-skill）
----------------------------------------------------------------------------
local au = FX.aura { x = -300, y = 120, R = 120, t = 0 }
ok(#au == 6, 'S1 光环 = 6 个节点（底光 + 主环 + 四片叶）', #au)
ok(au[1].image.s == 'circle' and au[2].image.s == 'ring' and au[3].image.s == 'circle',
  'S2 底光 circle、主环 ring、叶子 circle')
ok(au[1].layer == viewFx.LAYER_GLOW and au[2].layer == viewFx.LAYER,
  'S2b 底光压在格子之下（plate）、主环压在画面上（hud）——压在格子上会把块色洗掉',
  au[1].layer .. '/' .. au[2].layer)
ok(near(au[2].size[1], 2 * 120 * 0.62), 'S3 t=0 主环直径 = 2R×0.62（148.8）', string.format('%.1f', au[2].size[1]))
ok(near(au[3].size[1], 12), 'S3b 叶子直径 = R×0.10（12）', string.format('%.1f', au[3].size[1]))
local au2 = FX.aura { x = -300, y = 120, R = 120, t = 0.275 }
ok(au2[2].size[1] > au[2].size[1], 'S4 主环随时间扩张（不会缩）', string.format('%.1f > %.1f', au2[2].size[1], au[2].size[1]))
local l1x, l1y = au[3].pos[1] - (-300), au[3].pos[2] - 120
local l2x, l2y = au2[3].pos[1] - (-300), au2[3].pos[2] - 120
ok(math.sqrt(l2x * l2x + l2y * l2y) > math.sqrt(l1x * l1x + l1y * l1y), 'S4b 四片叶随光环一起向外推')
ok(A(au2[2].color) < A(au[2].color), 'S5 环边扩张边变淡', A(au2[2].color) .. ' < ' .. A(au[2].color))
local _, ar, ag, ab = chans(au[2].color)
ok(ar == 127 and ag == 207 and ab == 106, 'S6 环色 = 小草神绿 (127,207,106)', string.format('%d,%d,%d', ar, ag, ab))
ok(FX.COL_LEAF == FXS.COL_LEAF, 'S6b 缺省环色 == 注入 view_skill.COLOR.green（单一来源，不是又写死一份）')
local _, ir2, ig2, ib2 = chans(cfg.MODE_THEME.coop.accent)
ok(not (ir2 == 127 and ig2 == 207 and ib2 == 106),
  'S6c 回归守卫：环色 ≠ 双人合作模式色（冰蓝）——2026-12-07 出图实测踩过这个坑')
ok(#FX.aura { t = 0.55 } == 0, 'S7 光环到点 → 0 节点')

----------------------------------------------------------------------------
-- ⑥ 红线：不许红（三个效果全扫一遍）
----------------------------------------------------------------------------
local offenders = 0
local function scan(list)
  for i = 1, #list do
    if FX.isRed(list[i].color) then offenders = offenders + 1 end
  end
end
for _, tt in ipairs({ 0.01, 0.05, 0.12, 0.2, 0.3, 0.45 }) do
  scan(FX.clear { board = BOARD, rows = { 18, 19 }, t = tt })
  scan(FX.collide { board = BOARD, cells = { { 5, 10 }, { 6, 11 } }, t = tt })
  scan(FX.aura { R = 120, t = tt })
end
ok(offenders == 0, 'R1 三个效果在任何时刻都没有红区颜色（用户红线：不用红块/红描边）', offenders)
ok(FX.isRed(0xFFFF4040) == true and FX.isRed(FX.COL_LEAF) == false,
  'R2 红区判据本身有效（对照：红判真、草绿判假）')

----------------------------------------------------------------------------
-- ⑦ 预算与结构（lint）
----------------------------------------------------------------------------
local all = {}
local function push(list) for i = 1, #list do all[#all + 1] = list[i] end end
push(FX.clear { board = BOARD, rows = { 18, 19 }, t = 0.05 })
push(FX.collide { board = BOARD, cells = { { 5, 10 }, { 6, 10 }, { 7, 10 } }, t = 0.03 })
push(FX.aura { R = 120, t = 0.1 })
ok(#all <= viewFx.CAP.clear + viewFx.CAP.hit + viewFx.CAP.aura, 'P1 三效果合计 ≤ 各上限之和', #all)
for i = 1, #all do
  if not all[i].layer then ok(false, 'P2 节点都带 layer 字段', all[i].key) break end
  if i == #all then ok(true, 'P2 节点都带 layer 字段') end
end
local issues = V.lint(all, { minAlpha = 0 })      -- minAlpha=0 ⇒ 关掉 L3（特效本身就是半透明瞬态）
ok(#issues == 0, 'P3 结构 lint 0 issue（名字唯一/尺寸齐/无文字）', #issues > 0 and issues[1].msg or nil)
ok(FX.order() == layers.order('hud'), 'P4 层号取 view_layers.hud（特效压棋盘、让位面板）', FX.order())

----------------------------------------------------------------------------
-- ⑧ 音效契约：只选哪一条，id 只有一个来源（audio.lua）
----------------------------------------------------------------------------
ok(FXA.sfxFor('collide') == audio.SFX.rotate and audio.SFX.rotate == 50883,
  'A1 碰撞音 = audio.SFX.rotate = 50883（交接单里的"落停"，0.151s 轻击）', tostring(FXA.sfxFor('collide')))
ok(FXA.sfxFor('clear', 1) == audio.SFX_CLEAR[1] and FXA.sfxFor('clear', 4) == audio.SFX_CLEAR[4],
  'A2 消行音按行数换档（1 行与 4 行听得出差别）', tostring(FXA.sfxFor('clear', 1)) .. '/' .. tostring(FXA.sfxFor('clear', 4)))
ok(FXA.sfxFor('clear', 9) == audio.SFX_CLEAR[4], 'A3 行数越界夹到最后一档（不返回 nil 导致静音）')
ok(FXA.sfxFor('skill') == audio.SFX.skill.nahida,
  'A4 技能音 = audio.SFX.skill.nahida（40441 法阵）', tostring(FXA.sfxFor('skill')))
ok(FX.sfxFor('collide') == nil,
  'A5 没注入 audio ⇒ 返回 nil（本模块不许自己抄一份数字 id）')

----------------------------------------------------------------------------
print(string.format('\n== view_fx_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
