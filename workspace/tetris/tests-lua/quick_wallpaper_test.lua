local W=require('lua.tetris.core_wallpaper')
local D=require('lua.tetris.core_discovery')
local E=require('lua.tetris.core_element')
local cfg=require('lua.tetris.config').QUICK
local room=require('lua.tetris.core_room')
local t=0
local function now() return t end
local function player()
  local book=D.new(E,now)
  return W.new(book),book,{seen={}}
end
local function archive(found,order)
  return {flags=31,found=found,read=1,order=order or 0}
end
local function equal(a,b)
  for _,k in ipairs{'flags','found','read','order'} do assert(a[k]==b[k],k) end
end
local roles=cfg.skillRoles
local alternatives={
  nahida={bloom=22,quicken=17},keqing={overload=18,charged=20},
  columbina={vapor=12,freeze=19},ganyu={melt=13,conduct=15}
}
local w,book,q=player()
assert(#w.entries==5 and w.entries[1].id=='default')
assert(w.selected=='default' and w.unlocked('default'))
for i,role in ipairs(roles) do
  local entry=w.entries[i+1]
  assert(entry.id==role and #entry.name>0 and #entry.title>0 and #entry.hint>0)
  assert(not w.unlocked(role) and not w.choose(role))
end
assert(not w.choose(nil) and not w.choose('other') and not w.choose(2) and not w.choose({}))
equal(w.pack(q),{flags=0,found=0,read=0,order=0})

-- Actual discovered effects, not page reads, other players or spectator views.
local a={myBoard=1,combat=E.new({})}
local function discover(kind,owner)
  local reaction
  for _,r in ipairs(E.REACTIONS) do if r.kind==kind then reaction=r end end
  E.fx(a.combat,'reaction',owner,.8,{owner=owner,icon=assert(reaction).icon})
  book.tick(a,.1)
  a.combat.fx={}
end
a.spectator=true
discover('bloom',1)
a.spectator=false
discover('bloom',2)
assert(book.read(1) and not w.unlocked('nahida'))
for i,role in ipairs(roles) do
  for kind,id in pairs(alternatives[role]) do
    local old,oldBook,oldQ=player()
    assert(old.restore(oldQ,archive(1<<(id-1),id)))
    assert(old.selected=='default' and oldBook.seen[kind] and #oldBook.pending==0)
    assert(not old.unlocked(role) and not old.chooseAvatar(role))
    local legacy,_,user=player()
    assert(legacy.restore(user,archive(1<<(id-1),(1<<20)+(i-1)*19^5+id-11)))
    assert(legacy.selected==role and legacy.chooseAvatar(role) and legacy.face()==i)
    for _,name in ipairs(roles) do assert(legacy.unlocked(name)==(name==role)) end
    discover(kind,1)
    assert(book.items[kind].id==id and not w.unlocked(role))
  end
  assert(w.add(role,99) and not w.unlock(role) and not w.chooseAvatar(role))
  assert(w.add(role,3) and w.heart(role)==100)
  assert(w.unlock(role) and w.heart(role)==0 and not w.unlock(role) and not w.add(role,1))
end
assert(w.selected=='default' and w.avatar=='default','unlock must not auto-select')
assert(not w.add('default',100) and not w.unlock('nobody'))

-- Exercise every stable discovery in every occupied slot, including the top
-- 5 bits and the empty history. Check the wire format independently of restore.
local block=2476099
assert(19^5==block and (1<<20)+4*block-1==10952971 and 10952971<(12<<20))
local cases=0
for len=0,5 do
  for offset=0,17 do
    local raw,encoded=0,0
    for i=0,len-1 do
      local id=12+(offset+i)%18
      raw=raw|(id<<(5*i))
      encoded=encoded+(id-11)*19^i
    end
    local data=archive(0x1ffff800,raw)
    local state,guide,user=player()
    assert(state.restore(user,data))
    assert(user.aiUnlocked and user.seen.solo and user.seen.onlineaction and user.seen.onlinerotate)
    equal(state.pack(user),data)
    for index,role in ipairs(roles) do
      assert(state.add(role,100) and state.unlock(role) and state.choose(role))
      assert(state.chooseAvatar(roles[1]))
      local wire=state.pack(user)
      assert(wire.order==(1<<27)+(1<<20)+(index-1)*block+encoded)
      assert(wire.found==data.found+16+(1<<index)-1)
      equal(guide.pack(user),data)
      local pkt=room.pkt(2,8,56,wire.flags,wire.found,wire.read,wire.order)
      assert(pkt.d==wire.order)
      local nextState,nextGuide,nextUser=player()
      assert(nextState.restore(nextUser,wire) and nextState.selected==role and nextState.face()==1)
      assert(nextGuide.unread==guide.unread and #nextGuide.pending==0)
      equal(nextGuide.pack(nextUser),data)
      equal(nextState.pack(nextUser),wire)
      assert(nextState.choose('default') and nextState.chooseAvatar('default'))
      assert(nextState.pack(nextUser).order==data.order and nextState.unlocked(role))
      cases=cases+1
    end
  end
end
assert(cases==432)

-- Highest possible balance and a concurrent first read. An out-of-date ACK
-- cannot refund a purchase or roll back either equipped cosmetic.
local bank,_,person=player()
for _,role in ipairs(roles) do assert(bank.add(role,100)) end
local full=bank.pack(person)
assert(full.found==16 and (full.flags>>5)+(full.order&0x6000000)==101^4-1)
local joined,_,self=player()
assert(joined.add('ganyu',8) and joined.restore(self,full))
for _,role in ipairs(roles) do assert(joined.heart(role)==100) end
assert(joined.unlock('ganyu') and joined.chooseAvatar('ganyu'))
assert(joined.restore(self,full) and joined.heart('ganyu')==0 and joined.face()==4)
local copy,_,person2=player()
assert(copy.restore(person2,joined.pack(self)) and copy.face()==4 and copy.selected=='default')
for i,role in ipairs(roles) do assert(copy.heart(role)==(i==4 and 0 or 100)) end
local pendingRead,_,q2=player()
assert(pendingRead.add('nahida',4) and pendingRead.restore(q2,{found=16,read=0,flags=7<<5,order=0}))
assert(pendingRead.heart('nahida')==11)
assert(W.valid(archive(16,5<<27)) and not W.valid(archive(0,5<<27)) and not W.valid(archive(32)))
-- Every ownership mask, permitted avatar and eligible favorite round-trips
-- independently from the music bits. Old acknowledgements cannot undo edits.
local music=require('lua.tetris.core_music')
local combinations=0
for mask=0,15 do
  for face=0,4 do
    for i,id in ipairs(roles) do
      local state,_,user=player()
      for j,key in ipairs(roles) do
        if mask&(1<<(j-1))~=0 then assert(state.add(key,100) and state.unlock(key))
        else assert(state.add(key,j*21)) end
      end
      if state.chooseAvatar(roles[face] or 'default') and state.prefer(id) then
        for _,step in ipairs{0,33,63} do
          local packet=music.join(state.pack(user),10167,step)
          local profile,song,offset=music.split(packet)
          assert(song==10167 and offset==step)
          local again,_,me=player()
          assert(again.restore(me,profile) and again.favorite()==id and again.face()==face)
          for _,key in ipairs(roles) do
            assert(again.heart(key)==state.heart(key) and again.unlocked(key)==state.unlocked(key))
          end
          equal(profile,again.pack(me))
          combinations=combinations+1
        end
      end
    end
  end
end
assert(combinations==240)
local pending,_,localUser=player()
assert(pending.prefer('ganyu') and pending.restore(localUser,archive(16,5<<27)))
assert(pending.favorite()=='ganyu')
assert(not W.valid{found=16,read=0,flags=0x3fffffff,order=0x6000000})

-- A malformed archive cannot select a wallpaper or modify the guide.
local clean,readBook,readQ=player()
assert(not clean.restore(readQ,nil) and not clean.restore(nil,archive(0)))
for k,max in pairs{flags=31,found=0x1fffffff,read=0x1fffffff,order=0x1ffffff} do
  for _,bad in ipairs{false,'1',0/0,math.huge,-1,.5,max+1} do
    local data=archive(0)
    data[k]=bad
    assert(not clean.restore(readQ,data),k)
  end
end
for _,bad in ipairs{1,11,30,31,12<<5,12+12*32,10952972,11<<20,31<<20,
  (1<<20)+19,(1<<20)+1+19} do
  assert(not clean.restore(readQ,archive(0x1ffff800,bad)),bad)
end
assert(not clean.restore(readQ,archive(0,12)))
assert(not clean.restore(readQ,archive(0,(1<<20)+1)))
assert(clean.selected=='default' and not readQ.aiUnlocked and readBook.unread==11)
local ok,reason=clean.restore(readQ,archive(1<<11,(1<<20)+1))
assert(ok and reason=='locked' and clean.selected=='default' and not clean.choose('nahida'))
assert(readBook.seen.vapor and not clean.choose('columbina') and not clean.choose('ganyu'))

-- A preference change can race both the first load and previous save replies.
-- Exercise the same 55/56/71 transport and verify no spurious writes on ack.
local sent={}
local sync,receive=D.storage(function(...) sent[#sent+1]={...} end,function()return 2 end,now,nil,W.valid)
local function reply(kind,value,seat)
  return receive(room.pkt(2,8,71,value.flags,value.found,value.read,value.order,seat or 2,kind,0))
end
local function poll()
  local data=sync(w.pack(q))
  if data then assert(w.restore(q,data)) end
end
local remote,_,remoteQ=player()
assert(remote.restore(remoteQ,archive(1<<11,12)) and remote.add('columbina',100) and remote.unlock('columbina') and remote.choose('columbina'))
local initial=remote.pack(remoteQ)
assert(w.choose('nahida'))
poll()
assert(#sent==1 and sent[1][1]==55)
assert(reply(55,initial,3))
poll()
assert(not q.aiUnlocked)
assert(reply(55,initial))
poll()
assert(q.aiUnlocked and w.selected=='nahida')
t=1;poll()
local pending=w.pack(q)
assert(#sent==2 and sent[2][1]==56 and sent[2][5]==pending.order)
assert(w.choose('ganyu') and w.chooseAvatar('keqing') and reply(56,pending))
poll()
assert(w.selected=='ganyu')
t=2;poll()
local latest=w.pack(q)
assert(#sent==3 and sent[3][5]==latest.order and latest.order~=pending.order)
assert(reply(56,latest))
poll()
t=10;poll()
assert(#sent==3)
assert(reply(56,pending))
poll()
assert(w.selected=='ganyu')
t=12;poll()
assert(#sent==4 and sent[4][5]==latest.order)
local fresh,_,user=player()
assert(fresh.choose('default') and fresh.restore(user,latest))
assert(fresh.selected=='default' and fresh.unlocked('ganyu') and fresh.face()==2)
print('wallpaper: 8 migrations, '..cases..' wire round trips, purchases, malformed data and delayed replies PASS')
