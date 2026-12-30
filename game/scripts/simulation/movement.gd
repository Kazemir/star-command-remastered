extends "component.gd"

const Planner:=preload("planner.gd")

var regions := {}
var approach_cache:Dictionary[int,Vector2i]={}
var approach_goal:=Vector2i(-1,-1)
var pursuit_grids:Dictionary={}
var crowds:Dictionary={}
var nav:=AStarGrid2D.new()

func setup_grid():
	nav.region = Rect2i(Vector2i.ZERO, Sim.GRID)
	nav.cell_size = Vector2.ONE * Sim.CELL
	# A 46x46 ship spans two cells. Keep route endpoints on the same
	# lattice as the DOS spawn positions, including after teleportation.
	nav.offset = Vector2(23,0)
	nav.set_meta("span",Vector2i(2,2))
	# CD 0x210FC checks the landing footprint, including on diagonals.
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	for xy in sim.data.blocked: sim.terrain_solid[Vector2i(xy[0],xy[1])] = true

func rebuild_paths():
	# An anchor (x,y) uses columns x,x+1 and rows y-1,y. Leave the
	# terrain map unchanged so the minimap still shows the physical rocks.
	nav.fill_solid_region(nav.region,false)
	nav.fill_solid_region(Rect2i(0,0,Sim.GRID.x,1))
	nav.fill_solid_region(Rect2i(Sim.GRID.x-1,0,1,Sim.GRID.y))
	for c:Vector2i in sim.terrain_solid:
		nav.fill_solid_region(Rect2i(c.x-1,c.y,2,2).intersection(nav.region))
	for u in sim.units:
		if u.is_building or u.kind==Kind.PACK: mask_hull(nav,Sim.SHIP,u.bounds)
	regions.clear()
	approach_cache.clear()
	pursuit_grids.clear()
	crowds.clear()

# Alternate hulls occupy 1x1, 2x2 or 4x2 cells. Grid IDs are top left cells.
# CD 0xB1B4 lifts everything the player owns, stations included, while a
# computer ship plans. raid selects that view.
func pursuit_grid(size:Vector2,raid:=false) -> AStarGrid2D:
	var key:=[size,raid]
	if not pursuit_grids.has(key): pursuit_grids[key]=hull_grid(size,raid)
	return pursuit_grids[key]

func hull_grid(size:Vector2,raid:bool) -> AStarGrid2D:
	var span:=Vector2i(size/23)
	var grid:=AStarGrid2D.new()
	grid.set_meta("span",span)
	grid.region=Rect2i(Vector2i.ZERO,Sim.GRID-span+Vector2i.ONE)
	grid.offset=Vector2(size.x/2,(span.y-1)*Sim.CELL+23-size.y/2)
	grid.cell_size=nav.cell_size
	grid.diagonal_mode=nav.diagonal_mode
	grid.default_estimate_heuristic=nav.default_estimate_heuristic
	grid.update()
	for c:Vector2i in sim.terrain_solid:
		grid.fill_solid_region(Rect2i(c-span+Vector2i.ONE,span).intersection(grid.region))
	for u in sim.units:
		if raid and u.owner==0 and u.kind!=Kind.PACK: continue
		if u.is_building or u.kind==Kind.PACK: mask_hull(grid,size,u.bounds)
	return grid

# The hull grid with every parked ship on it. Many ships plan in one tick, so
# keep the marks between searches and move only those that changed. Cells are
# counted, because two hulls can block the same one.
class Crowd:
	var grid:AStarGrid2D
	var size:Vector2
	var raid:bool
	var current:=false
	var placed:Dictionary[Sim.Unit,Vector2]={}
	var counts:Dictionary[Vector2i,int]={}

	func _init(map:AStarGrid2D,hull:Vector2,raiding:bool):
		grid=map
		size=hull
		raid=raiding

	# A raider looks through the player's ships.
	func stands(v:Sim.Unit) -> bool:
		return not v.moving and v.is_ship and not (raid and v.owner==0)

	func sync(units:Array[Sim.Unit]):
		var standing:=0
		for v in units:
			refresh(v)
			if placed.has(v): standing+=1
		if placed.size()==standing: return
		for v:Sim.Unit in placed.keys():
			if not units.has(v): lift(v)

	func refresh(v:Sim.Unit):
		if not stands(v): lift(v)
		elif placed.get(v,Vector2.INF)!=v.pos:
			lift(v)
			placed[v]=v.pos
			shift(v,1)

	func lift(v:Sim.Unit):
		if not placed.has(v): return
		shift(v,-1)
		placed.erase(v)

	func shift(v:Sim.Unit,delta:int):
		var area:=Sim.Movement.footprint(grid,size,Rect2(placed[v]-v.frame.size/2,v.frame.size))
		for y in range(area.position.y,area.end.y):
			for x in range(area.position.x,area.end.x):
				var cell:=Vector2i(x,y)
				var count:int=counts.get(cell,0)
				if not count:
					# Terrain and buildings stay solid without a count.
					if delta<0 or grid.is_point_solid(cell): continue
					grid.set_point_solid(cell)
				if count+delta: counts[cell]=count+delta
				else:
					counts.erase(cell)
					grid.set_point_solid(cell,false)

# The map without u, the ship that plans. During a step only the ship on its
# turn changes, so one full pass per step is enough and move_ship does the rest.
func crowded_grid(u:Sim.Unit,size:Vector2,raid:bool) -> AStarGrid2D:
	var key:=[size,raid]
	if not crowds.has(key): crowds[key]=Crowd.new(hull_grid(size,raid),size,raid)
	var crowd:Crowd=crowds[key]
	if not crowd.current: crowd.sync(sim.units)
	crowd.current=stepping
	crowd.lift(u)
	return crowd.grid

