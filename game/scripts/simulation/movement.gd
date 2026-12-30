extends "component.gd"

# One ship on its own turn: plan, step, wait, go around.
const Paths:=preload("paths.gd")
const Planner:=preload("planner.gd")
var paths:Paths

func _init(model:Sim,grids:Paths):
	super(model)
	paths=grids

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
	var grid:=paths.pursuit_grid(u.frame.size)
	var start:=Vector2i(((origin-grid.offset)/Sim.CELL).round())
	var goal:=Vector2i(((point-grid.offset)/Sim.CELL).round()).clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	var marked:=paths.mask_parked(grid,u)
	if grid.is_in_boundsv(start) and not grid.is_point_solid(start):
		u.course=Paths.grid_route(grid,start,goal,true,true)
		if u.course.size()>0 and u.pos.is_equal_approx(u.course[0]): u.course.remove_at(0)
	Paths.unmask(grid,marked)

# Hull centre when the lower-left tile of u stands on the anchor of v.
static func anchor_point(u:Sim.Unit,v:Sim.Unit) -> Vector2:
	return v.committed_pos+Vector2(u.frame.size.x-v.frame.size.x,v.frame.size.y-u.frame.size.y)/2

# CD +0x3C: the lower left tile of the hull at its destination.
func goal_tile(u:Sim.Unit) -> Vector2i:
	var point:=u.committed_pos if u.course.is_empty() and not u.nav_goal.is_finite() else u.destination
	return Vector2i(((point+Vector2(-u.frame.size.x,u.frame.size.y)/2)/Sim.CELL).floor())

# 0xB0F4..0xB241. The route may stop at a wall or lead into a station.
# pilot tests every step against the real map.
func chart(u:Sim.Unit):
	var raid:=u.owner>1
	var grid:=paths.crowded_grid(u,u.frame.size,raid)
	var tiles:=paths.crowded_grid(u,Vector2(23,23),raid)
	var span:=Vector2i(u.frame.size/23)
	var start:=Paths.grid_cell(grid,u.committed_pos)
	var goal:=Paths.grid_cell(grid,u.nav_goal)
	var opened:=paths.open_at_goal(grid,tiles,span,goal)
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
	if not around.is_empty() and not settled(u,paths.pursuit_grid(u.frame.size,raid),start,goal): corners=around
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
	var grid:=paths.pursuit_grid(u.frame.size)
	var span:=Vector2i(u.frame.size/23)
	var start:=Paths.grid_cell(grid,u.pos)
	var goal:=Paths.grid_cell(grid,u.nav_goal)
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
	if not u.bends.is_empty(): dir=Paths.DIRECTIONS.find(Vector2i((u.bends[0]-u.pos).sign()))
	if dir>=0:
		# 0xB332: a droid next to the bend only tries that tile.
		var close:=u.frame.size.x==23 and u.pos.distance_squared_to(u.bends[0])<=2*Sim.CELL*Sim.CELL
		for turn in [0] if close else [0,1,-1]:
			var next:=start+Vector2i(Paths.DIRECTIONS[posmod(dir+turn,8)])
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

# CD 0x17785: a Shift attack heads straight for the target's own tile at once.
# It plans a route only after 15 blocked ticks.
func close_in(u:Sim.Unit,target:Sim.Unit):
	head_for(u,anchor_point(u,target))
	u.uncharted=false
	u.bends.assign([u.nav_goal])
	draw_course(u)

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
		if not paths.nav.is_in_boundsv(cell) or paths.nav.is_point_solid(cell): return path
	return alternate

func detour_path(u:Sim.Unit,blocker:Sim.Unit=null) -> PackedVector2Array:
	paths.show_parked()
	var start:=sim.cell_at(u.pos)
	var goal:=sim.cell_at(u.course[-1])
	if u.is_ship: paths.mark_parked(u.bounds,-1)
	var path:=PackedVector2Array()
	if not paths.nav.is_point_solid(start) and not paths.nav.is_point_solid(goal):
		path=Paths.grid_route(paths.nav,start,goal)
		if blocker: path=passing_path(path,blocker)
	if u.is_ship: paths.mark_parked(u.bounds,1)
	if not paths.stepping: paths.clear_overlay()
	return path

