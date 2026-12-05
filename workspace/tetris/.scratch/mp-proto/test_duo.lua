--[[ .scratch/mp-proto/test_duo.lua —— v2 同盘多块规则场景测试（活动块空中互撞）
  运行：cd workspace/tetris && E:/tools/lua53/lua53.exe .scratch/mp-proto/test_duo.lua ]]

package.path = './.scratch/mp-proto/?.lua;' .. package.path
local M = require('duo')

local pass, fail = 0, 0
local function ok(cond, msg)
  if cond then pass = pass + 1; print('PASS  ' .. msg)
  else fail = fail + 1; print('FAIL  ' .. msg) end
end
local function fillRow(st, r, c1, c2, v)
  for c = c1, c2 do st.stack[r][c] = v or 1 end
end

-- T1 两块独立下落，互不干扰
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  M.setPiece(st, 1, 'O', 1, 19, 0)
  M.setPiece(st, 2, 'O', 7, 15, 0)
  M.lock(st, 1)
  ok(M.filled(st, 19, 1) ~= 0, 'T1 pair1 的块并入堆叠')
  ok(st.pairs[2].name == 'O' and st.pairs[2].y == 15, 'T1 pair2 不受影响')
end

-- T2 活动块空中互撞：横向不能穿过
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  M.setPiece(st, 1, 'O', 5, 12, 0)   -- cols 5-6
  M.setPiece(st, 2, 'O', 7, 12, 0)   -- cols 7-8
  ok(not M.move(st, 2, -1), 'T2 左边被 pair1 挡住，不能移过去')
  ok(M.move(st, 2, 1), 'T2 右边空着，可以移')
  ok(st.pairs[2].x == 8, 'T2 右移生效')
end

-- T3 停在队友块上：不能下移、不能锁定，队友移开后才落
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  M.setPiece(st, 1, 'O', 5, 10, 0)   -- rows 10-11, cols 5-6
  M.setPiece(st, 2, 'O', 5, 8, 0)    -- rows 8-9，正踩在 pair1 上
  ok(not M.canMove(st, 2, 0, 1), 'T3 被队友托住，不能下移')
  ok(not M.canLock(st, 2), 'T3 被队友托住时不能锁定')
  M.stepDown(st, 2)
  ok(st.pairs[2].name == 'O' and st.pairs[2].y == 8, 'T3 stepDown 不会偷偷锁定')
  M.move(st, 1, -1); M.move(st, 1, -1)   -- 队友移到 x=3
  ok(M.canMove(st, 2, 0, 1), 'T3 队友移开后可以下落')
  M.stepDown(st, 2)
  ok(st.pairs[2].y == 9, 'T3 下落到 y=9')
end

-- T4 队友锁定后，踩在上面的块可以正常锁定
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  M.setPiece(st, 1, 'O', 5, 19, 0)   -- rows 19-20
  M.setPiece(st, 2, 'O', 5, 17, 0)   -- rows 17-18，踩在 pair1 上
  ok(not M.canLock(st, 2), 'T4 队友还没锁，pair2 不能锁')
  M.lock(st, 1)                       -- pair1 落到堆叠
  ok(M.canLock(st, 2), 'T4 队友锁进堆叠后，pair2 可以锁')
  M.stepDown(st, 2)
  ok(M.filled(st, 17, 5) ~= 0 and M.filled(st, 18, 6) ~= 0, 'T4 pair2 落到 pair1 上面并并入堆叠')
end

-- T5 消行后，其它活动块按下方消行数下移
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 19, 1, 10)
  fillRow(st, 20, 1, 10)
  M.setPiece(st, 1, 'O', 11, 19, 0)
  M.setPiece(st, 2, 'O', 1, 15, 0)
  local cleared = M.lock(st, 1)
  ok(cleared == 2, 'T5 12 列全宽两行同时消')
  ok(st.pairs[2].y == 17, 'T5 pair2 下移 2 行')
  ok(st.pairs[1].lines == 2 and st.pairs[1].score == 300, 'T5 记分归触发的一对')
end

-- T6 12 列宽度：只补满 11/12 列时仅那一行消
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 20, 1, 11)
  M.setPiece(st, 1, 'O', 11, 19, 0)
  local cleared = M.lock(st, 1)
  ok(cleared == 1, 'T6 第 20 行满 12 列')
  ok(M.filled(st, 20, 11) ~= 0 and M.filled(st, 20, 12) ~= 0, 'T6 原 19 行内容下移')
  ok(M.filled(st, 19, 1) == 0, 'T6 19 行空出')
end

-- T7 顶死：出生位被堆叠占
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false,
                    queues = { { 'T' }, { 'T' } } }
  st.stack[1][5] = 1
  M.setPiece(st, 1, 'O', 1, 10, 0)
  M.lock(st, 1)
  ok(st.over == true, 'T7 出生位被堆叠占 → over')
end

-- T8 出生槽：两块同时出生不互相重叠
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2,
                    queues = { { 'T' }, { 'T' } } }
  ok(st.pairs[1].x == 3 and st.pairs[2].x == 9, 'T8 两块出生列分槽（3 / 9）')
  ok(M.canMove(st, 1, 0, 1) and M.canMove(st, 2, 0, 1), 'T8 两块在各自槽位正常下落、互不阻挡')