# Enumerate only overlapping cells. Flush edges are legal, including
# the initial position of the mothership against the Terran base.
static func footprint(grid:AStarGrid2D,size:Vector2,rect:Rect2) -> Rect2i:
	var lo:=Vector2i(((rect.position-size/2-grid.offset)/Sim.CELL).floor())+Vector2i.ONE
	var hi:=Vector2i(((rect.end+size/2-grid.offset)/Sim.CELL).ceil())
	return Rect2i(lo,hi-lo).intersection(grid.region)

func mask_hull(grid:AStarGrid2D,size:Vector2,rect:Rect2,marked:Variant=null):
	var area:=footprint(grid,size,rect)
	for c_y in range(area.position.y,area.end.y):
		for c_x in range(area.position.x,area.end.x):
			var c:=Vector2i(c_x,c_y)
			if not grid.is_point_solid(c):
				grid.set_point_solid(c)
				if marked!=null: marked.append(c)

# Mark parked ships for one search. Always hand the result to unmask.
# ignore holds hulls that will move away.
func mask_parked(grid:AStarGrid2D,u:Sim.Unit,ignore:Dictionary={}) -> Array[Vector2i]:
	var marked:Array[Vector2i]=[]
	for other in sim.units:
		if other==u or not other.is_ship or other.moving or other in ignore: continue
		mask_hull(grid,u.frame.size,other.bounds,marked)
	return marked

static func unmask(grid:AStarGrid2D,marked:Array[Vector2i]):
	for cell in marked: grid.set_point_solid(cell,false)
	marked.clear()

# A player ship takes the CD route. The CD planner gives up on some long
# detours. There the hull grid's own search still finds the way.
static func grid_route(grid:AStarGrid2D,start:Vector2i,goal:Vector2i,partial:=false,via_bends:=false) -> PackedVector2Array:
	var path:=PackedVector2Array()
	var cell:=start
	while grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
		path.append(grid.get_point_position(cell))
		if cell==goal: return path
		cell+=(goal-cell).sign()
	if path.is_empty(): return path
	var cells:=Planner.new(grid,grid.get_meta("span")).route(start,goal,true)
	if cells[-1]==goal: return PackedVector2Array(cells.map(func(c): return grid.get_point_position(c)))
	if not via_bends: return grid.get_point_path(start,goal,partial)
	return attack_path(grid,grid.get_id_path(start,goal,partial))

static func line_clear(grid:AStarGrid2D,cell:Vector2i,goal:Vector2i) -> bool:
	while cell!=goal:
		cell+=(goal-cell).sign()
		if grid.is_point_solid(cell): return false
	return true

# Same answer as line_clear for each later cell, last one first. All lines
# from one cell start along eight rays, so each ray is walked only once.
static func farthest_visible(grid:AStarGrid2D,cells:Array[Vector2i],i:int) -> int:
	var origin:=cells[i]
	var clear_steps:Dictionary[Vector2i,int]={}
	for j in range(cells.size()-1,i+1,-1):
		var delta:=cells[j]-origin
		var size:=delta.abs()
		var diagonal:=mini(size.x,size.y)
		var steps:=diagonal if diagonal>0 else maxi(size.x,size.y)
		var dir:=delta.sign()
		if not clear_steps.has(dir):
			var count:=0
			var cell:=origin+dir
			while grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
				count+=1
				cell+=dir
			clear_steps[dir]=count
		if steps>clear_steps[dir]: continue
		if line_clear(grid,origin+dir*steps,cells[j]): return j
	return i+1

# CD 0x20622 supplies bends, not every tile. Walk diagonally toward the
# farthest visible point on the A* route, checking the same footprint grid.
static func attack_path(grid:AStarGrid2D,cells:Array[Vector2i]) -> PackedVector2Array:
	var result:=PackedVector2Array()
	if cells.is_empty(): return result
	result.append(grid.get_point_position(cells[0]))
	var i:=0
	while i<cells.size()-1:
		var j:=farthest_visible(grid,cells,i)
		var cell:=cells[i]
		while cell!=cells[j]:
			cell+=(cells[j]-cell).sign()
			result.append(grid.get_point_position(cell))
		i=j
	return result

# Orders and pursuit only set the goal. pilot plans on the ship's own turn,
# once the order delay (CD +0x168) has run out.
func head_for(u:Sim.Unit,point:Vector2,delay:=0):
	u.stop_after_step()
	u.convoy=false
	u.nav_goal=point
	u.uncharted=true
	u.attack_delay=delay

# Hull centre when the lower left tile of u stands on this one.
static func on_tile(u:Sim.Unit,tile:Vector2i) -> Vector2:
	return Vector2(tile)*Sim.CELL+Vector2(u.frame.size.x/2,23-u.frame.size.y/2)

func pursue(u:Sim.Unit,point:Vector2):
	if u.moving: return
	if u.owner!=0:
		u.nav_goal=point
		u.uncharted=true
		return
	var origin:=u.committed_pos
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((origin-grid.offset)/Sim.CELL).round())
	var goal:=Vector2i(((point-grid.offset)/Sim.CELL).round()).clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	var marked:=mask_parked(grid,u)
	if grid.is_in_boundsv(start) and not grid.is_point_solid(start):
		u.course=grid_route(grid,start,goal,true,true)
		if u.course.size()>0 and u.pos.is_equal_approx(u.course[0]): u.course.remove_at(0)
	unmask(grid,marked)

# Hull centre when the lower-left tile of u stands on the anchor of v.
static func anchor_point(u:Sim.Unit,v:Sim.Unit) -> Vector2:
	return v.committed_pos+Vector2(u.frame.size.x-v.frame.size.x,v.frame.size.y-u.frame.size.y)/2

