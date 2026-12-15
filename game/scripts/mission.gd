extends RefCounted

# The grid and initial state come from the CD. Timings and objectives belong to
# this playable interpretation of the original six map inscriptions.
const CELL := 24
const GRID := Vector2i(160,120)
const WORLD := Vector2(GRID) * CELL
const BEACON := Vector2(97.5,23.5) * CELL
const GATE := Vector2(126.5,40.5) * CELL
const EXIT := Vector2(124.5,49.5) * CELL
const FINISH := Vector2(17.5,105.5) * CELL
const SHIP := Vector2(46,46)
const PASS := Vector2(49*CELL+23,29*CELL)
const BLOCKADE := Vector2(60*CELL+23,79*CELL)
const NAMES := {
	6:"Материнский корабль", 33:"Разведчик", 73:"База землян", 61:"Академия",
	53:"Ракетная база", 54:"Телепорт", 58:"Университет"
}
const State=preload("ship_state.gd")
# CD 1.0, 0x315EA: normal speed waits for a 50 ms loop.
const STEP_HZ:=20.0
const STEP_DT:=1.0/STEP_HZ
class Unit extends "res://scripts/ship_state.gd":
	var pos: Vector2
	var title: String
	var course := PackedVector2Array()
	var waiting := 0
	var turned:=false
	var convoy := false
	var moving := false
	var reserved: Rect2:
		get:
			if not moving or course.is_empty(): return bounds
			return bounds.merge(Rect2(course[0]-frame.size/2,frame.size))
	var heading := 0.0
	func turn_to(goal:int):
		# 0xBCC3: clockwise on an exact half-turn, including sector wrap.
		if turned: return
		var current:=posmod(roundi(heading*8/PI),16)
		var diff:=posmod(goal-current,16)
		if diff!=0: current=posmod(current+(1 if diff<=8 else -1),16)
		heading=current*PI/8
		turned=diff!=0
	var learning_at := -1.0
	var promoted_at := -1.0
	var computer_pilot:=false
	var repath_delay:=0
	var navigating: bool:
		get: return mobile or (computer_pilot and alive)
	var mobile: bool:
		get: return alive and owner == 0 and kind in [6,33]
	var speed: float:
		get: return step_size * STEP_HZ / divisor(System.ENGINE)
	var frame: Rect2
	var bounds: Rect2:
		get: return Rect2(pos-frame.size*0.5,frame.size)

signal pulse(pos:Vector2, color:Color)
signal notice(msg:String)
signal sound(index:int)
signal advanced

var nav := AStarGrid2D.new()
var terrain_solid := {}
var regions := {}
var pursuit_grids:Dictionary={}
const DOORS:=[Vector2i(0,-4),Vector2i(1,-4),Vector2i(2,-4),Vector2i(2,-3),
	Vector2i(2,-2),Vector2i(2,-1),Vector2i(2,0),Vector2i(2,1),
	Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),
	Vector2i(-1,-1),Vector2i(-1,-2),Vector2i(-1,-3),Vector2i(-1,-4)]
# Optional stops on the approach. Only the station blocks the exit.
const RALLY:=[Vector2(2330,2064),Vector2(2120,2064),Vector2(1780,2064)]
var rally_guards:Array=[]
var rally:int:
	get:
		if not blockade: return RALLY.size()
		for i in rally_guards.size():
			for u in rally_guards[i]:
				if u.alive and u.owner!=0: return i
		return RALLY.size()
var objective:Unit:
	get:
		if blockade: return blockade if rally==RALLY.size() else null
		if not selected.is_empty() and selected[0].kind==33:
			for u in rear_guard:
				if u.alive and u.owner!=0: return u
		return null
var rear_guard:Array[Unit]=[]
var blockade: Unit
var battle
var fleet_lost:bool:
	get: return stage==5 and blockade!=null and explorers.is_empty()
