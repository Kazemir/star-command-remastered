extends SceneTree

# Small independent scenarios at the boundary between orders, movement and fire.
const Sim=preload("res://scripts/mission.gd")
const Planner=preload("res://scripts/simulation/planner.gd")
const ORIGIN:=Vector2(503,480)
var failures:=0
var checks:=0

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",label)

func field() -> Sim:
	var sim:=Sim.new(31)
	sim.units.clear()
	sim.selected.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	sim.rng.seed=31
	sim.battle.order_rng.seed=31
	return sim

# CD 0x1AAF9 replaces only the pursuit. The goal, route and blocked step
# counter stay until 0xAE6D accepts the new cell on one draw in thirty.
const NO_REFRESH:=6580
const REFRESH:=24
func test_blocked_raid(ticks:int):
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	ship.campaign_tag=3
	var flagship:=sim.spawn(6,0,Vector2(1463,480),"Flagship")
	for dir in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
		sim.spawn(14,0,ORIGIN+dir*48,"Blocker")
	sim.enemy_ai.direct(sim,ship,{})
	check(sim.battle.pursuit.get(ship)==flagship and ship.course.is_empty(),"raid order waits for a refresh")
	refresh(sim,ship,NO_REFRESH)
	check(ship.course.is_empty(),"other draws keep waiting")
	refresh(sim,ship,REFRESH)
	check(ship.nav_goal.is_finite() and ship.goal_cell==tile(flagship),"refresh plans the raid")
	for i in ticks: sim.movement.move_ship(ship)
	var course:=ship.course.duplicate()
	var base:=sim.spawn(70,0,Vector2(504,1103),"Base")
	sim.enemy_ai.direct(sim,ship,{})
	refresh(sim,ship,NO_REFRESH)
	check(sim.battle.pursuit.get(ship)==base and ship.waiting==ticks and ship.course==course,"new target keeps the counter after %d blocks"%ticks)
	if ticks==99:
		sim.movement.move_ship(ship)
		check(ship.waiting==0 and ship.course.is_empty() and not sim.battle.pursuit.has(ship),"block 100 cancels the new target")
	else:
		refresh(sim,ship,REFRESH)
		check(ship.waiting==0 and ship.goal_cell==tile(base) and ship.nav_goal==sim.movement.anchor_point(ship,base),"refresh restarts the counter")

# Every step of a group sent to one tile, recorded from the CD code. The four
# order delays are those of draws 0..3, see group_order in probe_combat.py.
func test_group_orders():
	var cases:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://tests/group_orders.json"))
	for name in cases:
		var spec:Dictionary=cases[name]
		var sim:=field()
		sim.fog_enabled=false
		var close:bool=spec.get("close",false)
		for r in spec.rocks:
			for x in range(r[0],r[2]+1):
				for y in range(r[1],r[3]+1): sim.terrain_solid[Vector2i(x,y)]=true
		sim.movement.rebuild_paths()
		var fleet:Array[Sim.Unit]=[]
		for at in spec.ships+spec.idle:
			fleet.append(sim.spawn(33,0,Vector2(at[0]*24+23,at[1]*24),"Explorer"))
		sim.selected.assign(fleet.slice(0,spec.ships.size()))
		var tile:=Vector2(spec.goal[0],spec.goal[1])
		if close:
			sim.spawn(53,2,tile*24+Vector2(23,0),"Missile Base")
			sim.movement.rebuild_paths()
		sim.commands.order(tile*24+Vector2(12,12),close)
		for k in spec.ships.size(): fleet[k].attack_delay=2+k%15 if close else 1+k%4
		var steps:=[]
		var at:=fleet.map(func(u): return spot(u))
		for tick in range(1,int(spec.get("until",900))):
			sim.step_units()
			for k in fleet.size():
				if spot(fleet[k])==at[k]: continue
				at[k]=spot(fleet[k])
				steps.append([tick,k,at[k].x,at[k].y])
		var expected:Array=spec.steps.map(func(row): return row.map(func(v): return int(v)))
		var same:=0
		while same<mini(steps.size(),expected.size()) and steps[same]==expected[same]: same+=1
		check(steps==expected,"CD group %s: %d of %d steps match, then %s instead of %s"%[name,same,expected.size(),
			steps[same] if same<steps.size() else null,expected[same] if same<expected.size() else null])

