-- Run from workspace/tetris. Read the same surface and mark state the visual preview uses.
local R=dofile('tools/tide-p0/rules.lua')
local M=dofile('tools/tide-p0/school/strike.lua')
local function make(row,rows)
 local g=R.new(1,{1},{id=11,still=true,rows=rows or {'...###....','...###....','...###....','...###....','...###....','...###....'}})
 assert(g:input('right'))
 local _,y=g:aim()
 for i=1,row-y do assert(g:input('soft')) end
 assert(g:aim()==5 and select(2,g:aim())==row)
 g.sp=100;g.wear={};g.time=0
 return g
end
local function cast(g,w,held)
 g.held=held or .05
 M.start(g,w)
 local a=assert(g.a)
 M.tick(g,a.contact-.001)
 assert(not a.done and not a.count)
 M.tick(g,.002)
 assert(a.done and a.count)
 M.tick(g,.35)
 return a
end
local function coords(a)
 local cells={}
 for i,p in ipairs(a.hits) do cells[i]=p.x..','..p.y end
 return table.concat(cells,' ')
end
for w,dist in ipairs({1,2,2,5}) do
 local near=make(14-dist)
 local far=make(13-dist)
 assert(#M.plan(near,w,1,false).hits>0)
 local a=cast(far,w)
 assert(a.count==0 and a.need==1 and far.broken==0 and #far.b.marks==0)
end
local g=make(13)
assert(cast(g,1).removed==1)
local second=cast(g,1)
assert(second.chain==2 and second.removed==3 and coords(second)=='4,15 5,16 6,15')
assert(coords(cast(make(12),2))=='4,15 5,15 6,15')
assert(coords(cast(make(12),3))=='5,15 5,16 5,17')
local hole=make(12)
hole:erase(5,16,true)
assert(coords(cast(hole,3))=='5,15')
local thin=make(12)
assert(cast(thin,2).removed==0 and cast(thin,2).removed==0 and cast(thin,2).removed==3)
local frost=make(13,{'....i.....','..........','..........','..........','..........','..........'})
assert(frost.E.at(frost.b,15,5,10))
assert(cast(frost,1).shatter==1 and not frost.E.at(frost.b,15,5,10))
local far=make(2,{'....w.....'})
assert(cast(far,5).count==1)
assert(far.E.at(far.b,20,5,6) and not far.E.at(far.b,20,5,10))
assert(cast(far,5,.73).count==1 and far.E.at(far.b,20,5,10))
local grass=make(9,{'...###....','...#####..','..........','..........','..........','..........'})
assert(cast(grass,4,.55).count==2 and grass.sp==60)
assert(grass.E.at(grass.b,15,5,4) and grass.E.at(grass.b,15,6,4))
assert(not grass.E.at(grass.b,16,7,4) and not grass.E.at(grass.b,16,8,4))
assert(grass:input('soft'))
assert(coords(M.plan(grass,4,1,true))=='5,15 6,15 7,16 8,16')
grass.held=.7;M.start(grass,5)
assert(grass.sp==20)
M.tick(grass,.95)
assert(grass.sp==20)
grass.held=.7;M.start(grass,4)
assert(not grass.a and grass.sp==20 and grass.bad and grass.msg=='重击需 40 体力')
for i=1,120 do M.tick(grass,1/60) end
assert(grass.sp>31 and grass.sp<33)
print('PASS reach, misses, combo, wear, stop at hole, shatter, long shot, charge, stamina and regeneration')