# CD +0x3C: the lower left tile of the hull at its destination.
func goal_tile(u:Sim.Unit) -> Vector2i:
	var point:=u.committed_pos if u.course.is_empty() and not u.nav_goal.is_finite() else u.destination
	return Vector2i(((point+Vector2(-u.frame.size.x,u.frame.size.y)/2)/Sim.CELL).floor())

# 0x211EC empties the goal footprint for one search. Only hull positions
# that overlap it can change. tiles is the same map for a single cell.
func open_at_goal(grid:AStarGrid2D,tiles:AStarGrid2D,span:Vector2i,goal:Vector2i) -> Array[Vector2i]:
	var opened:Array[Vector2i]=[]
	var area:=Rect2i(goal,span)
	for x in range(goal.x-span.x+1,goal.x+span.x):
		for y in range(goal.y-span.y+1,goal.y+span.y):
			var cell:=Vector2i(x,y)
			if not grid.is_in_boundsv(cell) or not grid.is_point_solid(cell): continue
			var clear:=true
			for i in span.x*span.y:
				var tile:=cell+Vector2i(i%span.x,floori(i/float(span.x)))
				if not area.has_point(tile) and tiles.is_point_solid(tile):
					clear=false
					break
			if clear: opened.append(cell)
	return opened

# 0xB0F4..0xB241. The route may stop at a wall or lead into a station.
# pilot tests every step against the real map.
func chart(u:Sim.Unit):
	var raid:=u.owner>1
	var grid:=crowded_grid(u,u.frame.size,raid)
	var tiles:=crowded_grid(u,Vector2(23,23),raid)
	var span:=Vector2i(u.frame.size/23)
	var start:=grid_cell(grid,u.committed_pos)
	var goal:=grid_cell(grid,u.nav_goal)
	var opened:=open_at_goal(grid,tiles,span,goal)
	var planner:=Planner.new(grid,span,opened)
	var corners:=planner.bends(start,goal)
	var stop:Vector2i=planner.walk(start,goal,corners)[-1] if u.owner==0 else goal
	var around:Array[Vector2i]=[]
	if not planner.covers(stop,goal) and not can_fire_from(u,grid.get_point_position(stop)):
		# A player ship does not give up where the CD planner does.
		for cell in opened: grid.set_point_solid(cell,false)
		var cells:=grid.get_id_path(start,goal.clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE),true)
		for cell in opened: grid.set_point_solid(cell)
		if cells.size()>1: around=cells
	if not around.is_empty() and not settled(u,pursuit_grid(u.frame.size,raid),start,goal): corners=around
	u.uncharted=false
	u.bends.assign(corners.map(func(cell): return grid.get_point_position(cell)))
	draw_course(u)

# A ship already rests on the goal and nothing but ships is in the way.
func settled(u:Sim.Unit,grid:AStarGrid2D,start:Vector2i,goal:Vector2i) -> bool:
	var tile:=(Vector2(goal)+Vector2(0.5,u.frame.size.y/23-0.5))*Sim.CELL
	if not sim.units.any(func(v): return v!=u and v.is_ship and not v.moving and v.bounds.has_point(tile)): return false
	var planner:=Planner.new(grid,Vector2i(u.frame.size/23))
	return planner.covers(planner.route(start,goal)[-1],goal)

# The anchor of a large station lies inside its hull. The CD route then ends
# at the wall, which is close enough to shoot.
func can_fire_from(u:Sim.Unit,point:Vector2) -> bool:
	var target:Sim.Unit=sim.battle.pursuit.get(u) if sim.battle else null
	if not target: return false
	var pos:=u.pos
	u.pos=point
	var close:=sim.battle.in_range(u,target)
	u.pos=pos
	return close

# Keep the whole intended path for reservations, saves and the interface.
func draw_course(u:Sim.Unit):
	var origin:=u.committed_pos
	u.course=PackedVector2Array([origin] if u.moving else [])
	for bend in u.bends:
		while not origin.is_equal_approx(bend):
			origin+=(bend-origin).sign()*Sim.CELL
			u.course.append(origin)

# 0xB115..0xB6B1: take the next bend, then try ahead, clockwise and
# counterclockwise. An immediate return to the previous cell is illegal.
# A route around an obstacle starts with the ship's own cell, so the tick
# that plans it does not move the ship. A straight route starts at once.
func pilot(u:Sim.Unit) -> bool:
	var grid:=pursuit_grid(u.frame.size)
	var span:=Vector2i(u.frame.size/23)
	var start:=grid_cell(grid,u.pos)
	var goal:=grid_cell(grid,u.nav_goal)
	# The goal tile is the lower-left one of the target hull.
	if start==goal or (Rect2i(start,span).has_point(goal+Vector2i(0,span.y-1)) and not sim.exact_arrival(u,sim.cell_at(u.nav_goal))):
		u.stop_after_step()
		return false
	# Waiting for the order delay counts as a blocked tick, so the retry
	# after 15 of them can plan before the timer does.
	if u.uncharted:
		if u.attack_delay==0: chart(u)
	elif u.bends.size()>1 and u.pos.is_equal_approx(u.bends[0]): u.bends.remove_at(0)
	var dir:=-1
	if not u.bends.is_empty(): dir=DIRECTIONS.find(Vector2i((u.bends[0]-u.pos).sign()))
	if dir>=0:
		# 0xB332: a droid next to the bend only tries that tile.
		var close:=u.frame.size.x==23 and u.pos.distance_squared_to(u.bends[0])<=2*Sim.CELL*Sim.CELL
		for turn in [0] if close else [0,1,-1]:
			var next:=start+Vector2i(DIRECTIONS[posmod(dir+turn,8)])
			if not grid.is_in_boundsv(next) or grid.is_point_solid(next): continue
			var point:=grid.get_point_position(next)
			if point==u.previous_cell or step_blocker(u,point): continue
			if u.course.is_empty() or not u.course[0].is_equal_approx(point):
				u.course=PackedVector2Array([point])
				u.moving=true
				draw_course(u)
			return true
	if blocked_step(u)==Sim.Unit.Wait.RETRY:
		if u.academy_target: retry_academy(u,Vector2i((u.academy_target.hull_anchor()/Sim.CELL).floor()))
		# 0xBABD plans within the blocked tick, so the next one moves on.
		chart(u)
	return false

