-- Engine-side UI SFX only. No files are extracted and no music is played.
local ids={move=50884,back=50947,lit=50940,dim=50862,pair=50944,mark=50887,finish=50917}
return {new=function(engine)
  local warned=false
  return function(event)
    local id=assert(ids[event])
    local ok=pcall(function() engine.PlayAudio2D(id) end)
    if not ok and not warned then print('lantern cue unavailable '..event);warned=true end
  end
end}