var data: Dictionary
var units: Array[Unit] = []
var selected: Array[Unit] = []
var explorers: Array[Unit] = []
var mother: Unit
var finished:bool:
	get: return stage>=6 or fleet_lost or (mother!=null and not mother.alive)
var academy: Unit
var resources := {}
var stage := 0
var time := 0.0
const Research = preload("research.gd")
const SCHOOL_CAP := State.SCHOOL_CAP
var ship_stats:Array
var step_fraction:=0.0
var rng:=RandomNumberGenerator.new()
const PULSE_INTERVAL := (State.READY + 30)*STEP_DT
const LEARN_SOUND := 5
const LEVEL_SOUND := 6
const TECH_SOUND := {61:7,58:8,59:9,60:10}
var next_training := 0.25
var research := {}
var terran:Research:
	get: return research[Research.TERRAN]
var computron:Research:
	get: return research[Research.COMPUTRON]
var schools:Array[Unit]=[]
var packs := 0
var stock := {102:0,103:0,104:0,105:0,106:0}
var crystals: int:
	get: return stock[103]
var fragments := {}
enum Flight { IDLE, OPENING, OUTBOUND, RETURNING, DOCKING }
var flight := Flight.IDLE
var bay_frame := 0
var cargo := 0
var shuttle_angle := 0.0
var launch_pos := Vector2.ZERO
var shuttle := Vector2.ZERO
var flight_time := 0.0
var sample := Vector2.ZERO
var target: Vector2:
	get:
		match stage:
			0: return academy.pos
			1: return PASS
			2: return Vector2(1571,528)
			3: return BEACON
			4: return GATE
			_:
				if blockade and rally<RALLY.size(): return RALLY[rally]
				return objective.pos if objective else FINISH

func _init():
	for kind in Research.PANEL: research[kind]=Research.new(kind)
	ship_stats=JSON.parse_string(FileAccess.get_file_as_string("res://assets/ship_stats.json"))
	data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/basic.json"))
	nav.region = Rect2i(Vector2i.ZERO, GRID)
	nav.cell_size = Vector2.ONE * CELL
	# A 46x46 ship spans two cells. Keep route endpoints on the same
	# lattice as the DOS spawn positions, including after teleportation.
	nav.offset = Vector2(23,0)
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	for xy in data.blocked: terrain_solid[Vector2i(xy[0],xy[1])] = true
	for r in data.resources:
		var offset := nav.offset if r[2]==107 else Vector2(12,12)
		resources[Vector2(r[0],r[1])*CELL+offset] = int(r[2])
	for o in data.objects:
		var u := spawn(int(o.type), int(o.owner), Vector2(o.x,o.y)*CELL, o.name, o.raw)
		# DOS anchors the left edge at the column and the bottom at row*24+23.
		u.pos += Vector2(u.frame.size.x*0.5,23-u.frame.size.y*0.5)
		if u.kind == 6: mother = u
		if u.kind == 61: academy = u
		if u.kind == 33 and u.owner==0: explorers.append(u)
		if u.kind == 51 and u.pos==BLOCKADE: blockade=u
	rally_guards=[[],[],[]]
	for u in units:
		if u.kind==20 or (u.kind==14 and cell_at(u.pos).x==72): rally_guards[0].append(u)
		elif u.kind in [14,21]: rally_guards[1].append(u)
		elif u.kind==16 and cell_at(u.pos).x==75: rally_guards[2].append(u)
	rear_guard.assign([find_type(15),find_type(18)])
	rebuild_paths()
	selected.assign([mother])

func cell_at(p:Vector2) -> Vector2i:
	return Vector2i(((p-nav.offset)/CELL).round())

func block_rect(rect:Rect2, temporary:Variant=null):
	# Flush edges are legal. The mothership starts against the Terran base.
	var first := cell_at(rect.position)-Vector2i(1,1)
	var last := cell_at(rect.end)+Vector2i(1,1)
	for y in range(first.y,last.y+1):
		for x in range(first.x,last.x+1):
			var c := Vector2i(x,y)
			if nav.is_in_boundsv(c) and not nav.is_point_solid(c) and rect.intersects(Rect2(nav.get_point_position(c)-SHIP/2,SHIP)):
				if temporary!=null: temporary.append(c)
				nav.set_point_solid(c)

