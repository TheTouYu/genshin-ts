local ROOT='.'
local function load(p) return assert(loadfile(ROOT..'/'..p))() end
local SEAT = load('lua/tetris/core_seatwire.lua')
local function pstate(t)
  return SEAT.packState { stage=t.stage, mode=t.mode or 0, coopVotes=t.coop or 1, pvpVotes=t.pvp or 0,
    players=t.players, readyMask=t.ready or 0, secondsLeft=t.left, version=t.version }
end
local function pseat(t)
  return SEAT.packSeat { slot0=t.s[1] or 0, slot1=t.s[2] or 0, slot2=t.s[3] or 0, slot3=t.s[4] or 0,
    stage=t.stage, version=t.version, half=t.half }
end
print('-- VOTE v1 players=2 left=15')
print('state =', pstate { stage=1, players=2, left=15, version=1 })
print('lo    =', pseat { stage=1, s={5,7}, version=1, half=0 })
print('hi    =', pseat { stage=1, s={}, version=1, half=1 })
print('-- SEAT v2 players=4 activePairs=2 slots {1,2,0,0}  (槽3/4 空 -> 可点)')
print('state =', pstate { stage=2, players=4, left=20, version=2 })
print('lo    =', pseat { stage=2, s={1,2,0,0}, version=2, half=0 })
print('hi    =', pseat { stage=2, s={}, version=2, half=1 })
print('-- 解码自检')
local lo = pseat { stage=2, s={1,2,0,0}, version=2, half=0 }
local f = SEAT.decode(pstate { stage=2, players=4, left=20, version=2 }, lo, pseat { stage=2, s={}, version=2, half=1 })
print('stage', f.stage, 'players', f.players, 'slots', f.slots[1], f.slots[2], f.slots[3], f.slots[4])
print('-- 设计坐标 -> 像素（1600x900, k=1.25, 中心原点, y 向上）')
local function px(x, y, k) k = k or 1.25; return 800 + x * k, 450 + y * k end
local function show(name, x, y) local a, b = px(x, y); print(string.format('%s 设计(%d,%d) -> 像素(%.1f,%.1f)', name, x, y, a, b)) end
show('vote.coop 卡心', -210, 18)
show('vote.pvp 卡心', 210, 18)
show('seat.3 槽心(合作 slotX[0]=-170? 取对2 b槽)', 82, 28)
show('seat.3 槽心(对2 ★槽 slotX[1]=-170)', -170, 28)
show('seat.random 按钮心', 295, -232)
show('ready.1 徽章心', 315, 104)
