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

function M.new(book)
  local w={selected='default',entries={
    {id='default',name='默认',title='经典四人',hint='一开始就能使用'},
    {id='nahida',name='纳西妲',title='书页生春',hint='发现绽放或激化'},
    {id='keqing',name='刻晴',title='灯海剑鸣',hint='发现超载或感电'},
    {id='columbina',name='哥伦比娅',title='月潮回响',hint='发现蒸发或冻结'},
    {id='ganyu',name='甘雨',title='云海初醒',hint='发现融化或超导'},
  }}
  -- A deliberate click (including default) wins over a late initial load.
  -- Subsequent acknowledgements can add progress but never change the choice.
  local decided=false
  function w.unlocked(id)
    if id=='default' then return true end
    local r=rules[id]
    return r~=nil and (book.seen[r[1]]==true or book.seen[r[2]]==true)
  end
  function w.choose(id)
    if not w.unlocked(id) then return false end
    w.selected,decided=id,true
    return true
  end
  function w.pack(q)
    local data=book.pack(q)
    if w.selected~='default' and w.unlocked(w.selected) then
      local n=compact(data.order)
      if n then
        for i,id in ipairs(choices) do
          if id==w.selected then data.order=start+(i-1)*block+n;break end
        end
      end
    end
    return data
  end
  function w.restore(q,data)
    if type(q)~='table' or type(q.seen)~='table' or type(data)~='table'
      or not valid(data.flags,31) or not valid(data.found,0x1fffffff)
      or not valid(data.read,0x1fffffff) or not valid(data.order,0x1ffffff) then return false end
    local order,choice=unpackOrder(data.order,data.found)
    if not order then return false end
    -- Do not mutate the transport's acknowledgement. It compares the original
    -- wire value against the next save to suppress redundant writes.
    if not book.restore(q,{flags=data.flags,found=data.found,read=data.read,order=order}) then return false end
    if not decided then
      decided=true
      -- A locked preference cannot grant a discovery or erase valid history.
      if not w.unlocked(choice) then return true,'locked' end
      w.selected=choice
    end
    return true
  end
  return w
end
return M