func rebuild_paths():
	# An anchor (x,y) uses columns x,x+1 and rows y-1,y. Leave the
	# terrain map unchanged so the minimap still shows the physical rocks.
	nav.fill_solid_region(nav.region,false)
	nav.fill_solid_region(Rect2i(0,0,GRID.x,1))
	nav.fill_solid_region(Rect2i(GRID.x-1,0,1,GRID.y))
	for c:Vector2i in terrain_solid:
		nav.fill_solid_region(Rect2i(c.x-1,c.y,2,2).intersection(nav.region))
	for u in units:
		if u.kind>=50: block_rect(u.bounds)
	for p:Vector2 in resources:
		if resources[p]==107: block_rect(Rect2(p-SHIP/2,SHIP))
	regions.clear()
	pursuit_grids.clear()

# Enemy hulls occupy 1x1, 2x2 or 4x2 cells. Grid IDs are top left cells.
func pursuit_grid(size:Vector2) -> AStarGrid2D:
	if pursuit_grids.has(size): return pursuit_grids[size]
	var span:=Vector2i(size/23)
	var grid:=AStarGrid2D.new()
	grid.region=Rect2i(Vector2i.ZERO,GRID-span+Vector2i.ONE)
	grid.offset=Vector2(size.x/2,(span.y-1)*CELL+23-size.y/2)
	grid.cell_size=nav.cell_size
	grid.diagonal_mode=nav.diagonal_mode
	grid.default_estimate_heuristic=nav.default_estimate_heuristic
	grid.update()
	for c:Vector2i in terrain_solid:
		grid.fill_solid_region(Rect2i(c-span+Vector2i.ONE,span).intersection(grid.region))
	for u in units:
		if u.kind>=50: mask_hull(grid,size,u.bounds)
	for p:Vector2 in resources:
		if resources[p]==107: mask_hull(grid,size,Rect2(p-SHIP/2,SHIP))
	pursuit_grids[size]=grid
	return grid

func mask_hull(grid:AStarGrid2D,size:Vector2,rect:Rect2,marked:Variant=null):
	var lo:=Vector2i(((rect.position-size/2-grid.offset)/CELL).floor())+Vector2i.ONE
	var hi:=Vector2i(((rect.end+size/2-grid.offset)/CELL).ceil())
	for c_y in range(lo.y,hi.y):
		for c_x in range(lo.x,hi.x):
			var c:=Vector2i(c_x,c_y)
			if grid.is_in_boundsv(c) and not grid.is_point_solid(c):
				grid.set_point_solid(c)
				if marked!=null: marked.append(c)

func pursue(u:Unit,point:Vector2):
	if u.moving: return
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/CELL).round())
	var goal:=Vector2i(((point-grid.offset)/CELL).round()).clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	var marked:Array[Vector2i]=[]
	for other in units:
		if other!=u and other.kind<50: mask_hull(grid,u.frame.size,other.reserved,marked)
	if grid.is_in_boundsv(start) and not grid.is_point_solid(start):
		u.course=grid.get_point_path(start,goal,true)
		if u.course.size()>0 and u.pos.is_equal_approx(u.course[0]): u.course.remove_at(0)
	for cell in marked: grid.set_point_solid(cell,false)

