-- 发现跟随自己实际造成的反应。验证断线重放、旁观、全部 13 种图标、队伍切换。
local E=require('lua.tetris.core_element')
local D=require('lua.tetris.core_discovery')
local list={}
local all={}
for _,src in ipairs{E.REACTIONS,E.EXTRAS} do for _,p in ipairs(src) do all[#all+1]=p end end
assert(#all==22)
for _,p in ipairs(all) do
  for owner=1,2 do
    local book=D.new(E)
    local a={combat=E.new({}),myBoard=3-owner}
    local e=E.fx(a.combat,'reaction',owner,.82,{owner=owner,icon=p.icon,variant=p.variant})
    assert(not book.tick(a,1) and #book.pages==0)
    a.spectator=true;a.myBoard=owner
    assert(not book.tick(a,1) and #book.pages==0)
    a.spectator=false
    assert(not book.tick(a,.05) and #book.pages==1 and book.pages[1][2]==p.label)
    assert(book.tick(a,.75):find(p.label,1,true))
    assert(not book.tick(a,3.8) and #book.pages==1)
    book.tick(nil,0)
    assert(not book.tick(a,4) and #book.pages==1)
  end
  list[#list+1]=p
end
local book=D.new(E)
local c=E.new({})
local a={combat=c,myBoard=1}
for _,p in ipairs(list) do E.fx(c,'reaction',2,.82,{icon=p.icon,variant=p.variant,owner=1}) end
E.fx(c,'shot',2,.3,{fromBoard=1,el=3})
E.fx(c,'rescue',1,1,{amount=350})
c.stop=.5
assert(not book.tick(a,1))
c.stop=0
for i=1,18 do
  assert(book.tick(a,.8) and book.current==i)
  book.tick(a,3.61)
end
assert(#book.pages==18 and #book.pending==0 and not book.current)
print('discovery: 17 pairs + 5 derivatives, both owners, 16 reaction pages, 2 field lessons, spectating and replays OK')
