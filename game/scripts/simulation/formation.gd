extends "component.gd"

# Where each ship of a group ends up after one order.
const Paths:=preload("paths.gd")
var paths:Paths

func _init(model:Sim,grids:Paths):
	super(model)
	paths=grids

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
		for u:Sim.Unit in ships: sim.movement.head_for(u,Sim.Movement.on_tile(u,tile),1+sim.battle.order_rng.randi()%4)
	sim.pulse.emit(point,Color("65ffe1"))
	return true

func route(group_units:Array,point:Vector2,destinations:Dictionary={},mode:=Route.TRAVEL) -> bool:
	if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point): return false
	var plan:=LandingPlan.new(paths.nav,group_units.size()>=Sim.Movement.INDEX_THRESHOLD)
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
			path=paths.hull_path(u,goal_pos,plan.areas,true,plan.members)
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
			path=Paths.grid_route(paths.nav,start,cell,false,mode==Route.ATTACK)
			if path.is_empty(): continue
			if click and sent==0 and not sim.exact_arrival(u,cell):
				trim_at_click(path,u.frame.size,point,plan)
				cell=sim.cell_at(path[-1])
			if sent==0 and mode==Route.CONVOY: line=path.duplicate()
			landing=paths.nav.get_point_position(cell)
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
		var cells:=Paths.footprint(grid,Sim.SHIP,area)
		for y in range(cells.position.y,cells.end.y):
			for x in range(cells.position.x,cells.end.x):
				blocked[y*Sim.GRID.x+x]=1

	func available(cell:Vector2i) -> bool:
		if not blocked.is_empty(): return blocked[cell.y*Sim.GRID.x+cell.x]==0
		var ship:=Rect2(grid.get_point_position(cell)-Sim.SHIP/2,Sim.SHIP)
		for area in areas:
			if ship.intersects(area): return false
		return true

func landing_cell(plan:LandingPlan,start:Vector2i,slot:Vector2i,goal:Vector2i) -> Vector2i:
	var region:=paths.region_for(start)
	if region<0: return Vector2i(-1,-1)
	if slot!=goal or not plan.overflow.has(region):
		var cell:=nearest_free(slot,plan,region)
		if cell.x!=-1: return cell
	var center:=goal if paths.regions.get(goal,-1)==region else paths.reachable_edge(goal,region)
	if not plan.overflow.has(region):
		if center!=goal or slot!=goal:
			var cell:=nearest_free(center,plan,region)
			if cell.x!=-1: return cell
		plan.overflow[region]=OverflowSlots.new()
	return overflow_cell(center,plan,region,plan.overflow[region])

func nearest_free(cell:Vector2i, plan:LandingPlan, region:int) -> Vector2i:
	var best := Vector2i(-1,-1)
	var score := INF
	var reach:=5
	for y in range(cell.y-reach,cell.y+reach+1):
		for x in range(cell.x-reach,cell.x+reach+1):
			var c := Vector2i(x,y)
			if region<0 or paths.regions.get(c,-1)!=region: continue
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
		if paths.regions.get(c,-1)!=region: continue
		if plan.available(c): return c
	return Vector2i(-1,-1)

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

# When the lead hull seals a narrow lane, the closest free slot on
# the far side of the wall can be an entire detour away.
func narrow_lane(center:Vector2,half:Vector2,side:Vector2) -> bool:
	var offset:=side*(half+Vector2.ONE*12)
	for probe:Vector2 in [center+offset,center-offset]:
		if Vector2i((probe/Sim.CELL).floor()) not in sim.terrain_solid: return false
	return true