func detour(u:Sim.Unit, blocker:Sim.Unit):
	if u.frame.size!=Sim.SHIP:
		# A partial detour can stop across another group member's destination.
		var alternate:=paths.hull_path(u,u.course[-1],[],false)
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
		paths.clear_overlay()
		var marked:Array[Vector2i]=[]
		for scout in candidates:
			Paths.unmask(paths.nav,marked)
			for other in sim.units:
				if other!=scout and other.navigating: paths.mask_hull(paths.nav,Sim.SHIP,other.reserved,marked)
			yield_path=side_path(scout,u)
			if yield_path.size()>1:
				blocker=scout
				break
		Paths.unmask(paths.nav,marked)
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
				if not paths.nav.is_in_boundsv(c) or paths.nav.is_point_solid(c): continue
				var berth:=Rect2(paths.nav.get_point_position(c)-Sim.SHIP/2,Sim.SHIP)
				var clear:=true
				var prev:=leader.bounds
				for pt in leader.course:
					var next:=Rect2(pt-Sim.SHIP/2,Sim.SHIP)
					if prev.merge(next).intersects(berth):
						clear=false
						break
					prev=next
				if not clear: continue
				var route:=paths.nav.get_point_path(start,c)
				if route.size()>1 and route.size()<=radius+3 and (best.is_empty() or route.size()<best.size()):
					best=route
		if not best.is_empty(): break
	return best

# Build the index only on the first collision query of a busy tick.
# Slots are stable until combat starts. An old bucket entry cannot cause
# a false hit because we always test the current reservation.
const BUCKET:=96.0
const INDEX_THRESHOLD:=32
var buckets:Dictionary[Vector2i,Array]={}
var reservations:Array[Rect2]=[]

func begin_step():
	paths.begin_step()

func end_step():
	paths.end_step()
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
	if not paths.stepping or fleet.size()<INDEX_THRESHOLD:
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
	var direction:=Paths.DIRECTIONS.find(Vector2i((u.course[0]-u.pos).sign()))
	if direction<0: return false
	var grid:=paths.pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/Sim.CELL).round())
	var goal:=Vector2i(((u.course[-1]-grid.offset)/Sim.CELL).round())
	if not grid.is_in_boundsv(goal) or grid.is_point_solid(goal): return false
	for turn in [1,-1]:
		var next:=start+Vector2i(Paths.DIRECTIONS[posmod(direction+turn,8)])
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
			for pt in u.course: cells.append(Paths.grid_cell(grid,pt))
			u.course=Paths.attack_path(grid,cells)
			return true
		var path:=Paths.grid_route(grid,next,goal)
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
		if paths.nav.is_in_boundsv(goal) and not sim.occupied(Rect2(Vector2(goal)*Sim.CELL,Vector2.ONE*23),ignore): break
	return goal

# 0x174B3: every attacker gets the same goal, the target's own anchor or,
# for a tall station, a random free tile around it.
func attack_goal(u:Sim.Unit,target:Sim.Unit,rng:RandomNumberGenerator) -> Vector2:
	if not target.is_building or target.frame.size!=Vector2(46,92): return anchor_point(u,target)
	var base:=Vector2i(((target.hull_anchor()-Vector2(0,23))/Sim.CELL).round())
	return on_tile(u,perimeter_goal(base,rng.randi()%PERIMETER.size()))

func retry_academy(u:Sim.Unit,base:Vector2i):
	u.academy_goal=perimeter_goal(base,sim.rng.randi()%PERIMETER.size(),[u])
	u.nav_goal=paths.nav.get_point_position(u.academy_goal)

func move_ship(u:Sim.Unit,slot:=-1):
	if u.course.is_empty() and (u.moving or not u.nav_goal.is_finite()): return
	var moving:=u.moving
	var previous:=u.bounds
	advance_ship(u)
	if not u.is_ship: return
	if slot>=0 and not reservations.is_empty(): index_ship(slot,u.reserved)
	paths.track(u,moving,previous)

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
	paths.rebuild()
	for u in sim.units:
		# A computer ship meets the new station and plans again when blocked.
		if not u.navigating or u.course.is_empty() or u.nav_goal.is_finite(): continue
		for pt in u.course:
			var next:=Rect2(pt-u.frame.size/2,u.frame.size)
			if next.intersects(station.bounds):
				u.stop_after_step()
				break