const DIRECTIONS:=[Vector2i.UP,Vector2i(1,-1),Vector2i.RIGHT,Vector2i(1,1),
	Vector2i.DOWN,Vector2i(-1,1),Vector2i.LEFT,Vector2i(-1,-1)]

func region_for(start:Vector2i) -> int:
	# Cache the flood fill so a group can choose reachable slots by a wall.
	if not nav.is_in_boundsv(start) or nav.is_point_solid(start): return -1
	if start in regions: return regions[start]
	var id := regions.size()
	var queue:Array[Vector2i]=[start]
	regions[start]=id
	while not queue.is_empty():
		var c:Vector2i=queue.pop_back()
		for dir:Vector2i in DIRECTIONS:
			var n:=c+dir
			if n in regions or not nav.is_in_boundsv(n) or nav.is_point_solid(n): continue
			regions[n]=id
			queue.append(n)
	return id

# When a wall cuts the map in two, aim for its reachable side. Cache
# only the last click. Different groups can be on opposite sides, and
# the per-order landing plan must still reserve a slot for each hull.
func reachable_edge(goal:Vector2i,region:int) -> Vector2i:
	if approach_goal!=goal:
		approach_goal=goal
		approach_cache.clear()
	if approach_cache.has(region): return approach_cache[region]
	var best:=Vector2i(-1,-1)
	var score:=Sim.GRID.length_squared()+1
	for cell:Vector2i in regions:
		if regions[cell]!=region: continue
		var distance:=goal.distance_squared_to(cell)
		if distance<score:
			score=distance
			best=cell
	approach_cache[region]=best
	return best

# Reservations belong to one order. Standard ships land on nav cells,
# while droids and carriers still need exact rectangles on their own grids.
class LandingPlan:
	var overflow:Dictionary={}
	var members:Dictionary={}
	var areas:Array[Rect2]=[]
	var blocked:=PackedByteArray()
	var grid:AStarGrid2D

	func _init(nav:AStarGrid2D,indexed:bool):
		grid=nav
		if indexed:
			blocked.resize(Sim.GRID.x*Sim.GRID.y)
			blocked.fill(0)

	func reserve(area:Rect2):
		areas.append(area)
		if blocked.is_empty(): return
		var cells:=Sim.Movement.footprint(grid,Sim.SHIP,area)
		for y in range(cells.position.y,cells.end.y):
			for x in range(cells.position.x,cells.end.x):
				blocked[y*Sim.GRID.x+x]=1

	func available(cell:Vector2i) -> bool:
		if not blocked.is_empty(): return blocked[cell.y*Sim.GRID.x+cell.x]==0
		var ship:=Rect2(grid.get_point_position(cell)-Sim.SHIP/2,Sim.SHIP)
		for area in areas:
			if ship.intersects(area): return false
		return true

func nearest_free(cell:Vector2i, plan:LandingPlan, region:int) -> Vector2i:
	var best := Vector2i(-1,-1)
	var score := INF
	var reach:=5
	for y in range(cell.y-reach,cell.y+reach+1):
		for x in range(cell.x-reach,cell.x+reach+1):
			var c := Vector2i(x,y)
			if region<0 or regions.get(c,-1)!=region: continue
			var d := cell.distance_squared_to(c)
			if d >= score: continue
			if plan.available(c):
				best = c
				score = d
	return best

# Keep the original close formation. When it fills up, walk the perimeter
# of each larger square once per order, sharing the cursor across the fleet.
class OverflowSlots:
	var radius:=6
	var offset:=0

	func next_cell(center:Vector2i) -> Vector2i:
		var side:=radius*2
		var point:=center-Vector2i(radius,radius)
		if offset<side: point.x+=offset
		elif offset<side*2: point+=Vector2i(side,offset-side)
		elif offset<side*3: point+=Vector2i(side*3-offset,side)
		else: point.y+=side*4-offset
		offset+=1
		if offset==side*4:
			radius+=1
			offset=0
		return point

func overflow_cell(goal:Vector2i,plan:LandingPlan,region:int,slots:OverflowSlots) -> Vector2i:
	while slots.radius<maxi(Sim.GRID.x,Sim.GRID.y):
		var c:=slots.next_cell(goal)
		if regions.get(c,-1)!=region: continue
		if plan.available(c): return c
	return Vector2i(-1,-1)

enum Route { TRAVEL, CLICK, CONVOY, ATTACK }

# A valid move click cancels combat even if every ship must stay put.
func move_order(ships:Array,point:Vector2,convoy:bool,destinations:Dictionary) -> bool:
	if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point): return false
	for u in ships:
		u.previous_cell=Vector2.INF
		if convoy: sim.battle.disengage(u)
		else: sim.battle.forget(u)
	if convoy or not destinations.is_empty():
		route(ships,point,destinations,Route.CONVOY if convoy else Route.CLICK)
	else:
		# CD 0x173BC: everyone heads for the clicked tile after 1..4 ticks.
		# Ships that find it taken settle around it.
		var tile:=Vector2i((point/Sim.CELL).floor())
		if sim.sector_id and sim.mother in ships: tile=tile.clamp(Vector2i(0,1),Sim.GRID-Vector2i(2,1))
		for u:Sim.Unit in ships: head_for(u,on_tile(u,tile),1+sim.battle.order_rng.randi()%4)
	sim.pulse.emit(point,Color("65ffe1"))
	return true

