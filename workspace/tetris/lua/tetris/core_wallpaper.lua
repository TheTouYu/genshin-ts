-- Cosmetic preference for one player's discovery book. The guide transport
-- still owns seat checks, retries, monotone progress and the first read.
local M={}
local choices={'nahida','keqing','columbina','ganyu'}
local rules={
  nahida={'bloom','quicken'},keqing={'overload','charged'},
  columbina={'vapor','freeze'},ganyu={'melt','conduct'},
}

-- The guide records up to five distinct discoveries, newest first in the low
-- bits. A legacy slot is empty (0) or holds a stable ID from 12 through 29.
-- Thus top slot 1..11 is unused. Encode four blocks of 19^5 values there.
-- Max 10,952,971 < 12 << 20 and < the server's 25-bit limit. The default
-- always uses the original encoding. Keep this mapping stable across releases.
local start=1<<20
local block=19*19*19*19*19
local function valid(n,max)
  return type(n)=='number' and n>=0 and n<=max and n%1==0
end
local function compact(order)
  local value=0
  for j=4,0,-1 do
    local id=(order>>(j*5))&31
    if id~=0 and (id<12 or id>29) then return nil end
    value=value*19+(id==0 and 0 or id-11)
  end
  return value
end
local function unpackOrder(order,found)
  local top=order>>20
  local encoded=top>0 and top<12
  local choice='default'
  if encoded then
    local n=order-start
    choice=choices[1+n//block]
    if not choice then return end
    order=n%block
  end
  local recent,seen=0,0
  local radix=encoded and 19 or 32
  for j=0,4 do
    if order==0 then break end
    local id=order%radix
    if id==0 then return end -- gap before an older discovery
    if encoded then id=id+11 end
    if id<12 or id>29 then return end
    local bit=1<<(id-1)
    if found&bit==0 or seen&bit~=0 then return end
    seen=seen|bit
    recent=recent|(id<<(5*j))
    order=order//radix
  end
  return recent,choice
end

-- An archive written before v10.17 has no bits set for the eleven built-in
-- lessons in found. The low four now mean owned, bit 4 identifies this layout.
-- The server ORs only permanent flags; balances and choices are replaceable.
local version=16
local function index(id)
  for i,key in ipairs(choices) do if id==key then return i end end
end
local function decode(data)
  if type(data)~='table' or not valid(data.flags,0x3fffffff) or not valid(data.order,0x3fffffff)
    or not valid(data.found,0x1fffffff) or not valid(data.read,0x1fffffff) then return end
  local current=data.found&version~=0
  if data.found&0x7e0~=0 or not current and (data.found&15~=0 or data.flags>31 or data.order>=1<<25) then return end
  local order,choice=unpackOrder(data.order&0x1ffffff,data.found)
  local code=(data.flags>>5)|(data.order&0x6000000)
  local avatar=data.order>>27
  if not order or code>=101^4 then return end
  local amounts={}
  for _,key in ipairs(choices) do amounts[key]=code%101;code=code//101 end
  -- Portrait 0..4 keeps the old meaning. Without a portrait, 5..7 select
  -- favorites 2..4. An equipped portrait is owned and has a zero balance,
  -- so its unused digit can hold the favorite. Zero still means auto.
  local target=0
  if avatar>4 then target,avatar=avatar-3,0
  elseif avatar>0 and data.found&(1<<(avatar-1))~=0 then
    target,amounts[choices[avatar]]=amounts[choices[avatar]],0
    if target>4 or target==1 then return end
  end
  return {guide={flags=data.flags&31,found=data.found&0x1ffff800,read=data.read,order=order},
    owned=data.found&15,amounts=amounts,choice=choice,avatar=choices[avatar] or 'default',
    favorite=choices[target],legacy=not current}
end
function M.valid(data) return decode(data)~=nil end

function M.new(book)
  local w={selected='default',avatar='default',entries={
    {id='default',name='默认',title='经典四人',hint='一开始就能使用'},
    {id='nahida',name='纳西妲',title='书页生春',hint='草元素与技能'},
    {id='keqing',name='刻晴',title='灯海剑鸣',hint='雷元素与伤害'},
    {id='columbina',name='哥伦比娅',title='月潮回响',hint='水元素与反应'},
    {id='ganyu',name='甘雨',title='云海初醒',hint='冰元素与消行'},
  }}
  local restored,decided,portrait=false,false,false
  local owned,hearts=0,{}
  function w.unlocked(id)
    local i=index(id)
    return id=='default' or i~=nil and owned&(1<<(i-1))~=0
  end
  function w.heart(id) return hearts[id] or 0 end
  local preferred,manual=1,false
  local function eligible(id) return not w.unlocked(id) and w.heart(id)<100 end
  local function find(first)
    for offset=0,3 do
      local i=(first+offset-1)%4+1
      if eligible(choices[i]) then return i end
    end
  end
  function w.favorite() return choices[find(preferred)] end
  function w.prefer(id)
    local i=index(id)
    if not i or not eligible(id) then return false end
    preferred,manual=i,true
    return true
  end
  function w.add(id,n)
    if not index(id) or w.unlocked(id) or not valid(n,100) or n==0 then return false end
    hearts[id]=math.min(100,w.heart(id)+n)
    return true
  end
  function w.unlock(id)
    if w.unlocked(id) or w.heart(id)~=100 then return false end
    owned=owned|(1<<(index(id)-1))
    hearts[id]=0
    return true
  end
  function w.choose(id)
    if not w.unlocked(id) then return false end
    w.selected,decided=id,true
    return true
  end
  function w.chooseAvatar(id)
    if not w.unlocked(id) then return false end
    w.avatar,portrait=id,true
    return true
  end
  function w.face() return index(w.avatar) or 0 end
  function w.pack(q)
    local data=book.pack(q)
    if w.selected~='default' then
      data.order=start+(index(w.selected)-1)*block+assert(compact(data.order))
    end
    -- Four base-101 digits need 27 bits. The original discovery order,
    -- tutorials and read state keep their positions, including all five IDs.
    local code,face,target=0,w.face(),find(preferred)
    if target==find(1) then target=nil end
    for i=4,1,-1 do
      code=code*101+(i==face and target or w.heart(choices[i]))
    end
    if face==0 and target then face=target+3 end
    if code~=0 or owned~=0 or target then
      data.found=data.found|version|owned
      data.flags=data.flags|((code&0x1ffffff)<<5)
      data.order=data.order|(code&0x6000000)|(face<<27)
    end
    return data
  end
  function w.restore(q,data)
    if type(q)~='table' or type(q.seen)~='table' then return false end
    local d=decode(data)
    if not d or not book.restore(q,d.guide) then return false end
    owned=owned|d.owned
    if not restored and d.legacy and d.choice~='default' then
      -- Only the previously equipped, legitimately unlocked painting survives
      -- migration. An ordinary reaction no longer grants a new painting.
      local r=rules[d.choice]
      if book.seen[r[1]] or book.seen[r[2]] then owned=owned|(1<<(index(d.choice)-1)) end
    end
    for _,id in ipairs(choices) do
      if w.unlocked(id) then hearts[id]=0
      elseif not restored then w.add(id,d.amounts[id]) end
    end
    -- Preserve points earned while a read was in flight. A late reply to
    -- an older save may extend ownership but must never recredit spent points.
    if not restored then
      restored=true
      if not manual then preferred=index(d.favorite) or 1 end
      if not portrait and w.unlocked(d.avatar) then w.avatar=d.avatar end
      if not decided then
        if not w.unlocked(d.choice) then return true,'locked' end
        w.selected=d.choice
      end
    end
    return true
  end
  return w
end
return M
