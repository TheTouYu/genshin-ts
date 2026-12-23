-- Per-player playlist, independent of room stage and gameplay SFX.
-- The client schedules from catalog durations. An accepted signal is not an
-- audio completion event. Do not replay a successful send on each room frame.
local M={}
local pageSize=4
local themes={keqing=10167,ganyu=10186,columbina=10174,nahida=10170}
-- Stable archive slots, independent of playback order. Never renumber a slot.
-- Zero means no prior selection. Code 63 in the separate time field means stopped.
local slots={
  10161,10122,10006,10020,10017,10024,10027,10059,10064,10082,10107,10123,10151,
  10167,10156,10171,10174,10170,10178,10179,10186,10187,10198,10003,10002,10011,
  10013,10030,10032,10036,10045,10046,10071,10072,10074,10078,10079,10080,10083,
  10109,10121,10012,10147,10165,10172,10176,10191,10051,10094,10096,10098,10124,10081,
}
local slot={}
for i,id in ipairs(slots) do slot[id]=i end

-- Peel off the twelve music bits before running the original guide validator.
function M.split(data)
  for _,k in ipairs{'flags','found','read','order'} do
    local n=data[k]
    if type(n)~='number' or n%1~=0 or n<0 or n>0x7fffffff then return end
  end
  local guide={flags=data.flags&0x3fffffff,found=data.found&0x1ffff81f,
    read=data.read&0x1fffffff,order=data.order&0x3fffffff}
  local step=(data.found>>29)|((data.read>>29)<<2)|((data.flags>>30)<<4)|((data.order>>30)<<5)
  return guide,slots[(data.found>>5)&63],step
end

function M.join(data,id,step)
  local key=slot[id]
  if not key then return data end
  data.found=data.found|(key<<5)|((step&3)<<29)
  data.read=data.read|(((step>>2)&3)<<29)
  data.flags=data.flags|(((step>>4)&1)<<30)
  data.order=data.order|(((step>>5)&1)<<30)
  return data
end

function M.new(tracks,send,pid,now,log,archive)
  local p={tracks=tracks,current=1,page=1,pageSize=pageSize,status='waiting'}
  local n=#tracks
  p.pages=(n+pageSize-1)//pageSize
  local requested,started,nextTry,failures=1,nil,0,0
  local pendingStep,restored,manual,deadline=0,false,false,nil
  local byId={}
  for i,t in ipairs(tracks) do byId[t.id]=i end
  local function transmit(index,reason,step)
    local track=tracks[index]
    if index~=0 and not track then return false end
    local id,ms=track and track.id or 0,track and track.ms or 0
    local seat=pid() or 0
    requested,pendingStep=index,step or 0
    if seat<1 or seat>16 then
      p.status='waiting'
      return false
    end
    -- Same protected send boundary as the per-player discovery archive.
    -- A missing seat or rejected local send must not consume a song.
    local ok,sent=pcall(send,57,id,ms,pendingStep)
    if not ok or not sent then
      failures=failures+1
      nextTry=now()+math.min(8,2^math.min(failures-1,3))
      p.status='retry'
      if log and failures==1 then log('music send failed seat='..seat..' id='..id) end
      return false
    end
    requested,nextTry,failures=nil,0,0
    if index==0 then
      started,p.status=nil,'stopped'
    else
      started,p.current,p.status=now()-5*pendingStep,index,'playing'
    end
    if log then log(('music %s seat=%d id=%d ms=%d start=%d'):format(reason,seat,id,ms,pendingStep*5)) end
    return true
  end
  function p.restore(id,step)
    if restored then return end
    restored=true
    if manual then return end
    local i=byId[id]
    if i and step==63 then
      p.current=i
      return transmit(0,'restore-stop')
    end
    if i and step*5000<tracks[i].ms then
      return transmit(i,'restore',step)
    end
    if not started then transmit(1,'start') end
  end
  function p.pack(data)
    if p.status=='waiting' or p.status=='retry' then
      return M.join(data,tracks[requested==0 and p.current or requested].id,requested==0 and 63 or pendingStep)
    end
    local step=p.status=='stopped' and 63 or math.min(62,p.elapsed()//5)
    return M.join(data,tracks[p.current].id,step)
  end
  function p.theme(role)
    local i=byId[themes[role]]
    if not i or (p.status=='playing' and p.current==i) then return end
    manual=true
    return transmit(i,'theme')
  end
  function p.next()
    manual=true
    return transmit(p.current%n+1,'next')
  end
  function p.tick()
    if archive and not restored and not manual then
      if (pid() or 0)<1 then return end
      deadline=deadline or now()+5
      if now()<deadline then return end
    end
    if requested~=nil then
      if now()>=nextTry and (pid() or 0)>0 then
        transmit(requested,failures>0 and 'retry' or 'start',pendingStep)
      end
    elseif started and (now()-started)*1000>=tracks[p.current].ms then
      -- A large clock jump advances once. Never issue a burst of missed tracks.
      transmit(p.current%n+1,'auto')
    end
  end
  function p.elapsed()
    return started and math.max(0,math.floor(now()-started)) or 0
  end
  function p.stamp()
    return table.concat({p.status,p.current,p.page,p.elapsed()},'/')
  end
  local function focus(q,index)
    p.page=(index-1)//pageSize+1
    q.panelIndex=(index-1)%pageSize+1
    q.hover,q.pressed=nil,nil
  end
  function p.open(q)
    focus(q,p.current)
  end
  function p.action(q,k)
    if k=='dismiss' then
      q.panel,q.hover,q.pressed=nil,nil,nil
      return
    end
    if k=='musicPrevPage' or k=='musicNextPage' then
      local page=(p.page-1+(k=='musicNextPage' and 1 or -1))%p.pages
      focus(q,page*pageSize+1)
      return
    end
    local i,reason
    if k=='musicStop' then
      manual=true
      if p.status=='stopped' then i,reason=p.current,'resume'
      else return transmit(0,'stop') end
    elseif k=='musicNext' then
      i,reason=p.current%n+1,'next'
    else
      local row=tonumber(k:match('^music([1-4])$'))
      if not row then return end
      i,reason=(p.page-1)*pageSize+row,'select'
    end
    if not tracks[i] then return end
    manual=true
    focus(q,i)
    if reason=='select' and p.status=='playing' and i==p.current then return true end
    return transmit(i,reason)
  end
  function p.key(q,a,ok,action)
    local row=tonumber((q.hover or ''):match('^music([1-4])$')) or q.panelIndex
    if a=='back' or a=='help' then action('dismiss')
    elseif a=='right' then action('musicNext')
    elseif a=='hold' then action('musicStop')
    elseif ok then action('music'..row)
    elseif a=='rot' or a=='soft' or a=='down' then
      local i=(p.page-1)*pageSize+row
      focus(q,(i-1+(a=='rot' and -1 or 1))%n+1)
    end
  end
  return p
end

return M
