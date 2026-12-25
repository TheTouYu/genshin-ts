-- Full finite domain of the two deterministic game builders. Run from host root.
-- Range arguments are inclusive to make an unexpected case directly reproducible.
local R=dofile('frameworks/qxqy-ui/templates/2d-ui/lua/game/rules.lua')
local first,last=tonumber(arg[1] or '0'),tonumber(arg[2] or '65520')
assert(first and last and first%1==0 and last%1==0 and first>=0 and first<=last and last<65521)
local total,steps=0,0
print('kind','level','boards','min','max','played','linkOffWins','unchanged','firstUnchanged')
for _,kind in ipairs{'route','flip'} do
  for lv=1,R.levels do
    local lo,hi,used,wins,identical,bad=1000,0,0,0,0,-1
    for seed=first,last do
      local theme={kind=kind,seed=seed}
      local b=R.board(theme,lv)
      local twin=R.board(theme,lv)
      twin.link={}
      assert(b.status=='play' and twin.status=='play' and b.limit==twin.limit and b.limit>b.par)
      local moved=false
      while b.status=='play' do
        local i=R.hint(b)
        if not i or not R.action(b,i) then error(kind..' level '..lv..' seed '..seed..' missing hint') end
        if twin.status=='play' then assert(R.action(twin,i)) end
        if b.link[i] then moved=true end
      end
      if b.status~='win' or b.used>b.par or b.used==0 then error(kind..' level '..lv..' seed '..seed..' unreachable') end
      lo,hi,used=math.min(lo,b.used),math.max(hi,b.used),used+b.used
      if twin.status=='win' then wins=wins+1 end
      if not moved then
        identical=identical+1
        if bad==-1 then bad=seed end
      end
    end
    local count=last-first+1
    print(kind,lv,count,lo,hi,used,wins,identical,bad)
    io.flush()
    if lv<3 then assert(wins==count and identical==count)
    else assert(wins==0 and identical==0,kind..' level '..lv..' linked invariant') end
    total,steps=total+count,steps+used
  end
end
assert(total==(last-first+1)*R.levels*2)
print('PASS',first,last,total,steps)
