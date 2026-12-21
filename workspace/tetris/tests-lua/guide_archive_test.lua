local E=require('lua.tetris.core_element')
local M=require('lua.tetris.core_discovery')
local t,seat=0,2
local function now() return t end
local function player() return {seen={}} end
local book,q=M.new(E,now),player()
local sent={}
local sync,receive=M.storage(function(...) sent[#sent+1]={...} end,function()return seat end,now)
local function poll() return sync(book.pack(q)) end
assert(book.unread==11 and not poll() and sent[1][1]==55)
assert(not receive{kind=70})
assert(receive{kind=71,e=1,f=55,a=31,b=0,c=0,d=0})
assert(receive{kind=71,e=2,f=55,a=32,b=0,c=0,d=0})
t=2;poll();assert(#sent==2 and sent[2][1]==55)
assert(book.read(2) and not book.read(2))
local a={combat=E.new({}),myBoard=1}
E.fx(a.combat,'shot',1,.8,{fromBoard=1,el=2})
book.tick(a,.1)
local old=1<<12
assert(receive{kind=71,e=2,f=55,a=31,b=old,c=1,d=13})
assert(book.restore(q,poll()))
assert(q.aiUnlocked and q.seen.solo and q.seen.onlinerotate and q.seen.onlineaction and q.seen.onlinesingle)
assert(book.unread==11 and book.list()[1].id==28 and book.list()[2].id==13)
assert(#book.pending==1 and book.pack(q).order==28+13*32)
assert(not poll() and #sent==2)
t=3;poll();local p=sent[3]
assert(p[1]==56 and p[2]==31 and p[3]==old+(1<<27) and p[4]==3 and p[5]==28+13*32)
assert(receive{kind=71,e=2,f=56,a=p[2],b=p[3],c=p[4],d=p[5]})
assert(book.restore(q,poll()))
t=64;poll();assert(#sent==3 and book.list()[1].time=='1 分钟前')
local other,oq=M.new(E,now),player()
assert(not other.restore(oq,{flags=-1,found=0,read=0,order=0}))
assert(other.restore(oq,book.pack(q)) and other.unread==11 and #other.pending==0)
assert(other.list()[1].id==28 and other.list()[2].id==13)
assert(other.restore(oq,{flags=31,found=0x1ffff800,read=0x1fffffff,order=0}))
assert(other.unread==0 and #other.list()==29 and other.pack(oq).found==0x1ffff800)
assert(#other.pending==0)
print('archive: 29 stable IDs, late load, monotone merge, isolation, retries and silent resumption PASS')