# CD 0x17785: a Shift attack heads straight for the target's own tile at once.
# It plans a route only after 15 blocked ticks.
func close_in(u:Sim.Unit,target:Sim.Unit):
	head_for(u,anchor_point(u,target))
	u.uncharted=false
	u.bends.assign([u.nav_goal])
	draw_course(u)

# CD 0x1381C checks whether the clicked tile lies anywhere under the
# reserved hull. Explicit formation slots already describe exact centres.
func trim_at_click(path:PackedVector2Array,size:Vector2,point:Vector2,plan:LandingPlan):
	var tile:=((point/Sim.CELL).floor()+Vector2.ONE*0.5)*Sim.CELL
	for i in path.size():
		if not Rect2(path[i]-size/2,size).has_point(tile): continue
		if size==Sim.SHIP and not plan.available(sim.cell_at(path[i])): continue
		path.resize(i+1)
		return

# CD 0xB332/0xB4E7: an adjacent droid only tries the clicked tile.
# A partial A* route can otherwise slide sideways along a reserved hull.
func trim_droid_approach(u:Sim.Unit,path:PackedVector2Array,goal:Vector2):
	const ADJACENT_SQUARED:=2*Sim.CELL*Sim.CELL
	if not u.moving and u.pos.distance_squared_to(goal)<=ADJACENT_SQUARED:
		path.clear()
		return
	for i in path.size():
		if path[i].distance_squared_to(goal)<=ADJACENT_SQUARED:
			path.resize(i+1)
			return

# When the lead hull seals a narrow lane, the closest free slot on
# the far side of the wall can be an entire detour away.
func narrow_lane(center:Vector2,half:Vector2,side:Vector2) -> bool:
	var offset:=side*(half+Vector2.ONE*12)
	for probe:Vector2 in [center+offset,center-offset]:
		if Vector2i((probe/Sim.CELL).floor()) not in sim.terrain_solid: return false
	return true

func lane_slots(leader:Sim.Unit,path:PackedVector2Array,group:Array) -> Dictionary:
	var delta:=path[-1]-leader.committed_pos
	if delta==Vector2.ZERO or (delta.x!=0 and delta.y!=0): return {}
	var axis:=delta.normalized()
	var side:=axis.orthogonal()
	var half:=leader.frame.size/2
	var inside:=narrow_lane(path[-1],half,side)
	if not inside and not narrow_lane(leader.committed_pos,half,side): return {}
	var result:={}
	var rear:=path[-1]-axis*Vector2((half/Sim.CELL).round())*Sim.CELL
	for u in group:
		var relative:Vector2=u.committed_pos-leader.committed_pos
		if relative.dot(axis)>=0: continue
		if absf(relative.dot(side))+absf(side.dot(u.frame.size/2))>absf(side.dot(half))+1: continue
		if inside:
			result[u]=u.committed_pos+delta
		elif u.frame.size==Sim.SHIP:
			# Droids can fan out at the exit. Queue full-sized ships behind the carrier.
			result[u]=rear-axis*Sim.CELL
			rear-=axis*Sim.CELL*2
	return result

func landing_cell(plan:LandingPlan,start:Vector2i,slot:Vector2i,goal:Vector2i) -> Vector2i:
	var region:=region_for(start)
	if region<0: return Vector2i(-1,-1)
	if slot!=goal or not plan.overflow.has(region):
		var cell:=nearest_free(slot,plan,region)
		if cell.x!=-1: return cell
	var center:=goal if regions.get(goal,-1)==region else reachable_edge(goal,region)
	if not plan.overflow.has(region):
		if center!=goal or slot!=goal:
			var cell:=nearest_free(center,plan,region)
			if cell.x!=-1: return cell
		plan.overflow[region]=OverflowSlots.new()
	return overflow_cell(center,plan,region,plan.overflow[region])

# Clicking a tile under a wide hull should not add a diagonal step.
func hull_click(u:Sim.Unit,point:Vector2) -> Vector2:
	var tile:=(point/Sim.CELL).floor()*Sim.CELL
	if u.frame.size.x==23: return tile+u.frame.size/2
	if u.frame.size.x>Sim.SHIP.x:
		tile+=Vector2.ONE*Sim.CELL/2
		for axis in 2:
			if absf(tile[axis]-u.committed_pos[axis])<u.frame.size[axis]/2:
				point[axis]=u.committed_pos[axis]
	return point

