-- Run with lua53 tests/play.lua from a generated project. No simulator or saves.
local function loadGame(name) return dofile('lua/game/'..name..'.lua') end
local Rules,Room,V,App=loadGame('rules'),loadGame('room'),loadGame('view'),loadGame('app')
local current=loadGame('theme')
local boards,turns,peaks,frames=0,0,0,0
local function snapshot(b) return table.concat(b.tiles,',')..':'..b.used..':'..b.score end
local function move(r,p,op,expected)
  local rev=r.rev
  local ok,why=Room.act(r,p,op,rev)
  assert(ok==expected,tostring(p)..' '..op..' '..(why or 'unexpected success'))
  assert(r.rev==rev+(ok and 1 or 0))
  if ok then assert(not Room.act(r,p,op,rev),'accepted stale input') end
end
local function round(theme,count,mode)
  local r=Room.new(theme,Rules)
  assert(not Room.join(r,0) and not Room.join(r,9))
  for i=1,count do
    assert(Room.join(r,i));assert(not Room.join(r,i))
    move(r,i,mode,true)
  end
  move(r,count,'start',false)
  move(r,1,'start',true)
  assert(r.phase=='play' and r.mode==mode)
  if count<8 then
    assert(Room.join(r,count+1))
    assert(not r.side[count+1])
    move(r,count+1,'tile6',false)
  end
  return r
end

for _,kind in ipairs{'route','flip'} do
  local theme={title='夏夜星图',world=kind=='route' and 'sea' or 'forest',kind=kind,capacity=8}
  for seed=0,127 do
    theme.seed=seed
    for lv=1,Rules.levels do
      local b=Rules.board(theme,lv)
      local before=snapshot(b)
      assert(b.status=='play' and before==snapshot(Rules.board(theme,lv)))
      local i=Rules.hint(b)
      assert(not Rules.action(b,0) and not Rules.action(b,1.5) and not Rules.action(b,'undo'))
      if kind=='route' then assert(not Rules.action(b,b.start)) end
      assert(Rules.action(b,i) and snapshot(b)~=before)
      assert(Rules.action(b,'undo') and snapshot(b)==before)
      local prefix=0
      while b.status=='play' do
        assert(b.score<b.total)
        prefix=b.score
        assert(Rules.action(b,assert(Rules.hint(b))))
        turns=turns+1
      end
      assert(b.status=='win' and b.score>prefix and b.used<=b.par)
      assert(not Rules.action(b,i))
      boards=boards+1
    end
  end
  for n=2,8 do
    for _,mode in ipairs{'coop','race'} do
      local r=round(theme,n,mode)
      move(r,1,'undo',false)
      move(r,2,'tile6',false)
      local last
      while r.phase=='play' do
        local p=r.turn
        local side=r.side[p]
        if mode=='race' then assert(side~=last) end
        if mode=='coop' then assert(p==r.boards[1].used%n+1) end
        local b=r.boards[side]
        move(r,p,'tile'..assert(Rules.hint(b)),true)
        last=side
      end
      assert(r.boards[1].status=='win')
      if mode=='race' then
        assert(last==2 and r.winner==0 and snapshot(r.boards[1])==snapshot(r.boards[2]))
      else assert(r.winner==1) end
      move(r,2,'next',false);move(r,1,'next',true)
      assert(r.phase=='lobby' and r.level==2 and next(r.votes)==nil)
      move(r,1,'start',false)
      move(r,1,'coop',true);move(r,2,'race',true)
      move(r,1,'start',false);assert(r.phase=='lobby')
      move(r,2,'coop',true)
      move(r,1,'start',true);assert(r.mode=='coop')
      local mark=Rules.hint(r.boards[1])
      local before=snapshot(r.boards[1])
      move(r,1,'mark'..mark,false);move(r,2,'mark'..mark,true)
      assert(r.turn==1 and snapshot(r.boards[1])==before and r.mark.p==2)
      move(r,2,'mark'..mark,false)
      assert(Room.leave(r,1) and r.host==2 and r.turn==2)
      assert(not r.mark)
      assert(Room.join(r,1) and not r.side[1])
      assert(Room.leave(r,2) and r.reason and r.phase=='end' and r.winner==0)
      move(r,r.host,'next',false)
    end
  end
  local r=round(theme,4,'race')
  move(r,2,'mark1',false)
  assert(Room.leave(r,1) and r.host==2 and r.turn==3)
  move(r,3,'tile'..Rules.hint(r.boards[1]),true)
  assert(Room.leave(r,2) and r.turn==4)
  assert(Room.leave(r,4) and r.phase=='end' and r.reason)
  assert(Room.leave(r,5) and Room.leave(r,3) and r.host==nil and r.phase=='lobby')
  local c=round(theme,3,'coop')
  local i=Rules.hint(c.boards[1])
  move(c,4,'mark'..i,false)
  move(c,2,'mark'..i,true)
  move(c,3,'mark'..i,false)
  assert(Room.leave(c,2) and not c.mark)
  move(c,3,'mark'..i,true)
  move(c,1,'tile'..i,true)
  assert(not c.mark and c.turn==3 and c.boards[1].used==1)
  local loss=Room.localGame(theme,Rules,'solo',1)
  while loss.phase=='play' do move(loss,1,'tile1',true) end
  assert(loss.boards[1].status=='loss' and loss.winner==0)
  move(loss,1,'next',false);move(loss,1,'again',true)
  assert(loss.phase=='play' and loss.boards[1].used==0)
  -- A blue win is provisional until gold has had exactly the same number of turns.
  local contest=round(theme,2,'race')
  local a,b=table.unpack(contest.boards)
  while a.status=='play' do
    move(contest,1,'tile'..assert(Rules.hint(a)),true)
    assert(contest.phase=='play' and contest.turn==2 and a.used==b.used+1)
    move(contest,2,'tile1',true)
    assert(a.used==b.used)
  end
  assert(contest.winner==1 and contest.phase=='end')
