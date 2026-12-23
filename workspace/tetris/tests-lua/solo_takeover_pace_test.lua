-- 3787: a 15.76 s cast placed 20 consecutive pieces through the height fallback.
-- Drive the real solo entry and skill, then isolate the first planning window.
local json=assert(loadfile('tests-lua/json.lua'))('module')
local file=assert(io.open('tetris.save.json','r'))
local save=json.decode(file:read('*a'))
file:close()
local shim=dofile('tests-lua/engine_shim.lua')
local function up(fn,name)
  for i=1,200 do
    local k,v=debug.getupvalue(fn,i)
    if k==name then return v end
  end
  error('missing '..name)
end
local function exercise(level)
  local e=shim.new{save=save,project_root='.',source_mode='repo'}
  assert(not e:load_main())
  local function step(n) for i=1,n do e:step(1/60) end end
  local function press(n)
    e:key('KeyboardCraftspersonKey'..n..'Down');step(1)
    e:key('KeyboardCraftspersonKey'..n..'Up');step(1)
  end
  step(100)
  for _,n in ipairs{41,36,39,41} do press(n) end
  step(54)
  assert(up(e.env.OnUpdate,'FN').session.page()=='direct.soloPlay')
  press(27);press(27)
  e.env.SK.lv.nahida=level
  e.env.CHGV.done[1]=true
  press(12)
  local g=up(e.env.OnUpdate,'G')[1]
  local tk,c=e.env.SEATS[1].tk,g.elementFight.state
  assert(tk.state=='ai')
  for i=1,240 do
    if not g.elementFight.frozen(g) and g.piece then break end
    step(1)
  end
  assert(g.piece and not g.elementFight.frozen(g))
  c.seeds,c.boards[1].marks,c.shots,c.bonus={},{},{},0
  -- 15 rows high, with a well on the right. An O can clear two rows,
  -- but every legal placement remains higher than the old 12-row cutoff.
  for r=1,20 do for x=1,10 do g.board[r][x]=r>=6 and x<9 and 4294287420 or 0 end end
  local p={name='O',n=2,color=4294300220,x=5,y=1,cells={{1,1},{1,2},{2,1},{2,2}}}
  g.piece,g.st.can=p,false
  local log=#e.log_texts
  local moved,locked
  for i=1,300 do
    local x=p.x
    step(1)
    if p.x~=x then moved=moved or i end
    if g.piece~=p then locked=i;break end
    assert(math.abs(p.x-x)<=2,'teleported to fallback')
  end
  print('takeover high stack',level,'first move',moved,'lock',locked)
  assert(table.concat(e.log_texts,'\n',log+1):find('ai topout fallback',1,true))
  assert(moved and moved>=12 and locked and locked>moved and locked>=60,'skipped paced input')
  assert(tk.state=='ai' and #e.errors==0)
  press(39)
  assert(tk.state=='play','human control must return immediately')
end
exercise(1)
exercise(5)
print('solo takeover high stack: standard and hard paced, manual override PASS')