func route(group_units:Array,point:Vector2,destinations:Dictionary={},mode:=Route.TRAVEL) -> bool:
	if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point): return false
	var plan:=LandingPlan.new(nav,group_units.size()>=INDEX_THRESHOLD)
	for u in group_units: plan.members[u]=true
	for v in sim.units:
		if v in plan.members: continue
		var dest:=v.pos if v.course.is_empty() else v.course[-1]
		plan.reserve(Rect2(dest-v.frame.size*0.5,v.frame.size))
	var goal:=sim.cell_at(point)
	if sim.sector_id and sim.mother in group_units:
		goal=goal.clamp(Vector2i(0,1),Sim.GRID-Vector2i(2,1))
	goal=goal.clamp(Vector2i.ZERO,Sim.GRID-Vector2i.ONE)
	# The nearest hull takes the lead. Shift followers stop two cells apart.
	var line:=PackedVector2Array()
	var sent:=0
	var group_order:=group_units.duplicate()
	group_order.sort_custom(func(a,b): return a.pos.distance_squared_to(point)<b.pos.distance_squared_to(point))
	for u:Sim.Unit in group_order:
		var click:=mode in [Route.CLICK,Route.CONVOY] and not destinations.has(u)
		var path:PackedVector2Array
		var landing:Vector2
		if u.frame.size!=Sim.SHIP:
			var goal_pos:Vector2=hull_click(u,point) if click else destinations.get(u,point)
			path=hull_path(u,goal_pos,plan.areas,true,plan.members)
			if path.is_empty():
				u.stop_after_step()
				plan.reserve(u.reserved)
				continue
			if click: trim_at_click(path,u.frame.size,point,plan)
			if click and sent==0 and destinations.is_empty() and u.frame.size.x>Sim.SHIP.x:
				destinations=lane_slots(u,path,group_order)
			if click and u.frame.size.x==23 and sent>0 and path[-1]!=goal_pos:
				trim_droid_approach(u,path,goal_pos)
			landing=u.pos if path.is_empty() else path[-1]
		else:
			var start:=sim.cell_at(u.committed_pos)
			var slot:=sim.cell_at(destinations[u]) if destinations.has(u) else goal
			if mode==Route.CONVOY and line.size()>sent*2:
				slot=sim.cell_at(line[-1-sent*2])
			var cell:=landing_cell(plan,start,slot,goal)
			if cell.x==-1:
				u.stop_after_step()
				plan.reserve(u.reserved)
				continue
			path=grid_route(nav,start,cell,false,mode==Route.ATTACK)
			if path.is_empty(): continue
			if click and sent==0 and not sim.exact_arrival(u,cell):
				trim_at_click(path,u.frame.size,point,plan)
				cell=sim.cell_at(path[-1])
			if sent==0 and mode==Route.CONVOY: line=path.duplicate()
			landing=nav.get_point_position(cell)
			# A mid-step order must retain the reserved segment.
			if not u.moving and u.pos.is_equal_approx(path[0]): path.remove_at(0)
		plan.reserve(Rect2(landing-u.frame.size/2,u.frame.size))
		u.forget_goal()
		u.course=path
		u.convoy=mode==Route.CONVOY
		u.waiting=0
		u.previous_cell=Vector2.INF
		sent+=1
	return sent>0

func hull_path(u:Sim.Unit,goal:Vector2,taken:Array[Rect2],partial:=true,members:Dictionary={}) -> PackedVector2Array:
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.committed_pos-grid.offset)/Sim.CELL).round())
	var target:=grid_cell(grid,goal)
	if partial: target=target.clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	# A group member can vacate its starting cell on the very first tick.
	# Its destination stays reserved in taken. step_blocker checks each landing.
	var marked:=mask_parked(grid,u,members)
	for area in taken: mask_hull(grid,u.frame.size,area,marked)
	var path:=PackedVector2Array()
	if grid.is_in_boundsv(start) and grid.is_in_boundsv(target) and not grid.is_point_solid(start):
		path=grid_route(grid,start,target,partial)
		if not u.moving and not path.is_empty() and u.pos.is_equal_approx(path[0]): path.remove_at(0)
	unmask(grid,marked)
	return path

# Only standard hull detours touch nav during step_units. Alternate hulls
# and pursuit use separate grids. Count overlaps so removing the caller
# cannot clear terrain or a neighbour's cells.
var parked:Dictionary[Vector2i,int]={}
var overlay_active:=false

func mark_parked(bounds:Rect2,delta:int):
	var area:=footprint(nav,Sim.SHIP,bounds)
	for y in range(area.position.y,area.end.y):
		for x in range(area.position.x,area.end.x):
			var cell:=Vector2i(x,y)
			var count:int=parked.get(cell,0)
			if not count:
				if delta<0 or nav.is_point_solid(cell): continue
				nav.set_point_solid(cell)
			if count+delta==0:
				parked.erase(cell)
				nav.set_point_solid(cell,false)
			else:
				parked[cell]=count+delta

func clear_overlay():
	if not overlay_active: return
	for cell in parked: nav.set_point_solid(cell,false)
	parked.clear()
	overlay_active=false

# CD 0x20622 routes oncoming Explorers to their respective right.
# AStar can choose the same side for both. Reflect just the first bend
# if it is equally short and clear on the current hull occupancy grid.
func passing_path(path:PackedVector2Array,blocker:Sim.Unit) -> PackedVector2Array:
	if path.size()<3 or blocker.course.is_empty() or blocker.moving: return path
	var origin:=path[0]
	var forward:=(path[-1]-origin).sign()
	if forward.length_squared()!=1 or (blocker.pos-origin).sign()!=forward: return path
	if (blocker.course[-1]-blocker.pos).sign()!=-forward: return path
	var right:=Vector2(-forward.y,forward.x)
	if (path[1]-origin).dot(right)>=0: return path
	var alternate:=path.duplicate()
	for i in range(1,path.size()):
		var offset:=(path[i]-origin).dot(right)
		if offset==0: break
		alternate[i]-=2*offset*right
		var cell:=sim.cell_at(alternate[i])
		if not nav.is_in_boundsv(cell) or nav.is_point_solid(cell): return path
	return alternate

func detour_path(u:Sim.Unit,blocker:Sim.Unit=null) -> PackedVector2Array:
	if not overlay_active:
		for other in sim.units:
			if other.is_ship and not other.moving: mark_parked(other.bounds,1)
		overlay_active=true
	var start:=sim.cell_at(u.pos)
	var goal:=sim.cell_at(u.course[-1])
	if u.is_ship: mark_parked(u.bounds,-1)
	var path:=PackedVector2Array()
	if not nav.is_point_solid(start) and not nav.is_point_solid(goal):
		path=grid_route(nav,start,goal)
		if blocker: path=passing_path(path,blocker)
	if u.is_ship: mark_parked(u.bounds,1)
	if not stepping: clear_overlay()
	return path