# CD 0x12D62, after the production order has been paid for.
func release_droid(factory:Unit,command:int) -> Unit:
	if factory not in units or factory.kind not in [63,64] or command not in [12,13]: return null
	var kind:=(factory.kind-62)*11+(9 if command==12 else 10)
	var grid:=pursuit_grid(Vector2(23,23))
	var anchor:=Vector2i((factory.bounds.position/CELL).floor())+Vector2i(0,3)
	for delta in DOORS:
		var c:Vector2i=anchor+delta
		if not grid.is_in_boundsv(c) or grid.is_point_solid(c): continue
		var point:=grid.get_point_position(c)
		var hull:=Rect2(point-Vector2.ONE*11.5,Vector2(23,23))
		if units.any(func(v): return v.reserved.intersects(hull)): continue
		return spawn(kind,factory.owner,point,{20:"BattleMech",21:"Bomb Droid",31:"Oculoid",32:"Evaser"}[kind])
	return null

func region_for(start:Vector2i) -> int:
	# Strict diagonals cannot connect two separate four-neighbour regions.
	# Cache the flood fill so a group can choose reachable slots by a wall.
	if not nav.is_in_boundsv(start) or nav.is_point_solid(start): return -1
	if start in regions: return regions[start]
	var id := regions.size()
	var queue:Array[Vector2i]=[start]
	regions[start]=id
	while not queue.is_empty():
		var c:Vector2i=queue.pop_back()
		for dir:Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var n:=c+dir
			if n in regions or not nav.is_in_boundsv(n) or nav.is_point_solid(n): continue
			regions[n]=id
			queue.append(n)
	return id

func spawn(kind:int, owner:int, pos:Vector2, label:String, record:Array=[]) -> Unit:
	var u := Unit.new()
	u.pos = pos
	u.configure(kind,owner,ship_stats[kind],record)
	u.title = NAMES.get(kind,label.replace("_"," "))
	var sprite:Array = data.sprites[str(kind)]
	u.frame = Rect2(0,sprite[0],sprite[1],sprite[2])
	units.append(u)
	if owner==0 and kind in research: schools.append(u)
	return u

func point_unit(point:Vector2, tolerance:float) -> Unit:
	var closest: Unit
	var distance := INF
	for u in units:
		var d := point.distance_to(u.pos)
		if (u.bounds.has_point(point) or d < tolerance) and d < distance:
			distance = d
			closest = u
	return closest

func select_unit(u:Unit, add:bool=false):
	if not add: selected.clear()
	if not u: return
	if add and u in selected: selected.erase(u)
	else:
		if not u.mobile: selected.clear()
		elif not selected.is_empty() and not selected[0].mobile: selected.clear()
		selected.append(u)
	sound.emit(0)

func select_box(box:Rect2, add:bool):
	if not add or (not selected.is_empty() and not selected[0].mobile): selected.clear()
	for u in units:
		if u.mobile and box.has_point(u.pos) and u not in selected: selected.append(u)
	if not selected.is_empty(): sound.emit(0)

func group(scouts:bool):
	if scouts: selected.assign(explorers)
	else: selected.assign([mother])
	sound.emit(0)

func halt():
	for u in selected:
		if battle: battle.forget(u)
		u.course.clear()
		u.moving=false
	sound.emit(0)

func nearest_free(cell:Vector2i, taken:Array[Rect2], region:int, reach:int=5) -> Vector2i:
	var best := Vector2i(-1,-1)
	var score := INF
	for y in range(cell.y-reach,cell.y+reach+1):
		for x in range(cell.x-reach,cell.x+reach+1):
			var c := Vector2i(x,y)
			if region<0 or regions.get(c,-1)!=region: continue
			var d := cell.distance_squared_to(c)
			if d >= score: continue
			var free := true
			var ship := Rect2(nav.get_point_position(c)-SHIP/2,SHIP)
			for v in taken:
				if ship.intersects(v):
					free = false
					break
			if free:
				best = c
				score = d
	return best