func spot(u:Sim.Unit) -> Vector2i:
	return Vector2i(((u.committed_pos-Vector2(23,0))/24).round())

# CD 0x18220 clears the pursuit and leaves the gun target, 0x173BC clears both.
# The scan alone would pick the last enemy in range.
func test_firing_retreat():
	for shift in [false,true]:
		var sim:=field()
		sim.fog_enabled=false
		var fleet:Array[Sim.Unit]=[sim.spawn(14,0,ORIGIN,"Spreadfire"),sim.spawn(14,0,ORIGIN+Vector2(0,48),"Spreadfire")]
		var chosen:=sim.spawn(33,2,ORIGIN+Vector2(96,0),"Chosen")
		sim.spawn(33,2,ORIGIN+Vector2(96,48),"Other")
		sim.selected.assign(fleet)
		sim.commands.order(chosen.pos)
		sim.battle.update()
		check(fleet.all(func(u): return sim.battle.targets.get(u)==chosen),"both ships lock the ordered target")
		sim.commands.order(ORIGIN+Vector2(-480,0),shift)
		check(fleet.all(func(u): return sim.battle.targets.get(u)==(chosen if shift else null) and not sim.battle.pursuit.has(u)),"move order shift=%s keeps only the gun target"%shift)
		if not shift: continue
		var fired:=false
		for tick in 40:
			sim.step_units()
			sim.battle.update()
			for shot in sim.battle.shots: fired=fired or (shot.source in fleet and shot.source.moving and shot.target==chosen)
			if fired: break
		check(fired and fleet.all(func(u): return u.under_way),"retreating convoy fires at its target")

# CD 0x1AAF9 gives the raid target to every ship of the group and 0xAE6D
# refreshes it on the way, armed or not. raid_support in probe_combat.py has
# the same flight: the flagship moves on tick 100, the ship gives up at the hull.
func test_support_raid():
	for row in [[16,Vector2i(35,50),772],[13,Vector2i(39,50),436],[1,Vector2i(39,50),436],[12,Vector2i(39,50),436],[23,Vector2i(39,50),436],[34,Vector2i(39,50),436]]:
		var sim:=field()
		var ship:=sim.spawn(row[0],2,Vector2(30*24+23,50*24),"Support")
		ship.campaign_tag=3
		var flagship:=sim.spawn(6,0,Vector2(60*24+23,50*24),"Flagship")
		sim.enemy_ai.direct(sim,ship,{})
		check(sim.battle.pursuit.get(ship)==flagship and not ship.under_way,"kind %d gets the target, not a route"%row[0])
		var turn:=Vector2i.ZERO
		var quit_tick:=0
		for tick in range(1,900):
			if tick==100: flagship.pos.y+=6*24
			sim.battle.order_rng.seed=REFRESH
			sim.step_units()
			if tick==100: turn=spot(ship)
			if not sim.battle.pursuit.has(ship):
				quit_tick=tick
				break
		check(turn==row[1] and spot(ship)==Vector2i(58,56) and quit_tick==row[2],"kind %d raid: %s at tick 100, %s after %d"%[row[0],turn,spot(ship),quit_tick])