func detour(u:Sim.Unit, blocker:Sim.Unit):
	if u.frame.size!=Sim.SHIP:
		# A partial detour can stop across another group member's destination.
		var alternate:=hull_path(u,u.course[-1],[],false)
		if not alternate.is_empty(): u.course=alternate
		return
	var path:=detour_path(u,blocker)
	var yield_path:=PackedVector2Array()
	if path.is_empty() and blocker.owner==u.owner and blocker.mobile and blocker!=sim.mother and blocker.frame.size==Sim.SHIP and blocker.course.is_empty() and not blocker.nav_goal.is_finite():
		# A parked scout may seal the entire channel. Give it a reachable
		# berth outside the incoming ship's route, without pushing it through walls.
		var candidates:Array[Sim.Unit]=[blocker]
		for v in sim.explorers:
			if v!=blocker and v!=u and v.course.is_empty() and v.pos.distance_to(blocker.pos)<130:
				candidates.append(v)
		# Yield searches use committed cells instead of parked hulls.
		clear_overlay()
		var marked:Array[Vector2i]=[]
		for scout in candidates:
			unmask(nav,marked)
			for other in sim.units:
				if other!=scout and other.navigating: mask_hull(nav,Sim.SHIP,other.reserved,marked)
			yield_path=side_path(scout,u)
			if yield_path.size()>1:
				blocker=scout
				break
		unmask(nav,marked)
	if path.size()>1:
		if u.pos.is_equal_approx(path[0]): path.remove_at(0)
		u.course=path
	elif yield_path.size()>1:
		yield_path.remove_at(0)
		blocker.course=yield_path
		blocker.moving=false
		blocker.convoy=false

func side_path(scout:Sim.Unit,leader:Sim.Unit) -> PackedVector2Array:
	var start:=sim.cell_at(scout.pos)
	var best:=PackedVector2Array()
	for radius in range(1,7):
		for x in range(-radius,radius+1):
			for y in range(-radius,radius+1):
				if maxi(absi(x),absi(y))!=radius: continue
				var c:=start+Vector2i(x,y)
				if not nav.is_in_boundsv(c) or nav.is_point_solid(c): continue
				var berth:=Rect2(nav.get_point_position(c)-Sim.SHIP/2,Sim.SHIP)
				var clear:=true
				var prev:=leader.bounds
				for pt in leader.course:
					var next:=Rect2(pt-Sim.SHIP/2,Sim.SHIP)
					if prev.merge(next).intersects(berth):
						clear=false
						break
					prev=next
				if not clear: continue
				var route:=nav.get_point_path(start,c)
				if route.size()>1 and route.size()<=radius+3 and (best.is_empty() or route.size()<best.size()):
					best=route
		if not best.is_empty(): break
	return best

# Build the index only on the first collision query of a busy tick.
# Slots are stable until combat starts. An old bucket entry cannot cause
# a false hit because we always test the current reservation.
const BUCKET:=96.0
const INDEX_THRESHOLD:=32
var stepping:=false
var buckets:Dictionary[Vector2i,Array]={}
var reservations:Array[Rect2]=[]

func begin_step():
	stepping=true
	for crowd:Crowd in crowds.values(): crowd.current=false

func end_step():
	stepping=false
	for crowd:Crowd in crowds.values(): crowd.current=false
	clear_overlay()
	buckets.clear()
	reservations.clear()

func index_ship(slot:int,box:Rect2):
	if reservations[slot]==box: return
	reservations[slot]=box
	var lo:=Vector2i((box.position/BUCKET).floor())
	var hi:=Vector2i((box.end/BUCKET).floor())
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var key:=Vector2i(x,y)
			if not buckets.has(key): buckets[key]=[]
			buckets[key].append(slot)

func step_blocker(u:Sim.Unit,point:Vector2) -> Sim.Unit:
	var landing:=Rect2(point-u.frame.size/2,u.frame.size)
	var fleet:=sim.units
	if not stepping or fleet.size()<INDEX_THRESHOLD:
		for other in fleet:
			if other!=u and other.is_ship and landing.intersects(other.reserved): return other
		return null
	if reservations.is_empty():
		reservations.resize(fleet.size())
		for i in fleet.size():
			if fleet[i].is_ship: index_ship(i,fleet[i].reserved)
	var lo:=Vector2i((landing.position/BUCKET).floor())
	var hi:=Vector2i((landing.end/BUCKET).floor())
	var first:=fleet.size()
	for x in range(lo.x,hi.x+1):
		for y in range(lo.y,hi.y+1):
			var key:=Vector2i(x,y)
			if not buckets.has(key): continue
			for i:int in buckets[key]:
				if i<first and fleet[i]!=u and landing.intersects(reservations[i]): first=i
	return fleet[first] if first<fleet.size() else null

func sidestep(u:Sim.Unit) -> bool:
	# CD 0xB332 and 0xBEBB try straight, clockwise, counterclockwise.
	# Droids on their final step try only the assigned cell.
	if u.course.size()<2 and u.frame.size.x==23: return false
	var direction:=DIRECTIONS.find(Vector2i((u.course[0]-u.pos).sign()))
	if direction<0: return false
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/Sim.CELL).round())
	var goal:=Vector2i(((u.course[-1]-grid.offset)/Sim.CELL).round())
	if not grid.is_in_boundsv(goal) or grid.is_point_solid(goal): return false
	for turn in [1,-1]:
		var next:=start+Vector2i(DIRECTIONS[posmod(direction+turn,8)])
		if not grid.is_in_boundsv(next) or grid.is_point_solid(next): continue
		var point:=grid.get_point_position(next)
		if point==u.previous_cell or step_blocker(u,point): continue
		if u.owner==0 and sim.battle and sim.battle.pursuit.has(u) and not u.close_attack:
			# Retain a bend during a sidestep. On straight segments
			# rejoin the old line at the next reachable point.
			var bend:=u.course.size()>1 and u.course[0]-u.pos!=u.course[1]-u.course[0]
			if u.course[0]==u.previous_cell or bend:
				u.course.insert(0,point)
				return true
			if u.course.size()>1 and (u.course[1]-point).abs().x<=Sim.CELL and (u.course[1]-point).abs().y<=Sim.CELL:
				u.course[0]=point
				return true
			var cells:Array[Vector2i]=[next]
			for pt in u.course: cells.append(grid_cell(grid,pt))
			u.course=attack_path(grid,cells)
			return true
		var path:=grid_route(grid,next,goal)
		if path.is_empty() or path.size()>u.course.size()+1: continue
		u.course=path
		return true
	return false

