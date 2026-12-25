-- Timelines consume elapsed seconds. Only an authoritative objective can advance a lesson.
-- No engine, UI, frame counter or synthetic inputs. Draw independently of scene rebuilds.
local M={}
function M.span(t,delay,duration)
 assert(duration>0)
 return math.max(0,math.min(1,(t-delay)/duration))
end
function M.out(t) return 1-(1-t)^3 end
function M.smooth(t) return t*t*(3-2*t) end
function M.pop(t)
 local u=t-1
 return 1+2.18*u*u*u+1.18*u*u
end
function M.arc(t,x,y,X,Y,side)
 return x+(X-x)*t+4*t*(1-t)*side,y+(Y-y)*t
end
-- A recipe defines what to observe. It never marks success based on a key or timer.
function M.new(spec,game)
 assert(spec.life>0 and spec.release>=0 and spec.recover>0 and spec.rescue>spec.release)
 local initial=spec.read(game)
 assert(type(initial)=='number' and spec.goal>initial)
 local o={value=initial,idle=0,misses=0,age=0,clock=0,signals={},events=0}
 function o:deny()
  self.misses=self.misses+1;self.errorAt=self.clock
 end
 function o:attempt()
  self.idle=0
  self.errorAt=nil
 end
 -- The rules commit immediately. The visible count follows the arriving reward.
 function o:landed(delay)
  assert(delay>=0 and delay<=spec.life)
  for _,signal in ipairs(self.signals) do
   if self.clock-signal.when<delay then return signal.from end
  end
  return self.value
 end
 function o:observe(game,x,y)
  local nextValue=spec.read(game)
  assert(nextValue>=self.value and nextValue<=spec.goal,'reset lesson state when replacing the game')
  if nextValue==self.value then return false end
  self.events=self.events+1
  self.signals[#self.signals+1]={id=self.events,when=self.clock,from=self.value,to=nextValue,x=x,y=y}
  self.value,self.age,self.idle,self.errorAt=nextValue,0,0,nil
  self.complete=nextValue==spec.goal
  return true
 end
 function o:step(dt)
  assert(dt>=0)
  self.clock=self.clock+dt;self.age=self.age+dt;self.idle=self.idle+dt
  while self.signals[1] and self.clock-self.signals[1].when>=spec.life do table.remove(self.signals,1) end
 end
 function o:phase()
  if self.complete then return 'done' end
  if self.errorAt and self.clock-self.errorAt<spec.recover then return 'retry' end
  if self.events==0 then return 'show' end
  if self.age<spec.release then return 'confirm' end
  if self.idle<spec.rescue and self.errorAt==nil then return 'try' end
  return 'hint'
 end
 return o
end
return M