func order(point:Vector2, convoy:=false, destinations:Dictionary={}) -> bool:
	if selected.is_empty() or not selected[0].mobile:
		notice.emit("Выбери корабль или группу разведчиков")
		return false
	var enemy:=point_unit(point,0) if battle else null
	var attack:=enemy!=null and enemy.owner!=0 and enemy.kind!=54 and selected[0].kind==33
	if attack and not battle.can_target(selected[0],enemy):
		notice.emit("Разведчики не могут атаковать эту цель")
		return false
	if attack: point=enemy.pos
	if not route(selected,point,convoy,destinations,true): return false
	if battle:
		for u in selected:
			if attack: battle.focus(u,enemy)
			else: battle.forget(u)
	return true

func route(group_units:Array,point:Vector2,convoy:=false,destinations:Dictionary={},feedback:=false) -> bool:
	var taken:Array[Rect2] = []
	for v in units:
		if v not in group_units:
			var dest := v.pos if v.course.is_empty() else v.course[-1]
			taken.append(Rect2(dest-v.frame.size*0.5,v.frame.size))
	if stage == 3 and not find_type(58):
		taken.append(Rect2(BEACON-Vector2(23,46),Vector2(46,92)))
	var sent := 0
	var goal := cell_at(point)
	if not nav.is_in_boundsv(goal): return false
	# The nearest hull takes the lead. Followers using Shift stop along
	# the leader's approach, two cells apart, instead of passing it.
	var line:=PackedVector2Array()
	var group_order:=group_units.duplicate()
	group_order.sort_custom(func(a,b): return a.pos.distance_squared_to(point)<b.pos.distance_squared_to(point))
	for u in group_order:
		var start := cell_at(u.pos)
		var region := region_for(start)
		if not nav.is_point_solid(goal) and regions.get(goal,-1)!=region: continue
		var slot:=cell_at(destinations[u]) if destinations.has(u) else goal
		if convoy and line.size()>sent*2:
			slot=cell_at(line[-1-sent*2])
		var cell := nearest_free(slot,taken,region)
		if cell.x == -1: continue
		var path := nav.get_point_path(start,cell)
		if path.is_empty(): continue
		if sent==0: line=path.duplicate()
		taken.append(Rect2(nav.get_point_position(cell)-u.frame.size*0.5,u.frame.size))
		# On a mid-step order finish the safe segment before turning.
		if path.size()>1 and u.pos.is_equal_approx(path[0]): path.remove_at(0)
		u.course = path
		u.convoy=convoy
		u.moving=false
		u.waiting=0
		sent += 1
	if not feedback: return sent>0
	if sent == 0:
		notice.emit("Нет прохода для корабля. Проверь препятствия и цель задания.")
		return false
	pulse.emit(point,Color("65ffe1"))
	sound.emit(1)
	return true

func detour(u:Unit, blocker:Unit):
	# Overlay live hulls for this one search. Never clear a terrain or
	# station cell, or change the cached connectivity of the static map.
	var start:=cell_at(u.pos)
	var goal:=cell_at(u.course[-1])
	var marked:Array[Vector2i]=[]
	for other in units:
		if other!=u and other.navigating: block_rect(other.reserved,marked)
	var path:=PackedVector2Array()
	if not nav.is_point_solid(start) and not nav.is_point_solid(goal):
		path=nav.get_point_path(start,goal)
	var yield_path:=PackedVector2Array()
	if path.is_empty() and blocker.owner==u.owner and blocker.kind==33 and blocker.course.is_empty():
		# A parked scout may seal the entire channel. Give it a reachable
		# berth outside the incoming ship's route, without pushing it through walls.
		var candidates:Array[Unit]=[blocker]
		for v in explorers:
			if v!=blocker and v!=u and v.course.is_empty() and v.pos.distance_to(blocker.pos)<130:
				candidates.append(v)
		for scout in candidates:
			for c in marked: nav.set_point_solid(c,false)
			marked.clear()
			for other in units:
				if other!=scout and other.navigating: block_rect(other.reserved,marked)
			yield_path=side_path(scout,u)
			if yield_path.size()>1:
				blocker=scout
				break
	for c in marked: nav.set_point_solid(c,false)
	if path.size()>1:
		if u.pos.is_equal_approx(path[0]): path.remove_at(0)
		u.course=path
	elif yield_path.size()>1:
		yield_path.remove_at(0)
		blocker.course=yield_path
		blocker.moving=false
		blocker.convoy=false

