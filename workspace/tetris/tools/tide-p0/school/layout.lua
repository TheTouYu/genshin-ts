-- Optional level editor for an isolated lesson 2 session. * = stone with a star below it.
-- The first two rows define the puzzle. Exit by launching the normal study again.
return function(C,line)
 assert(type(line)=='string' and #line==10 and not line:find('[^.*w]'),'use exactly ten cells . * w')
 local water=assert(line:find('w'),'missing w')
 assert(not line:find('w',water+1),'expected one w')
 local stars,rocks={},{}
 local lo,hi=water,water
 for col=1,10 do
  local star=line:sub(col,col)=='*'
  if star then stars[#stars+1]={col,18};lo=math.min(lo,col);hi=math.max(hi,col) end
  rocks[col]=star and '#' or '.'
 end
 assert(#stars==2 and hi-lo<=3,'the opening horizontal piece must cover water and both stars')
 local d=C.list[2]
 d.rows={line:gsub('%*','#'),table.concat(rocks),d.rows[3],d.rows[4]}
 d.stars=stars
end