# 0x1C28C: a repair ship that still has its patient in range follows it.
# A ship never steps straight back while it tries to pass an obstacle. All four
# player orders (0, 1, 9 and 10) forget that cell, or a dead end would hold it.
func test_turn_back():
	for attack in [false,true]:
		for shift in [false,true]:
			var sim:=field()
			sim.fog_enabled=false
			for x in range(35,54):
				for y in ([48,51] if x<53 else [48,49,50,51]): sim.terrain_solid[Vector2i(x,y)]=true
			var ship:=sim.spawn(33,0,Vector2(45*24+23,50*24),"Explorer")
			var base:=sim.spawn(70,2,Vector2(20*24+72,50*24-49),"Base")
			sim.movement.rebuild_paths()
			sim.selected.assign([ship])
			sim.commands.order(Vector2(51*24+12,50*24+12))
			for i in 200: sim.tick(Sim.STEP_DT)
			check(sim.cell_at(ship.pos).x>=50 and not ship.under_way,"dead end reached")
			var end:=ship.pos.x
			sim.commands.order(base.pos if attack else Vector2(38*24+12,50*24+12),shift)
			for i in 60: sim.tick(Sim.STEP_DT)
			check(ship.pos.x<end-24,"ship turns back, attack %s, Shift %s"%[attack,shift])

func test_repair_detour():
	var sim:=field()
	var medic:=sim.spawn(1,2,Vector2(30*24+23,50*24),"Shield DOC")
	medic.campaign_tag=3
	medic.readiness=Sim.State.READY
	sim.spawn(6,0,Vector2(60*24+23,50*24),"Flagship")
	var patient:=sim.spawn(14,2,Vector2(38*24+23,53*24),"Spreadfire")
	patient.hp[0]=5
	sim.sector_id=31
	sim.enemy_ai.direct(sim,medic,{})
	for tick in 200:
		sim.battle.auto_repair(medic)
		if sim.battle.pursuit.get(medic)==patient: break
	check(sim.battle.targets.get(medic)==patient and sim.battle.pursuit.get(medic)==patient,"repair ship turns to its patient")
	sim.battle.order_rng.seed=REFRESH
	sim.step_units()
	check(medic.goal_cell==tile(patient),"repair ship heads for the patient")

# CD units are stored by their lower left tile.
func tile(u:Sim.Unit) -> Vector2i:
	return Vector2i((u.hull_anchor()/Sim.CELL).floor())

func refresh(sim:Sim,ship:Sim.Unit,draw:int):
	sim.battle.order_rng.seed=draw
	sim.battle.guide_pursuit(ship)

# 0xAE6D runs between cells too. The ship finishes the step, then plans.
func test_raid_between_cells():
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	ship.campaign_tag=3
	sim.spawn(6,0,Vector2(1463,480),"Flagship")
	sim.enemy_ai.direct(sim,ship,{})
	refresh(sim,ship,REFRESH)
	sim.movement.move_ship(ship)
	var cell:=ship.committed_pos
	var base:=sim.spawn(70,0,Vector2(504,1103),"Base")
	sim.enemy_ai.direct(sim,ship,{})
	check(ship.moving and sim.battle.pursuit.get(ship)==base,"raid order is accepted between cells")
	refresh(sim,ship,REFRESH)
	check(ship.goal_cell==tile(base) and ship.course==PackedVector2Array([cell]),"refresh keeps the reserved cell only")
	for i in 40:
		if not ship.moving: break
		sim.movement.move_ship(ship)
		refresh(sim,ship,NO_REFRESH)
	check(ship.pos==cell and ship.nav_goal.is_finite(),"route is planned on arrival without another draw")

# A player academy is neither a raid objective nor a school for the enemy.
func test_foreign_academy():
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	ship.campaign_tag=3
	sim.spawn(59,0,Vector2(503,1103),"Academy")
	sim.enemy_ai.direct(sim,ship,{})
	check(not ship.academy_target and not sim.battle.pursuit.has(ship),"foreign school ignored")
	var flagship:=sim.spawn(6,0,Vector2(1463,480),"Flagship")
	sim.enemy_ai.direct(sim,ship,{})
	check(sim.battle.pursuit.get(ship)==flagship and not ship.refresh_order,"flagship is the objective")