func side_path(scout:Unit,leader:Unit) -> PackedVector2Array:
	var start:=cell_at(scout.pos)
	var best:=PackedVector2Array()
	for radius in range(1,7):
		for x in range(-radius,radius+1):
			for y in range(-radius,radius+1):
				if maxi(absi(x),absi(y))!=radius: continue
				var c:=start+Vector2i(x,y)
				if not nav.is_in_boundsv(c) or nav.is_point_solid(c): continue
				var berth:=Rect2(nav.get_point_position(c)-SHIP/2,SHIP)
				var clear:=true
				var prev:=leader.bounds
				for pt in leader.course:
					var next:=Rect2(pt-SHIP/2,SHIP)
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

func move_ship(u:Unit):
	if u.course.is_empty(): return
	if not u.moving:
		var sweep:=u.bounds.merge(Rect2(u.course[0]-u.frame.size/2,u.frame.size))
		for other in units:
			if other==u or not other.navigating or not sweep.intersects(other.reserved): continue
			u.waiting+=1
			# Wait in simulation ticks so a moving neighbour can clear a cell.
			var delay:=14 if other.moving else 3
			if u.convoy and not other.course.is_empty(): delay=48
			if u.waiting>=delay:
				if u.owner==0 and battle and battle.pursuit.has(u) and battle.pursuit[u].alive:
					pursue(u,battle.pursuit[u].pos)
				elif u.computer_pilot and u.kind!=33: u.course.clear()
				else: detour(u,other)
				u.waiting=-10
			return
		u.moving=true
		u.waiting=0
	var delta:=u.course[0]-u.pos
	if delta.length_squared()>0.01:
		u.turn_to(posmod(roundi(delta.angle()*8/PI)+4,16))
	if not u.can_step(rng.randi()): return
	# DOS applies its step to each axis, including diagonal moves.
	u.pos.x=move_toward(u.pos.x,u.course[0].x,u.step_size)
	u.pos.y=move_toward(u.pos.y,u.course[0].y,u.step_size)
	if u.pos.is_equal_approx(u.course[0]):
		u.course.remove_at(0)
		u.moving=false

func destroy(u:Unit):
	if stage != 1 or not u or u.kind != 53 or u.owner != 0:
		notice.emit("В этом упражнении можно убрать только ракетную базу на этапе 2")
		return
	pulse.emit(u.pos,Color("ff9450"))
	units.erase(u)
	selected.erase(u)
	rebuild_paths()
	sound.emit(3)
	if region_for(cell_at(mother.pos))==region_for(Vector2i(61,22)): advance()
	else: notice.emit("Проход всё ещё закрыт. Убери нижнюю базу в золотом кольце.")

func activate():
	if stage == 1 and selected.size()==1 and selected[0].kind==53:
		destroy(selected[0])
		return
	if stage not in [3,4]: return
	if mother.pos.distance_to(target)>85:
		notice.emit("Подведи материнский корабль к метке")
		return
	if stage == 3:
		if find_type(58) == null:
			var site:=Rect2(BEACON-Vector2(23,46),Vector2(46,92))
			for v in units:
				if not v.mobile: continue
				if v.bounds.intersects(site):
					notice.emit("Освободи площадку для университета.")
					return
				var last:=v.bounds
				for pt in v.course:
					var next:=Rect2(pt-SHIP/2,SHIP)
					if last.merge(next).intersects(site):
						notice.emit("Дождись, пока корабли освободят площадку.")
						return
					last=next
			spawn(58,0,BEACON,"")
			computron.slots.assign(Research.START)
			rebuild_paths()
			pulse.emit(BEACON,Color("62eedd"))
			sound.emit(1)
	else:
		var spots:Array[Rect2] = [find_type(54).bounds]
		var exit_region:=region_for(Vector2i(124,51))
		for u in [mother]+explorers:
			var c := nearest_free(cell_at(EXIT),spots,exit_region)
			if c.x<0:
				notice.emit("Нет места у выхода из телепорта.")
				return
			spots.append(Rect2(nav.get_point_position(c)-SHIP/2,SHIP))
		var fleet: Array = [mother]+explorers
		# Recall an undelivered load to the pickup site on a sector jump.
		if cargo!=0:
			resources[sample]=cargo
			cargo=0
		flight=Flight.IDLE
		sample=Vector2.ZERO
		bay_frame=0
		flight_time=0
		for i in fleet.size():
			var u:Unit=fleet[i]
			u.pos = spots[i+1].get_center()
			u.moving=false
			u.waiting=0
			u.course.clear()
			pulse.emit(u.pos,Color("65ffe1"))
		group(true)
		battle=load("res://scripts/combat.gd").new(self)
		advance()

