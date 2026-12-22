-- One playlist per local session, independent of room stage and gameplay SFX.
-- The client schedules from catalog durations. An accepted signal is not an
-- audio completion event. Do not replay a successful send on each room frame.
local M={}
local pageSize=4

function M.new(tracks,send,pid,now,log)
  local p={tracks=tracks,current=1,page=1,pageSize=pageSize,status='waiting'}
  local n=#tracks
  p.pages=(n+pageSize-1)//pageSize
  local requested,started,nextTry,failures=1,nil,0,0
  local function transmit(index,reason)
    local track=tracks[index]
    if index~=0 and not track then return false end
    local id,ms=track and track.id or 0,track and track.ms or 0
    local seat=pid() or 0
    requested=index
    if seat<1 or seat>16 then
      p.status='waiting'
      return false
    end
    -- Same protected send boundary as the per-player discovery archive.
    -- A missing seat or rejected local send must not consume a song.
    local ok,sent=pcall(send,57,id,ms)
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
      started,p.current,p.status=now(),index,'playing'
    end
    if log then log(('music %s seat=%d id=%d ms=%d'):format(reason,seat,id,ms)) end
    return true
  end
  function p.tick()
    if requested~=nil then
      if now()>=nextTry and (pid() or 0)>0 then
        transmit(requested,failures>0 and 'retry' or 'start')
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