end

local function inspect(game)
  local hits,names={},{}
  local count=game.visit(function() end)
  assert(count<950,count)
  peaks=math.max(count,peaks)
  frames=frames+1
  for _,n in ipairs(game.list) do
    local k,x,y,w,h,_,_,s=table.unpack(n)
    assert(w>0 and h>0 and x==x and y==y)
    if k=='hit' then
      assert(x>=w/2 and x+w/2<=1600 and y>=h/2 and y+h/2<=900,s)
      assert(not names[s],s)
      for _,m in ipairs(hits) do
        assert(math.abs(x-m[2])*2>=w+m[4] or math.abs(y-m[3])*2>=h+m[5],s..' vs '..m[8])
      end
      names[s]=true;hits[#hits+1]=n
    end
  end
  return names
end
local a=App.new(current,Rules,Room,V,{online=true})
assert(inspect(a).tile1)
local function tap(op) assert(inspect(a)[op],op);a.input(op) end
for _=1,31 do a.step(.1) end
assert(a.u.coach==Rules.hint(a.r.boards[1]))
tap('menu');tap('help')
assert(not inspect(a).tile1);tap('close')
for lv=1,Rules.levels do
  tap('menu');tap('level'..lv);tap('hint')
  local first=a.u.hint
  tap('tile'..first)
  assert(a.u.pulse==first)
  inspect(a)
  local dynamic=0
  a.step(.09);a.visit(function() dynamic=dynamic+1 end)
  assert(dynamic>10 and dynamic<150)
  for _=1,7 do a.step(.1) end
  assert(not a.u.pulse)
  tap('undo');assert(a.r.boards[1].used==0)
  while a.r.phase=='play' do tap('hint');tap('tile'..a.u.hint) end
  assert(a.u.best[lv] and a.u.medals[lv]==1 and not inspect(a).tile1)
  tap('again');assert(not a.u.assisted)
  while a.r.phase=='play' do tap('tile'..Rules.hint(a.r.boards[1])) end
  assert(a.u.medals[lv]==3)
  tap('again')
  while a.r.phase=='play' do tap('hint');tap('tile'..a.u.hint) end
  assert(a.u.medals[lv]==3,'assisted run displaced independent best')
  tap('next')
end
tap('menu');tap('race')
assert(not inspect(a).hint);tap('switch');assert(not inspect(a).tile1);tap('switch')
tap('menu');tap('coop');tap('hint');tap('tile'..a.u.hint)
assert(a.r.turn==2)
a.network(1);assert(a.event('join',1));assert(a.event('join',2))
assert(inspect(a).start)
for i=1,2 do assert(a.event('act',i,'race',a.r.rev)) end
assert(a.event('act',1,'start',a.r.rev))
assert(a.event('join',3))
a.u.me=3;a.dirty=true
assert(not inspect(a).tile1 and not inspect(a).hint)
assert(a.event('leave',1))
assert(a.r.host==2 and a.r.phase=='end')
assert(not inspect(a).again and inspect(a).leave)
print('PASS',boards,'boards',turns,'hint steps',frames,'UI states',peaks,'peak foreground','coop & race 2-8')
local heard={}
local sfx=App.new(current,Rules,Room,V,{cue=function(id) heard[#heard+1]=id end})
sfx.input('hint');sfx.input('hint')
assert(#heard==1 and heard[1]=='mark','duplicated hint')
sfx.step(.1);sfx.input('sound');sfx.input('hint')
assert(#heard==1)
sfx.step(.1);sfx.input('sound')
assert(#heard==2 and heard[2]=='lit')
sfx.step(.1);sfx.localGame('solo',3)
local id=next(sfx.r.boards[1].link)
sfx.input('tile'..id)
assert(heard[3]=='pair' and #heard==3)
for _=1,8 do sfx.step(.1);sfx.visit(function()end) end
assert(#heard==3,'repainting replayed a cue')
