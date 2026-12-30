extends "component.gd"

# Where a hull fits and how to get there. Movement and formations share the grids.
const Planner:=preload("planner.gd")
const DIRECTIONS:=[Vector2i.UP,Vector2i(1,-1),Vector2i.RIGHT,Vector2i(1,1),
	Vector2i.DOWN,Vector2i(-1,1),Vector2i.LEFT,Vector2i(-1,-1)]
var nav:=AStarGrid2D.new()
var regions := {}
var approach_cache:Dictionary[int,Vector2i]={}
var approach_goal:=Vector2i(-1,-1)
var pursuit_grids:Dictionary={}
var crowds:Dictionary={}
# True while step_units moves the ships one by one.
var stepping:=false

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

func rebuild():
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

static func grid_cell(grid:AStarGrid2D,point:Vector2) -> Vector2i:
	return Vector2i(((point-grid.offset)/Sim.CELL).round())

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
		var area:=Sim.Paths.footprint(grid,size,Rect2(placed[v]-v.frame.size/2,v.frame.size))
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

# Only standard hull detours touch nav during step_units. Alternate hulls
# and pursuit use separate grids. Count overlaps so removing the caller
# cannot clear terrain or a neighbour's cells.
var parked:Dictionary[Vector2i,int]={}
var overlay_active:=false

func begin_step():
	stepping=true
	for crowd:Crowd in crowds.values(): crowd.current=false

func end_step():
	stepping=false
	for crowd:Crowd in crowds.values(): crowd.current=false
	clear_overlay()

# Keep the shared marks true after one ship has had its turn.
func track(u:Sim.Unit,was_moving:bool,previous:Rect2):
	for crowd:Crowd in crowds.values():
		if crowd.current: crowd.refresh(u)
	if overlay_active:
		if not was_moving and (u.moving or previous!=u.bounds): mark_parked(previous,-1)
		if not u.moving and (was_moving or previous!=u.bounds): mark_parked(u.bounds,1)

func show_parked():
	if overlay_active: return
	for other in sim.units:
		if other.is_ship and not other.moving: mark_parked(other.bounds,1)
	overlay_active=true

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