end

-- T9 出生位被队友活动块占：等待；空出后再出生
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false,
                    queues = { { 'O' }, { 'T' } } }
  M.setPiece(st, 1, 'O', 8, 1, 0)     -- 占住 pair2 的出生槽（cols 9-11 与 8-9 重叠）
  local okSpawn = M.spawn(st, 2)
  ok(okSpawn == false and st.pairs[2].name == nil, 'T9 出生位被队友占 → 等待，不判负')
  ok(st.over == false, 'T9 等待不触发顶死')
  M.setPiece(st, 1, 'O', 8, 5, 0)     -- 队友移开
  M.trySpawn(st)
  ok(st.pairs[2].name == 'T', 'T9 空出后正常出生')
end


-- ---------------------------------------------------------------------------
-- T10 充能只记给触发消行的方块（不是全局）
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 19, 1, 10)
  fillRow(st, 20, 1, 10)
  M.setPiece(st, 1, 'O', 11, 19, 0)
  M.lock(st, 1)                       -- 2 行 = 12+10 + 落地 1 = 23
  ok(st.pairs[1].charge == 23, 'T10 pair1 充能 23（2 消 22 + 落地 1）')
  ok(st.pairs[2].charge == 0, 'T10 pair2 没有充能（不是全局加）')
end

-- ---------------------------------------------------------------------------
-- T11 技能释放：立即删除最底部 2 行有内容的行，上方下移
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 18, 1, 3)
  fillRow(st, 19, 1, 5)
  fillRow(st, 20, 1, 5)
  st.pairs[1].charge = 40
  local removed = M.castSkill(st, 1, 15)
  ok(removed == 2, 'T11 删掉 2 行')
  ok(st.pairs[1].charge == 0 and st.pairs[1].skillT == 15, 'T11 充能清零 + 技能时长按传入值（15 秒）')
  ok(M.filled(st, 20, 1) ~= 0, 'T11 原 18 行内容下移到 20 行')
  ok(M.filled(st, 19, 1) == 0, 'T11 19 行是空出来的')
end

-- ---------------------------------------------------------------------------
-- T12 充能不足不能放技能
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  st.pairs[1].charge = 39
  ok(M.castSkill(st, 1) == 0, 'T12 39 点不能释放')
  ok(st.pairs[1].skillT == 0, 'T12 技能未启动')
end

-- ---------------------------------------------------------------------------
-- T13 两个方块两套独立技能
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 20, 1, 2)
  st.pairs[1].charge = 40
  st.pairs[2].charge = 10
  M.castSkill(st, 1, 20)
  ok(st.pairs[1].charge == 0 and st.pairs[2].charge == 10, 'T13 放技能只清自己的充能')
  ok(st.pairs[1].skillT == 20 and st.pairs[2].skillT == 0, 'T13 两个方块技能互相独立')
end

-- ---------------------------------------------------------------------------
-- T14 释放瞬间的消行把活动块一起下移
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  fillRow(st, 19, 1, 5)
  fillRow(st, 20, 1, 5)
  M.setPiece(st, 2, 'O', 1, 15, 0)
  st.pairs[1].charge = 40
  M.castSkill(st, 1)
  ok(st.pairs[2].y == 17, 'T14 上方活动块跟随下移 2 行（15 -> 17）')
end

-- ---------------------------------------------------------------------------
-- T15 技能持续时间沿用单机成长表（等级越高越久）
-- ---------------------------------------------------------------------------
do
  local function near(a, b) return math.abs(a - b) < 1e-6 end
  ok(near(M.skillDuration(1), 10.04), 'T15 Lv1 持续 10.04s（10 + 0.04）')
  ok(near(M.skillDuration(2), 10.08), 'T15 Lv2 持续 10.08s')
  ok(near(M.skillDuration(3), 15.12), 'T15 Lv3 持续 15.12s（15 + 0.12）')
  ok(near(M.skillDuration(5), 20.2), 'T15 Lv5 持续 20.2s（20 + 0.20）')
end

-- ---------------------------------------------------------------------------
-- T16 没有可删的行时，照常消耗充能（技能主效果是全控）
-- ---------------------------------------------------------------------------
do
  local st = M.new{ cols = 12, rows = 20, pairs = 2, autospawn = false }
  st.pairs[1].charge = 40
  local removed = M.castSkill(st, 1, 10)
  ok(removed == 0, 'T16 空盘没有可删的行')
  ok(st.pairs[1].charge == 0 and st.pairs[1].skillT == 10, 'T16 仍消耗 40 充能并启动技能')
end

-- ---------------------------------------------------------------------------
-- T17 技能等级取两人中较低者
-- ---------------------------------------------------------------------------
do
  local function near(a, b) return math.abs(a - b) < 1e-6 end
  ok(near(M.pairSkillDuration(1, 5), M.skillDuration(1)), 'T17 (Lv1, Lv5) 取 Lv1')
  ok(near(M.pairSkillDuration(5, 3), M.skillDuration(3)), 'T17 (Lv5, Lv3) 取 Lv3')
end

print('')
print(('RESULT  pass=%d fail=%d'):format(pass, fail))
if fail > 0 then os.exit(1) end