# CD 0x174FE walks 17 entries clockwise. The two middle entries on
# the east side intentionally refer to the same tile.
const PERIMETER:=[Vector2i(-1,0),Vector2i(-1,-1),Vector2i(-1,-2),Vector2i(-1,-3),
	Vector2i(-1,-4),Vector2i(0,-4),Vector2i(1,-4),Vector2i(2,-4),Vector2i(2,-3),
	Vector2i(2,-2),Vector2i(2,-2),Vector2i(2,-1),Vector2i(2,0),Vector2i(2,1),
	Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1)]

func perimeter_goal(base:Vector2i,first:int,ignore:Array=[]) -> Vector2i:
	var goal:=base
	# Both 0x174FE and 0xB79B test a single tile, not the whole hull.
	for i in PERIMETER.size():
		goal=base+PERIMETER[(first+i)%PERIMETER.size()]
		if nav.is_in_boundsv(goal) and not sim.occupied(Rect2(Vector2(goal)*Sim.CELL,Vector2.ONE*23),ignore): break
	return goal

# 0x174B3: every attacker gets the same goal, the target's own anchor or,
# for a tall station, a random free tile around it.
func attack_goal(u:Sim.Unit,target:Sim.Unit,rng:RandomNumberGenerator) -> Vector2:
	if not target.is_building or target.frame.size!=Vector2(46,92): return anchor_point(u,target)
	var base:=Vector2i(((target.hull_anchor()-Vector2(0,23))/Sim.CELL).round())
	return on_tile(u,perimeter_goal(base,rng.randi()%PERIMETER.size()))

func retry_academy(u:Sim.Unit,base:Vector2i):
	u.academy_goal=perimeter_goal(base,sim.rng.randi()%PERIMETER.size(),[u])
	u.nav_goal=nav.get_point_position(u.academy_goal)

static func grid_cell(grid:AStarGrid2D,point:Vector2) -> Vector2i:
	return Vector2i(((point-grid.offset)/Sim.CELL).round())

func move_ship(u:Sim.Unit,slot:=-1):
	if u.course.is_empty() and (u.moving or not u.nav_goal.is_finite()): return
	var moving:=u.moving
	var previous:=u.bounds
	advance_ship(u)
	if not u.is_ship: return
	if slot>=0 and not reservations.is_empty(): index_ship(slot,u.reserved)
	for crowd:Crowd in crowds.values():
		if crowd.current: crowd.refresh(u)
	if overlay_active:
		if not moving and (u.moving or previous!=u.bounds): mark_parked(previous,-1)
		if not u.moving and (moving or previous!=u.bounds): mark_parked(u.bounds,1)

# 0xB6B1..0xB781 counts consecutive failed steps. A player keeps
# the movement target and can refresh the route after the timeout.
func blocked_step(u:Sim.Unit) -> Sim.Unit.Wait:
	var result:=u.record_wait()
	if result==Sim.Unit.Wait.EXPIRED:
		u.course.clear()
		u.forget_goal()
		u.goal_cell=Sim.NO_CELL
		if u.computer_pilot:
			u.academy_target=null
			if sim.battle: sim.battle.clear_pursuit(u)
	return result

func advance_ship(u:Sim.Unit):
	if not u.moving and u.nav_goal.is_finite():
		if not pilot(u): return
		u.previous_cell=u.pos
		u.moving=true
		u.waiting=0
	elif not u.moving:
		var other:=step_blocker(u,u.course[0])
		if other and (u.convoy or not sidestep(u)):
			if blocked_step(u)==Sim.Unit.Wait.RETRY:
				if sim.battle and sim.battle.pursuit.has(u) and sim.battle.pursuit[u].alive:
					pursue(u,sim.battle.pursuit[u].pos)
				else: detour(u,other)
			return
		u.previous_cell=u.pos
		u.moving=true
		u.waiting=0
	var delta:=u.course[0]-u.pos
	if delta.length_squared()>0.01:
		u.turn_to(posmod(roundi(delta.angle()*8/PI)+4,16))
	if not u.can_step(sim.rng.randi()): return
	# DOS applies its step to each axis, including diagonal moves.
	u.pos.x=move_toward(u.pos.x,u.course[0].x,u.step_size)
	u.pos.y=move_toward(u.pos.y,u.course[0].y,u.step_size)
	if u.pos.is_equal_approx(u.course[0]):
		# CD 0xBCB7 keeps the movement heading through the arrival tick.
		if u.kind==Kind.EXPLORER: u.turned=true
		u.course.remove_at(0)
		u.moving=false

func update_routes(station:Sim.Unit):
	rebuild_paths()
	for u in sim.units:
		# A computer ship meets the new station and plans again when blocked.
		if not u.navigating or u.course.is_empty() or u.nav_goal.is_finite(): continue
		for pt in u.course:
			var next:=Rect2(pt-u.frame.size/2,u.frame.size)
			if next.intersects(station.bounds):
				u.stop_after_step()
				break