func find_type(kind:int) -> Unit:
	for u in units:
		if u.kind == kind: return u
	return null

func best_level() -> int:
	var high := 1
	for u in explorers: high = maxi(high,u.level)
	return high

func eligible(u:Unit, school:Unit) -> bool:
	if not u.mobile or not u.course.is_empty() or school.owner!=u.owner or not school.alive: return false
	if u==mother:
		if u.pos.distance_to(school.pos)>85: return false
	elif not school.bounds.grow(CELL+4).has_point(u.pos): return false
	if u!=mother: return u.can_study(school.kind)
	var branch:Research=research[school.kind]
	return branch.completed()<branch.total()

func can_train(u:Unit) -> bool:
	for school in schools:
		if eligible(u,school): return true
	return false

func academy_frame(u:Unit) -> int:
	var age:=time-u.promoted_at
	if age<0.4: return 8+mini(7,int(age*20))
	# Keep the last research wave visible even after the treaty.
	age=time-u.learning_at
	if age<0.4 and u.course.is_empty(): return mini(7,int(age*20))
	return -1

func study(kind:int):
	var branch:Research=research[kind]
	var discovered:=branch.learn()
	if discovered.is_empty(): return
	if branch.treaty: computron.slots.assign([0])
	notice.emit("Открыто   ·   "+discovered)
	sound.emit(TECH_SOUND[kind])

func train():
	if time+0.000001<next_training: return
	next_training=time+PULSE_INTERVAL
	var pulse:=false
	var promoted:=false
	for school in schools:
		if eligible(mother,school):
			mother.learning_at=time
			pulse=true
			study(school.kind)
		for u in explorers:
			if not eligible(u,school): continue
			pulse=true
			if u.gain_credit(true):
				u.promoted_at=time
				promoted=true
			else:
				u.learning_at=time
	if pulse: sound.emit(LEARN_SOUND)
	if promoted: sound.emit(LEVEL_SOUND)

# Called once for each confirmed contact. Tests may supply a resolved effect.
func contact(source:Unit, victim:Unit, effect:=PackedInt32Array()):
	if finished or source not in units or victim not in units: return
	if source.is_flagship or not source.alive or not victim.alive: return
	if source.gain_credit():
		source.promoted_at=time
		sound.emit(LEVEL_SOUND)
	var previous:=victim.owner
	victim.apply_effect(source.roll_effect(rng) if effect.is_empty() else effect,source.owner)
	if victim.alive and victim.owner==previous: return
	victim.course.clear()
	victim.moving=false
	victim.waiting=0
	victim.convoy=false
	selected.erase(victim)
	explorers.erase(victim)
	schools.erase(victim)
	if not victim.alive:
		units.erase(victim)
		if victim==mother:
			flight=Flight.IDLE
			selected.clear()
			sound.emit(3)
		if victim==blockade:
			blockade=null
			if stage==5:
				group(false)
				notice.emit("Проход открыт. Нажми F и отправь флагман к финишу.")
	elif victim.mobile and victim.kind==33:
		explorers.append(victim)
	rebuild_paths()

