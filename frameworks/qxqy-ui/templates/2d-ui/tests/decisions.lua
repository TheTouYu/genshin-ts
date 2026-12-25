-- Matched-input check: keep board, step budget and actions fixed, turn off one mechanic.
-- Successful route under suppression would refute that *this route* needs the link.
local R=dofile('lua/game/rules.lua')
local config=dofile('lua/game/theme.lua')
local function hash(b) return table.concat(b.tiles,',')..':'..b.used..':'..b.score end
local function control(theme,lv,initial,inputs)
  local plain,blind,replay=R.board(theme,lv),R.board(theme,lv),R.board(theme,lv)
  assert(hash(plain)==initial and hash(blind)==initial and hash(replay)==initial)
  plain.link={}
  local differs=false
  for _,i in ipairs(inputs) do
    assert(R.action(replay,i))
    if plain.status=='play' then assert(R.action(plain,i)) end
    if blind.status=='play' then
      local j=1+(blind.used*7+theme.seed)%#blind.tiles
      while blind.kind=='route' and (j==blind.start or blind.targets[j]) do j=j%#blind.tiles+1 end
      assert(R.action(blind,j))
    end
    if hash(replay)~=hash(plain) then differs=true end
  end
  assert(replay.status=='win' and R.stars(replay,true)==1 and R.stars(replay,false)==3)
  assert(differs==(lv>=3))
  return plain.status=='win',blind.status=='win'
end
local function run(t,count)
  local blind,retained,changed,open,steps=0,0,0,0,0
  for seed=0,count-1 do
    local theme={kind=t.kind,seed=t.seed+seed}
    for lv=1,R.levels do
      local b=R.board(theme,lv)
      local before=hash(b)
      for a,c in pairs(b.link) do
        assert(b.link[c]==a and a~=c)
        local x,y=b.tiles[a],b.tiles[c]
        assert(R.action(b,a) and b.tiles[a]~=x and b.tiles[c]~=y)
        assert(R.action(b,'undo') and hash(b)==before)
      end
      local inputs={}
      while b.status=='play' do
        local i=assert(R.hint(b))
        inputs[#inputs+1]=i
        assert(R.action(b,i))
      end
      assert(b.status=='win' and b.used==#inputs and b.used<=b.par and b.limit>b.par)
      local same,automatic=control(theme,lv,before,inputs)
      if automatic then blind=blind+1 end
      if lv<3 then assert(same);open=open+1
      elseif same then retained=retained+1 else changed=changed+1 end
      steps=steps+#inputs
    end
  end
  assert(open==2*count and changed+retained==4*count)
  assert(changed>=3*count and blind<=count,'solve without decisions: '..blind..' / no link: '..retained)
  return {kind=t.kind,solved=6*count,steps=steps,intro=open,linkOffWins=retained,changed=changed,blindWins=blind}
end
local function summary(t)
  return string.format('{"kind":"%s","solved":%d,"steps":%d,"intro":%d,"linkOffWins":%d,"changed":%d,"blindWins":%d}',
    t.kind,t.solved,t.steps,t.intro,t.linkOffWins,t.changed,t.blindWins)
end
local sets={}
for _,k in ipairs{'route','flip'} do sets[#sets+1]=summary(run({kind=k,seed=0},128)) end
sets[#sets+1]=summary(run(config,1))
print('PASS ['..table.concat(sets,',')..']')