func test_school_wait():
	for attempt in [14,15,79,80,99,100]:
		var sim:=field()
		var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
		var school:=sim.spawn(59,2,Vector2(503,1103),"Academy")
		ship.academy_target=school
		ship.computer_pilot=true
		var base:=Vector2i((school.hull_anchor()/Sim.CELL).floor())
		ship.academy_goal=base
		for dir in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			sim.spawn(14,2,ORIGIN+dir*48,"Blocker")
		sim.enemy_ai.advance_to_academy(sim,ship)
		ship.waiting=attempt-1
		sim.movement.move_ship(ship)
		check((ship.academy_goal!=base)==(attempt in [15,80]),"school replan %d"%attempt)
		check(ship.waiting==attempt%100 and (ship.academy_target==school)==(attempt<100),"school timeout %d"%attempt)

func test_scan_and_fire():
	var sim:=field()
	var gun:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	var enemy:=sim.spawn(33,0,ORIGIN+Vector2(96,0),"Explorer")
	gun.readiness=Sim.State.READY
	gun.rescan=true
	sim.battle.update()
	check(sim.battle.targets.get(gun)==enemy and sim.battle.pursuit.get(gun)==enemy,"scan establishes both links")
	check(gun.heat==0 and not gun.rescan,"first scan consumes request without firing")
	sim.battle.update()
	check(gun.heat==5,"second tick fires")
	sim.battle.send_home(gun)
	check(not sim.battle.targets.has(gun) and not sim.battle.pursuit.has(gun) and gun.goal_cell==Sim.NO_CELL and gun.heat==5,"retreat preserves heat")

func test_player_timeout():
	var sim:=field()
	var ship:=sim.spawn(14,0,ORIGIN,"Spreadfire")
	var target:=sim.spawn(14,2,ORIGIN+Vector2(960,0),"Target")
	sim.battle.focus(ship,target)
	ship.waiting=99
	ship.course.append(ORIGIN+Vector2(24,0))
	check(sim.movement.blocked_step(ship)==Sim.Unit.Wait.EXPIRED and ship.course.is_empty(),"player path expires")
	check(sim.battle.pursuit.get(ship)==target and ship.goal_cell==Sim.NO_CELL,"player keeps the target but not the old goal")

# The route grids hold terrain, buildings and solinite, never ships.
func test_route_cache():
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	var tower:=sim.spawn(53,2,ORIGIN+Vector2(480,0),"Tower")
	sim.movement.rebuild_paths()
	var cell:=sim.cell_at(tower.pos)
	sim.movement.region_for(sim.cell_at(ship.pos))
	sim.resolve_effect(ship,PackedInt32Array([200,0,0,0,0,0,0,0]),0); sim.settle_units()
	check(not ship.alive and not sim.movement.regions.is_empty(),"ship loss keeps cached regions")
	check(sim.nav.is_point_solid(cell),"tower blocks its cell")
	sim.resolve_effect(tower,PackedInt32Array([0,0,0,0,0,0,200,0]),0); sim.settle_units()
	check(tower.owner==0 and not sim.movement.regions.is_empty(),"capture keeps cached regions")
	sim.resolve_effect(tower,PackedInt32Array([200,0,0,0,0,0,0,0]),0); sim.settle_units()
	check(not tower.alive and sim.movement.regions.is_empty() and not sim.nav.is_point_solid(cell),"destroyed tower opens its cells")