func advance():
	stage += 1
	sound.emit(2)
	advanced.emit()

func step_units():
	for u in units:
		u.turned=false
		if u.readiness<State.READY: u.recharge(rng.randi())
		if u.navigating: move_ship(u)

func tick(dt:float):
	if finished: return
	step_fraction+=dt*STEP_HZ
	var steps:=floori(step_fraction+0.000001)
	step_fraction-=steps
	for i in steps:
		if finished: break
		step_mission()

func step_mission():
	time+=STEP_DT
	step_units()
	if battle:
		battle.update()
		if finished: return
	mine(STEP_DT)
	train()
	match stage:
		0:
			if terran.treaty and crystals>=3 and best_level()>=SCHOOL_CAP: advance()
		2:
			var close := 0
			for u in explorers:
				if u.pos.distance_to(target)<110: close += 1
			if close>=2:
				for p in resources.keys():
					if resources[p]==107:
						resources.erase(p)
						scatter(p)
						pulse.emit(p,Color("ff9c4b"))
						packs += 1
				rebuild_paths()
				sound.emit(3)
				advance()
		3:
			if Research.TELEPORTAL in computron.slots: advance()
		5:
			if blockade: return
			if mother.pos.distance_to(FINISH)<75:
				for u in units: u.course.clear()
				advance()

func scatter(origin:Vector2):
	for i in 16:
		var ray:=Vector2.from_angle(i*2.4+packs)*float(34+(i*43)%109)
		var p:Vector2=(origin+ray).round()
		fragments[p]=origin
		resources[p]=106

func deliver():
	stock[cargo]+=1
	cargo=0
	sound.emit(4)

func mine(dt:float):
	for p:Vector2 in fragments.keys():
		fragments[p]=fragments[p].move_toward(p,dt*165)
		if fragments[p]==p: fragments.erase(p)
	flight_time+=dt
	match flight:
		Flight.IDLE:
			if flight_time<0 or mother.readiness<State.READY: return
			var best:=float(8*CELL)
			for p:Vector2 in resources:
				if resources[p]==107 or p in fragments: continue
				var d:=mother.pos.distance_to(p)
				if d<best:
					best=d
					sample=p
			if sample==Vector2.ZERO or not mother.spend_charge(): return
			flight=Flight.OPENING
			flight_time=0
		Flight.OPENING:
			bay_frame=mini(7,int(flight_time*20))
			if bay_frame==7:
				launch_pos=mother.pos
				shuttle=launch_pos
				flight_time=0
				flight=Flight.OUTBOUND
		Flight.OUTBOUND:
			bay_frame=maxi(0,7-int(flight_time*20))
			var travel:=maxf(0.35,launch_pos.distance_to(sample)/100)
			var k:=minf(1,flight_time/travel)
			var bend:=(sample-launch_pos).orthogonal()*0.43
			var next:=launch_pos.lerp(sample,k)+bend*4*k*(1-k)
			shuttle_angle=shuttle.angle_to_point(next)
			shuttle=next
			if k>=1:
				cargo=resources[sample]
				resources.erase(sample)
				flight=Flight.RETURNING
				flight_time=0
		Flight.RETURNING:
			var dist:=shuttle.distance_to(mother.pos)
			bay_frame=clampi(7-int(dist/6),0,7)
			var dir:=shuttle.direction_to(mother.pos).rotated(-0.65*minf(1,dist/90))
			shuttle_angle=dir.angle()
			if dist<=maxf(3,dt*145):
				deliver()
				sample=Vector2.ZERO
				flight=Flight.DOCKING
				flight_time=0
			else:
				shuttle+=dir*dt*145
		Flight.DOCKING:
			bay_frame=clampi(15-absi(8-int(flight_time*20)),0,15)
			if bay_frame==0:
				flight=Flight.IDLE
				flight_time=-1.6
