-- Evaluate a candidate using the game's own rules. A zero reward is still a completion.
-- Pass one fresh-board attempt per route. Return nil,nil for an unavailable route.
local M={}
function M.measure(routes,probe,maximum)
 local scores,high,low={},-math.huge,math.huge
 local seen={}
 for _,route in ipairs(routes)do
  assert(not seen[route],'duplicate route '..tostring(route))
  seen[route]=true
  local shown,earned=probe(route)
  assert(shown==earned,'preview differs from outcome on '..tostring(route))
  if earned~=nil then
   assert(type(earned)=='number' and earned>=0 and earned<=maximum,'invalid score')
   scores[route]=earned
   high=math.max(high,earned);low=math.min(low,earned)
  end
 end
 assert(high==maximum,'no maximum reward among the tested routes')
 assert(low<high,'every completion has the same reward')
 return scores
end
-- Only compare actions that work on BOTH boards. A new forced move is a different test.
function M.reversal(a,b)
 for i,x in pairs(a)do
  for j,y in pairs(a)do
   if x>y and b[i] and b[j] and b[i]<b[j] then return i,j end
  end
 end
 return nil
end
return M