# The shared map of parked ships must equal one marked from scratch, whatever
# moves, stops, dies, changes sides or gets built in between.
func test_crowd():
	var sim:=field()
	sim.fog_enabled=false
	var dice:=RandomNumberGenerator.new()
	dice.seed=5
	var fleet:Array[Sim.Unit]=[]
	for i in 40:
		var kind:int=[33,14,42,9][i%4]
		var at:=Vector2(20+i%8*4,20+floori(i/8.0)*4)*24
		var ship:=sim.spawn(kind,0 if i%3 else 2,at,"Ship")
		ship.pos=at+Vector2(ship.frame.size.x/2,23-ship.frame.size.y/2)
		fleet.append(ship)
	var same:=0
	var marks:=0
	for tick in 200:
		var u:=fleet[dice.randi()%fleet.size()]
		if u.alive and u.owner==0 and tick%3==0:
			sim.movement.head_for(u,sim.movement.on_tile(u,Vector2i(dice.randi_range(10,60),dice.randi_range(10,60))))
		if tick%40==20: sim.resolve_effect(u,PackedInt32Array([200,0,0,0,0,0,0,0]),0)
		if tick%40==30: u.owner=2-u.owner
		if tick==100: sim.spawn(53,2,Vector2(80*24+23,80*24),"Tower"); sim.movement.rebuild_paths()
		sim.settle_units()
		# Stop halfway through a step, while the map relies on move_ship alone.
		sim.movement.begin_step()
		var half:=floori(sim.units.size()/2.0)
		for i in half:
			if sim.units[i].attack_delay>0: sim.units[i].attack_delay-=1
			sim.movement.move_ship(sim.units[i],i)
		var planner:=fleet[dice.randi()%fleet.size()]
		var raid:=tick%2==0
		var size:Vector2=[planner.frame.size,Vector2(23,23)][tick%4/2]
		var shared:=sim.movement.crowded_grid(planner,size,raid)
		var fresh:=sim.movement.hull_grid(size,raid)
		for v in sim.units:
			if v!=planner and v.kind<44 and not v.moving and not (raid and v.owner==0): sim.movement.mask_hull(fresh,size,v.bounds)
		var equal:=true
		for x in range(5,90):
			for y in range(5,90):
				var solid:=fresh.is_point_solid(Vector2i(x,y))
				marks+=int(solid)
				equal=equal and shared.is_point_solid(Vector2i(x,y))==solid
		same+=int(equal)
		sim.movement.move_ship(planner)
		for i in range(half,sim.units.size()): sim.movement.move_ship(sim.units[i],i)
		sim.movement.end_step()
	check(same==200 and marks>1000,"shared map of parked ships, %d of 200 ticks agree"%same)

# The ray cache must agree with walking every line on an irregular grid.
func test_visible_bend():
	var sim:=field()
	var rng:=RandomNumberGenerator.new()
	rng.seed=5
	for i in 1500: sim.terrain_solid[Vector2i(rng.randi_range(0,159),rng.randi_range(0,119))]=true
	sim.movement.rebuild_paths()
	var agree:=true
	var bends:=0
	for attempt in 40:
		var start:=Vector2i(rng.randi_range(2,156),rng.randi_range(2,116))
		var goal:=Vector2i(rng.randi_range(2,156),rng.randi_range(2,116))
		var cells:=sim.nav.get_id_path(start,goal)
		for i in cells.size()-1:
			var expected:=cells.size()-1
			while expected>i+1 and not sim.movement.line_clear(sim.nav,cells[i],cells[expected]): expected-=1
			agree=agree and sim.movement.farthest_visible(sim.nav,cells,i)==expected
			bends+=int(expected<cells.size()-1)
	check(agree and bends>100,"ray cache matches a full walk")

