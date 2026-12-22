-- 结束关卡的信号不是竞技比赛的 END。所有参与者（包括练习和观战）必须同意。
local M=require('lua.tetris.core_quick')
local clock,frames,people,packets,sends=0,nil,{},{},{}
local function roster(ids,round)
  frames={members={},matchId=2,stage=3,round=round or 1}
  for _,id in ipairs(ids) do
    frames.members[#frames.members+1]={id=id,activity=id==3 and 3 or id==12 and 1 or 2}
  end
end
local function make(pid,err)
  people[pid]=M.settlement({
    settleLeft=function() return math.max(0,61-clock) end,
    finishStage=function()
      sends[#sends+1]=pid
      return not err
    end
  },{frame=function()return frames end,
    send=function(k,a,b)
      assert(k==54 and a>=0x40000000 and a<0x60000000)
      packets[#packets+1]={kind=70,a=pid,from=pid,b=a,c=b}
    end},function() return clock end,function() return pid end)
  return people[pid]
end
local function cast(id,p)
  local v=people[id]
  p=p or 'arena'
  v.tap(p)
  assert(v.tick(p):find('结算'))
  v.tap(p)
end
local function deliver()
  local old=packets
  packets={}
  for id,s in pairs(people) do
    for _,pkt in ipairs(old) do if pkt.from~=id then assert(s.packet(pkt)) end end
  end
  return old
end
local x=make(1)
local function view()return x.tick('arena') end
assert(view()=='结算未开放')
x.tap('arena');assert(view()=='还需 61 秒')
clock=3;assert(view()=='结算未开放')
clock=60
x.tap('arena');x.tap('arena');assert(view()=='还需 1 秒' and #sends==0)
clock=60.99;assert(view()=='还需 1 秒')
clock=61
assert(view()=='结算')
x.tap('arena');x.tap('arena');assert(view()=='同步座位中' and #sends==0)
roster({3})
x.tap('arena');x.tap('arena');assert(view()=='同步座位中' and #sends==0)
roster({1});frames.nMembers=2
x.tap('arena');x.tap('arena');assert(view()=='同步座位中' and #sends==0)
roster({1})
assert(view()=='结算')
x.tap('arena');clock=64;assert(view()=='结算')
x.tap('arena');assert(x.tick('result')=='结算')
cast(1);assert(view()=='已提交结算')
x.tap('arena');assert(#sends==1 and sends[1]==1)
sends={}
x=make(1,true);cast(1);assert(view()=='结算失败')
sends={}
roster({12,3,16,1});x=make(1)
make(3);make(12);make(16)
cast(1);cast(3);cast(16)
local original=deliver()
assert(view()=='撤回 3/4')
assert(people[12].tick('soloPlay')=='结算 3/4')
clock=66
assert(#sends==0)
cast(12,'soloPlay');deliver();assert(view()=='撤回 4/4')
people[3].tap('arena');deliver()
clock=70;view();assert(#sends==0)
for _,p in ipairs(original) do x.packet(p) end
assert(view()=='撤回 3/4')
cast(3);deliver()
roster({12,3,1});assert(view()=='结算')
for _,p in ipairs(original) do x.packet(p) end
assert(view()=='结算')
roster({12,3,16,1},2)
for _,p in ipairs(original) do x.packet(p) end
assert(view()=='结算')
cast(3);deliver()
clock=101
assert(view()=='结算' and people[3].tick('arena')=='结算')
for _,i in ipairs{3,12,16,1} do cast(i) end
packets={} -- drop first confirmations for every client
clock=103
for _,p in pairs(people) do p.tick('arena') end
deliver()
assert(view()=='撤回 4/4')
clock=104
for _=1,5 do for _,p in pairs(people) do p.tick('arena') end end
assert(#sends==1 and sends[1]==1)
-- 过早到达的提交可能被服务端拒绝。等待期间不会重发，超时撤票并允许双方操作。
clock=108.99;x.tap('arena');assert(view()=='已提交结算' and #sends==1)
clock=109;assert(view()=='结算可重试')
local withdrawals=deliver()
assert(#withdrawals>0 and people[3].tick('arena')=='撤回 3/4')
clock=113;assert(view()=='结算 3/4' and #sends==1)
cast(1);deliver();assert(view()=='撤回 4/4')
clock=114;assert(view()=='已提交结算' and #sends==2)
-- 换房间不向新成员发送上一轮的撤销。单机也要超时后手动再次确认。
packets={};roster({1})
clock=119;assert(view()=='结算可重试' and #packets==0)
cast(1);assert(view()=='已提交结算' and #sends==3)
clock=124;x.tap('arena');assert(view()=='确认结算' and #sends==3)
x.tap('arena');assert(view()=='已提交结算' and #sends==4)
print('stage_settle: 61s, confirmation, roster, spectators, revoke, expiry, no automatic resubmit')
