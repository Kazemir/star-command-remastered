extends RefCounted

# CD route planner 0x20622. It walks straight to the goal, follows each wall
# on the way in both directions and keeps the side that returns to the line
# first. Cells are grid ids of the moving hull. The result can stop short of
# the goal, exactly where the CD ship stops.
const WALL_STEPS:=100 # 0x20ECA
const LINE_POINTS:=490 # 0x20585
const PATH_LIMIT:=499 # 0x20A57
const BENDS:=48 # 0x20938
const DIRS:Array[Vector2i]=[Vector2i(0,-1),Vector2i(1,-1),Vector2i(1,0),Vector2i(1,1),
	Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),Vector2i(-1,-1)]

var grid:AStarGrid2D
var span:Vector2i
# 0x211EC frees the hull cells at the goal while planning.
var opened:Dictionary[Vector2i,bool]={}
var runs:Array[Dictionary]=[]
# Points where the straight line enters and leaves an obstacle. CD stores
# their positions in the path as bytes, so long paths wrap at 256.
var before:Array[Vector2i]=[]
var before_at:Array[int]=[]
var after:Array[Vector2i]=[]
var after_at:Array[int]=[]
var exits:Dictionary[Vector2i,int]={}
var path:Array[Vector2i]=[]

func _init(map:AStarGrid2D,hull:Vector2i,free_at_goal:Array[Vector2i]=[]):
	grid=map
	span=hull
	for cell in free_at_goal: opened[cell]=true
	for i in 8: runs.append({})

func is_open(cell:Vector2i) -> bool:
	return grid.is_in_boundsv(cell) and (not grid.is_point_solid(cell) or opened.has(cell))

# 0x1381C: the hull lies over the goal tile.
func covers(cell:Vector2i,goal:Vector2i) -> bool:
	return goal.x>=cell.x and goal.x<cell.x+span.x and goal.y<=cell.y and goal.y>cell.y-span.y

# Every cell from start to where the ship stops. exact goes on until the
# anchor itself stands on the goal, for explicit landing slots.
func route(start:Vector2i,goal:Vector2i,exact:=false) -> Array[Vector2i]:
	return walk(start,goal,bends(start,goal),exact)

func walk(start:Vector2i,goal:Vector2i,corners:Array[Vector2i],exact:=false) -> Array[Vector2i]:
	var cells:Array[Vector2i]=[start]
	var cell:=start
	for bend in corners:
		while cell!=bend:
			if not exact and covers(cell,goal): return cells
			var next:Vector2i=cell+(bend-cell).sign()
			if not is_open(next): return cells
			cell=next
			cells.append(cell)
	return cells

func bends(start:Vector2i,goal:Vector2i) -> Array[Vector2i]:
	trace_line(start,goal)
	if before.is_empty(): return [goal]
	var k:=0
	while k<before.size():
		var walls:Array=follow_wall(k)
		if walls.is_empty():
			if k==0: return [before[0]]
			break
		var joined:int=walls[1]
		if not splice(k,joined,walls[0]): break
		k=joined+1
	return straighten(goal)

# 0x20349 records only the edges of obstacles, not every tile.
func trace_line(start:Vector2i,goal:Vector2i):
	path=[start]
	var cell:=start
	var blocked:=false
	while path.size()<=LINE_POINTS and not covers(cell,goal):
		var previous:=cell
		cell+=(goal-cell).sign()
		if (grid.is_in_boundsv(cell) and (not grid.is_point_solid(cell) or opened.has(cell)))==not blocked: continue
		if blocked:
			after.append(cell)
			after_at.append(path.size()&255)
			path.append(cell)
		else:
			before.append(previous)
			before_at.append(path.size()&255)
			path.append(previous)
		blocked=not blocked
	path.append(goal)
	if after.size()<before.size():
		after.append(goal)
		after_at.append((path.size()-1)&255)
	for i in after.size(): exits[after[i]]=i

# 0x20B27: two walkers, clockwise and counterclockwise. Returns the winning
# steps and the obstacle edge they reached, or nothing after 100 steps.
func follow_wall(k:int) -> Array:
	var target:=after[k]
	var cells:Array[Vector2i]=[before[k],before[k]]
	var turn:Array[int]=[-1,1]
	var facing:=DIRS.find((target-before[k]).sign())
	var dirs:Array[int]=[facing,facing]
	var steps:Array=[[],[]]
	for step in WALL_STEPS+1:
		# The last exit on this cell. Those before k are already behind.
		var left:int=exits.get(cells[0],-1)
		var right:int=exits.get(cells[1],-1)
		if maxi(left,right)>=k:
			return [steps[0],left] if left>right else [steps[1],right]
		# The hot loop of a group order, so is_open is written out here.
		for side in 2:
			var cell:=cells[side]
			var dir:=dirs[side]
			var spin:=turn[side]
			var next:Vector2i=cell+DIRS[dir]
			for i in 8:
				if grid.is_in_boundsv(next) and (not grid.is_point_solid(next) or opened.has(next)): break
				dir=(dir+spin)&7
				next=cell+DIRS[dir]
			var ahead:=cell+(target-cell).sign()
			if covers(ahead,target) and is_open(ahead): next=ahead
			else: dir=(dir-spin)&7
			cells[side]=next
			dirs[side]=dir
			steps[side].append(next)
	return []

# 0x209F8 replaces the obstacle with the walked wall.
func splice(k:int,joined:int,wall:Array) -> bool:
	var at:=before_at[k]
	var tail:=path.slice(after_at[joined])
	if at+wall.size()>PATH_LIMIT:
		path.resize(at)
		path.append_array(wall.slice(0,PATH_LIMIT-at))
		return false
	path.resize(at)
	path.append_array(wall)
	path.append_array(tail)
	var shift:=wall.size()-(after_at[joined]-at)
	for i in before.size():
		before_at[i]=(before_at[i]+shift)&255
		after_at[i]=(after_at[i]+shift)&255
	return true

# 0x20820..0x209D0: jump to the last visible point, up to 48 times.
func straighten(goal:Vector2i) -> Array[Vector2i]:
	var result:Array[Vector2i]=[path[0]]
	var last:=0
	while result.size()<=BENDS:
		var next:=path.size()-1
		while next>last and not visible(result[-1],path[next]): next-=1
		if next<=last: break
		last=next
		result.append(path[next])
	result.append(goal)
	return result

# 0x210FC walks diagonally until one axis matches, then straight.
func visible(from:Vector2i,to:Vector2i) -> bool:
	if not is_open(from): return false
	var size:=(to-from).abs()
	var diagonal:=mini(size.x,size.y)
	if diagonal:
		var dir:=DIRS.find((to-from).sign())
		if clear_run(from,dir)<diagonal: return false
		from+=DIRS[dir]*diagonal
	if from==to: return true
	return clear_run(from,DIRS.find((to-from).sign()))>=maxi(size.x,size.y)-diagonal

# Free cells ahead. One walk along a ray answers for every cell on it.
func clear_run(from:Vector2i,dir:int) -> int:
	var known:=runs[dir]
	if known.has(from): return known[from]
	var ray:Array[Vector2i]=[from]
	var cell:Vector2i=from+DIRS[dir]
	while grid.is_in_boundsv(cell) and (not grid.is_point_solid(cell) or opened.has(cell)) and not known.has(cell):
		ray.append(cell)
		cell+=DIRS[dir]
	var count:int=known[cell]+1 if known.has(cell) else 0
	for i in range(ray.size()-1,-1,-1):
		known[ray[i]]=count
		count+=1
	return known[from]