# CD 0xFE14 retries until neither hull is between cells.
func test_swap_waits(mover:int):
	var sim:=field()
	var actor:=sim.spawn(35,0,ORIGIN,"Switcher")
	var other:=sim.spawn(33,0,ORIGIN+Vector2(96,0),"Explorer")
	actor.readiness=Sim.State.READY
	var ship:Sim.Unit=[actor,other][mover]
	sim.movement.move_order([ship],ship.pos+Vector2(0,240),false,{})
	ship.attack_delay=1
	sim.step_units()
	var cell:=ship.committed_pos
	var still:Sim.Unit=[other,actor][mover]
	var place:=still.pos
	check(ship.moving and sim.commands.switch_places(actor,other),"swap accepted during a step %d"%mover)
	check(still.pos==place and ship.moving and actor.readiness==Sim.State.READY and sim.battle.fx.transits.is_empty(),"swap waits for the step %d"%mover)
	var ticks:=0
	while sim.battle.fx.transits.is_empty() and ticks<40:
		sim.step_units()
		sim.battle.update()
		ticks+=1
	check(ticks>0 and still.pos==cell and ship.pos==place,"swap uses the reached cell %d"%mover)
	check(ship.course.is_empty() and actor.readiness<Sim.State.READY and not sim.battle.targets.has(actor),"swap completes once %d"%mover)

func test_swap_cancel():
	var sim:=field()
	var actor:=sim.spawn(35,0,ORIGIN,"Switcher")
	var other:=sim.spawn(33,0,ORIGIN+Vector2(96,0),"Explorer")
	actor.readiness=Sim.State.READY
	sim.movement.move_order([other],other.pos+Vector2(0,240),false,{})
	other.attack_delay=1
	sim.step_units()
	sim.commands.switch_places(actor,other)
	sim.selected.assign([actor])
	sim.commands.halt()
	for i in 40:
		sim.step_units()
		sim.battle.update()
	check(actor.pos==ORIGIN and sim.battle.fx.transits.is_empty(),"new order cancels a waiting swap")

# CD 0xFE30 clears +4 of every other ship and leaves its gun and route alone.
func test_swap_drops_pursuit():
	var sim:=field()
	var actor:=sim.spawn(35,0,ORIGIN,"Switcher")
	var other:=sim.spawn(33,0,ORIGIN+Vector2(96,0),"Explorer")
	var bystander:=sim.spawn(33,0,ORIGIN+Vector2(0,960),"Explorer")
	actor.readiness=Sim.State.READY
	var hunters:Array[Sim.Unit]=[]
	for i in 3:
		var hunter:=sim.spawn(14,2,ORIGIN+Vector2(960,i*96),"Spreadfire")
		sim.battle.set_pursuit(hunter,[actor,other,bystander][i])
		sim.battle.targets[hunter]=[actor,other,bystander][i]
		hunter.course=PackedVector2Array([hunter.pos+Vector2(24,0)])
		hunters.append(hunter)
	check(sim.commands.switch_places(actor,other) and actor.pos==ORIGIN+Vector2(96,0) and other.pos==ORIGIN,"idle hulls swap at once")
	check(not sim.battle.pursuit.has(hunters[0]) and not sim.battle.pursuit.has(hunters[1]) and sim.battle.pursuit.get(hunters[2])==bystander,"swap drops pursuit of both hulls only")
	check(sim.battle.targets.get(hunters[0])==actor and sim.battle.targets.get(hunters[1])==other and hunters.all(func(u): return u.course.size()==1),"gun locks and routes survive the swap")

# CD tests neither charge nor distance at the click, the order or the swap.
func test_swap_across_map():
	var sim:=field()
	var actor:=sim.spawn(35,0,ORIGIN,"Switcher")
	var other:=sim.spawn(33,0,Vector2(3503,2400),"Explorer")
	actor.readiness=-50
	check(sim.commands.switch_places(actor,other) and actor.pos==Vector2(3503,2400) and other.pos==ORIGIN,"uncharged swap across the map")
	check(actor.readiness==mini(Sim.State.READY,actor.stats[8]),"swap restarts the charge")
	check(sim.commands.switch_places(actor,other) and actor.pos==ORIGIN,"next swap needs no charge")
	var enemy:=sim.spawn(33,2,ORIGIN+Vector2(96,0),"Enemy")
	check(not sim.commands.switch_places(actor,enemy) and actor.pos==ORIGIN,"enemy hull is refused")

