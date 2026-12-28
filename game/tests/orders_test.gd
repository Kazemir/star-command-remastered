extends SceneTree

# Small independent scenarios at the boundary between orders, movement and fire.
const Sim=preload("res://scripts/mission.gd")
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

# CODE-03 characterizes the port until the CD counter is verified.
func test_blocked_raid(ticks:int):
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	ship.campaign_tag=3
	var flagship:=sim.spawn(6,0,Vector2(1463,480),"Flagship")
	for dir in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
		sim.spawn(14,0,ORIGIN+dir*48,"Blocker")
	sim.enemy_ai.direct(sim,ship,{})
	check(sim.battle.pursuit.get(ship)==flagship,"initial raid")
	for i in ticks: sim.movement.move_ship(ship)
	var base:=sim.spawn(70,0,Vector2(503,1103),"Base")
	sim.enemy_ai.direct(sim,ship,{})
	check(sim.battle.pursuit.get(ship)==base and ship.waiting==ticks and ship.course.size()==26,"retarget after %d blocks"%ticks)
	sim.movement.move_ship(ship)
	if ticks==99:
		check(ship.waiting==0 and ship.course.is_empty() and not sim.battle.pursuit.has(ship) and not sim.battle.goal_cells.has(ship),"CODE-03 timeout after retarget")
	else:
		check(ship.waiting==1 and ship.course.size()==26 and sim.battle.pursuit.get(ship)==base,"fresh order survives first block")

# CODE-04 is synthetic. A living player flagship has strategic priority.
func test_foreign_academy():
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	ship.campaign_tag=3
	var school:=sim.spawn(59,0,Vector2(503,1103),"Academy")
	sim.enemy_ai.direct(sim,ship,{})
	check(ship.academy_target==school,"CODE-04 fallback by kind")
	if ship.academy_target: sim.enemy_ai.advance_to_academy(sim,ship)
	check(not ship.academy_target and ship.refresh_order and not sim.battle.pursuit.has(ship),"foreign school rejected")
	var flagship:=sim.spawn(6,0,Vector2(1463,480),"Flagship")
	sim.enemy_ai.direct(sim,ship,{})
	check(sim.battle.pursuit.get(ship)==flagship and not ship.refresh_order,"flagship prevents fallback")

func test_school_wait():
	for attempt in [14,15,79,80,99,100]:
		var sim:=field()
		var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
		var school:=sim.spawn(59,2,Vector2(503,1103),"Academy")
		ship.academy_target=school
		ship.academy_goal=Vector2i((school.hull_anchor()/Sim.CELL).floor())
		ship.waiting=attempt-1
		sim.enemy_ai.advance_to_academy(sim,ship)
		check((ship.academy_delay>0)==(attempt in [15,80]),"school replan %d"%attempt)
		check(ship.waiting==attempt%100 and (ship.academy_target==school)==(attempt<100),"school timeout %d"%attempt)

func test_scan_and_fire():
	var sim:=field()
	var gun:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	var enemy:=sim.spawn(33,0,ORIGIN+Vector2(96,0),"Explorer")
	gun.readiness=Sim.State.READY
	sim.battle.rescan[gun]=true
	sim.battle.update()
	check(sim.battle.targets.get(gun)==enemy and sim.battle.pursuit.get(gun)==enemy,"scan establishes both links")
	check(not sim.battle.heat.has(gun) and not sim.battle.rescan.has(gun),"first scan consumes request without firing")
	sim.battle.update()
	check(sim.battle.heat.get(gun)==5,"second tick fires")
	sim.battle.send_home(gun)
	check(not sim.battle.targets.has(gun) and not sim.battle.pursuit.has(gun) and not sim.battle.goal_cells.has(gun) and sim.battle.heat.get(gun)==5,"retreat preserves heat")

func test_player_timeout():
	var sim:=field()
	var ship:=sim.spawn(14,0,ORIGIN,"Spreadfire")
	var target:=sim.spawn(14,2,ORIGIN+Vector2(960,0),"Target")
	sim.battle.focus(ship,target)
	ship.waiting=99
	ship.course.append(ORIGIN+Vector2(24,0))
	check(sim.movement.blocked_step(ship)==Sim.Unit.Wait.EXPIRED and ship.course.is_empty(),"player path expires")
	check(sim.battle.pursuit.get(ship)==target and sim.battle.goal_cells.get(ship)==sim.cell_at(target.pos),"player keeps destination")

# The route grids hold terrain, buildings and solinite, never ships.
func test_route_cache():
	var sim:=field()
	var ship:=sim.spawn(14,2,ORIGIN,"Spreadfire")
	var tower:=sim.spawn(53,2,ORIGIN+Vector2(480,0),"Tower")
	sim.movement.rebuild_paths()
	var cell:=sim.cell_at(tower.pos)
	sim.movement.region_for(sim.cell_at(ship.pos))
	sim.resolve_effect(ship,PackedInt32Array([200,0,0,0,0,0,0,0]),0)
	check(not ship.alive and not sim.movement.regions.is_empty(),"ship loss keeps cached regions")
	check(sim.nav.is_point_solid(cell),"tower blocks its cell")
	sim.resolve_effect(tower,PackedInt32Array([0,0,0,0,0,0,200,0]),0)
	check(tower.owner==0 and not sim.movement.regions.is_empty(),"capture keeps cached regions")
	sim.resolve_effect(tower,PackedInt32Array([200,0,0,0,0,0,0,0]),0)
	check(not tower.alive and sim.movement.regions.is_empty() and not sim.nav.is_point_solid(cell),"destroyed tower opens its cells")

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

func _initialize():
	test_blocked_raid(0)
	test_blocked_raid(99)
	test_foreign_academy()
	test_school_wait()
	test_scan_and_fire()
	test_player_timeout()
	test_route_cache()
	test_visible_bend()
	print("Orders: ",checks," checks, ",failures," failures")
	quit(1 if failures or checks!=32 else 0)