# Exact CD 0x20622 routes, including the ones that stop at a wall.
func test_cd_routes():
	var sims:={}
	var routes:=0
	var flights:=0
	var clicks:=0
	var rescued:=0
	for line in FileAccess.get_file_as_string("res://tests/cd_routes.txt").strip_edges().split("\n"):
		var row:=line.split_floats(" ")
		var id:=int(row[0])
		if not sims.has(id): sims[id]=Sim.new(id)
		var cells:Array[Vector2i]=[Vector2i(row[1],row[2])]
		for i in range(5,row.size(),2):
			var corner:=Vector2i(row[i],row[i+1])
			while cells[-1]!=corner: cells.append(cells[-1]+(corner-cells[-1]).sign())
		var planner:=Planner.new(sims[id].nav,Vector2i(2,2))
		if planner.route(cells[0],Vector2i(row[3],row[4]))==cells: routes+=1
		else: check(false,"CD route "+line.left(60))
		if flown(sims[id],cells,Vector2i(row[3],row[4])): flights+=1
		else: check(false,"computer flight "+line.left(60))
		var goal:=Vector2i(row[3],row[4])
		var clicked:=click_route(sims[id],cells[0],goal)
		if covers(cells[-1],goal): clicks+=int(clicked==cells)
		else: rescued+=int(covers(clicked[-1],goal))
	check(routes==61,"%d CD routes match"%routes)
	check(flights==61,"%d computer flights match"%flights)
	# The player gets an ordinary search only where CD gives up.
	check(clicks+rescued==61 and rescued>0,"%d player clicks follow CD, %d more arrive anyway"%[clicks,rescued])

func covers(cell:Vector2i,goal:Vector2i) -> bool:
	return Rect2i(cell+Vector2i.UP,Vector2i(2,2)).has_point(goal)

func click_route(sim:Sim,start:Vector2i,goal:Vector2i) -> Array[Vector2i]:
	sim.units.assign(sim.units.filter(func(u): return u.kind>=44))
	var ship:=sim.spawn(14,0,sim.nav.get_point_position(start),"Spreadfire")
	sim.movement.route([ship],sim.nav.get_point_position(goal),{},Sim.Movement.Route.CLICK)
	var cells:Array[Vector2i]=[start]
	for point in ship.course: cells.append(sim.cell_at(point))
	return cells

# A computer ship reserves the same cells one by one. It waits at a wall
# where the CD route ends instead of finding another way.
func flown(sim:Sim,cells:Array[Vector2i],goal:Vector2i) -> bool:
	sim.units.assign(sim.units.filter(func(u): return u.kind>=44))
	var ship:=sim.spawn(14,2,sim.nav.get_point_position(cells[0]),"Spreadfire")
	sim.movement.pursue(ship,sim.nav.get_point_position(goal))
	var visited:Array[Vector2i]=[cells[0]]
	for tick in cells.size()*24+20:
		sim.movement.move_ship(ship)
		var cell:=sim.cell_at(ship.committed_pos)
		if cell!=visited[-1]: visited.append(cell)
		if visited.size()==cells.size() and not ship.moving: break
	return visited==cells

func _initialize():
	test_blocked_raid(0)
	test_blocked_raid(99)
	test_raid_between_cells()
	test_foreign_academy()
	test_school_wait()
	test_scan_and_fire()
	test_player_timeout()
	test_route_cache()
	test_crowd()
	test_visible_bend()
	for mover in 2: test_swap_waits(mover)
	test_swap_cancel()
	test_swap_drops_pursuit()
	test_swap_across_map()
	test_cd_routes()
	test_group_orders()
	test_firing_retreat()
	test_support_raid()
	test_repair_detour()
	test_turn_back()
	print("Orders: ",checks," checks, ",failures," failures")
	quit(1 if failures or checks!=99 else 0)
