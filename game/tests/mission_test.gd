extends SceneTree
const Mission=preload("res://scripts/mission.gd")
const Fx=preload("res://scripts/fx.gd")
var m=Mission.new()
var failures:=0
var clipped:=false

# One tick of the flagship alone: its slot in the gun pass, then charging
# and the shuttles.
func harvest(sim,flagship=null):
	for u in sim.units.filter(func(u): return u==flagship if flagship else u==sim.mother or (u.kind==6 and sim.sector_id and u.owner>1)):
		sim.mining.work(u)
		if u.readiness<10: u.recharge(sim.rng.randi())
	sim.mining.fly()

func check(result:bool, case:String):
	if not result:
		printerr("FAIL  ",case)
		failures+=1
	else: print("OK  ",case)

func run_for(seconds:float):
	for i in roundi(seconds*60):
		m.tick(1.0/60)
		for ship in [m.mother]+m.explorers:
			var hull:Rect2=ship.reserved
			var first:=Vector2i((hull.position/Mission.CELL).floor())
			var last:=Vector2i(((hull.end-Vector2.ONE*0.001)/Mission.CELL).floor())
			for y in range(first.y,last.y+1):
				for x in range(first.x,last.x+1):
					if Vector2i(x,y) in m.terrain_solid: clipped=true
			for station in m.units:
				if (station.kind>=50 or station.kind==Mission.Kind.PACK) and hull.intersects(station.bounds): clipped=true
				if station.mobile and station!=ship and hull.intersects(station.reserved): clipped=true

func test_burst_orders():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.rng.seed=1234
	sim.units.clear()
	sim.terrain_solid.clear()
	var gun:=sim.spawn(14,0,Vector2(503,480),"Spreadfire")
	var enemy:=sim.spawn(33,2,Vector2(599,480),"Explorer")
	sim.movement.rebuild_paths()
	sim.commands.select_unit(gun)
	sim.commands.order(enemy.pos)
	var volleys:Array[int]=[]
	for tick in 120:
		sim.tick(Mission.STEP_DT)
		if sim.battle.shots.any(func(s): return s.source==gun):
			volleys.append(tick)
			if volleys.size()==11:
				sim.commands.order(enemy.pos)
				sim.commands.order(enemy.pos,true)
				sim.commands.halt()
				sim.commands.order(gun.pos+Vector2(0,96))
				sim.commands.order(enemy.pos)
				check(gun.heat==55 and gun.cooling,"Spreadfire orders preserve burst heat")
			if volleys.size()==12: break
		sim.battle.shots.clear()
	check(volleys.size()==12 and volleys[11]-volleys[10]==55,"Spreadfire waits 55 ticks after repeated attack")
	sim.resolve_effect(gun,PackedInt32Array([0,0,0,0,0,0,200,0]),2); sim.settle_units()
	check(gun.owner==2 and gun.heat==5 and not sim.battle.pursuit.has(gun),"capture retains heat and cancels pursuit")
	sim.resolve_effect(gun,PackedInt32Array([200,0,0,0,0,0,0,0]),0); sim.settle_units()
	check(not gun.alive and gun.heat==0 and not gun.cooling,"destroyed Spreadfire releases weapon state")

func test_close_attack():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.terrain_solid.clear()
	var scout:=sim.explorers[0]
	sim.units.assign([scout])
	scout.pos=Vector2(503,480)
	var enemy:=sim.spawn(33,2,scout.pos+Vector2(96,0),"Explorer")
	sim.movement.rebuild_paths()
	sim.commands.select_unit(scout)
	check(sim.commands.order(enemy.pos) and scout.attack_delay==0 and scout.course.is_empty(),"ordinary attack holds position at 96 px")
	check(sim.commands.order(enemy.pos,true) and scout.attack_delay==0 and not scout.convoy and not scout.course.is_empty(),"Shift attack closes inside range without forming a column")
	scout.readiness=Mission.State.READY
	scout.heading=PI/2
	sim.movement.move_ship(scout)
	sim.battle.update()
	check(sim.battle.shots.any(func(s): return s.source==scout and s.target==enemy) and scout.moving,"fire at selected target while closing")
	for tick in 80:
		sim.movement.move_ship(scout)
		sim.battle.follow(scout)
	check(enemy.pos-scout.pos==Vector2(48,0) and not scout.moving,"two 46 px hulls stop on adjacent footprints")
	# 0xB6D5 makes the ship's own tile the goal after 100 blocked ticks, so
	# even one cell of displacement leaves the target two cells away.
	for tick in 100:
		sim.movement.move_ship(scout)
		if not scout.under_way: break
	check(not scout.under_way and sim.battle.pursuit.get(scout)==enemy,"close attack gives up the step and keeps the target")
	enemy.pos.x+=24
	for tick in 900:
		sim.battle.guide_pursuit(scout)
		sim.movement.move_ship(scout)
	check(enemy.pos-scout.pos==Vector2(48,0),"close attack follows a displaced target")
	check(sim.commands.order(enemy.pos) and scout.course.is_empty() and not scout.close_attack,"plain attack cancels closing")
	sim.commands.order(enemy.pos,true)
	sim.commands.halt()
	check(not scout.close_attack and not sim.battle.pursuit.has(scout),"halt cancels close attack")
	for y in Mission.GRID.y: sim.terrain_solid[Vector2i(sim.cell_at(scout.pos).x+2,y)]=true
	sim.movement.rebuild_paths()
	check(sim.commands.order(enemy.pos,true) and not scout.moving and sim.battle.acquire(scout)==enemy,"blocked approach retains firing target")
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	sim.commands.order(enemy.pos,true)
	sim.units.erase(enemy)
	sim.battle.follow(scout)
	check(not scout.close_attack and scout.course.is_empty(),"lost target stops closing")

func test_halt_ownership():
	var sim:=Mission.new()
	var friend:=sim.explorers[0]
	var enemy:=sim.spawn(9,3,Vector2(100,100),"ComDroid")
	for ship in [friend,enemy]:
		ship.course.append(ship.pos+Vector2(24,0))
		ship.moving=true
		sim.battle.focus(ship,friend if ship==enemy else enemy)
	enemy.cooling=true
	sim.commands.select_unit(enemy)
	sim.commands.halt()
	check(sim.selected==[enemy] and enemy.moving and enemy.cooling,"inspect enemy without stopping or resetting fire")
	sim.selected.append(friend)
	sim.commands.halt()
	check(sim.battle.pursuit.get(enemy)==friend and enemy.course.size()==1 and enemy.moving,"halt leaves hostile pursuit intact")
	check(not sim.battle.pursuit.has(friend) and friend.course.size()==1 and friend.moving,"halt keeps the committed friendly step")
	var stop:=friend.committed_pos
	for tick in 12: sim.movement.move_ship(friend)
	check(friend.pos==stop and not friend.moving and friend.course.is_empty(),"halt ends on the reserved cell")

func test_control_groups():
	var sim:=Mission.new()
	sim.terrain_solid.clear()
	sim.units.clear()
	sim.movement.rebuild_paths()
	var fleet:Array[Mission.Unit]=[]
	for i in 150:
		fleet.append(sim.spawn(33,0,Vector2(500+i%15*48,600+floori(i/15.0)*48),"Scout"))
	sim.selected.assign(fleet)
	check(sim.commands.save_group(0),"save fleet without DOS cap")
	sim.selected.assign(fleet.slice(100))
	sim.selected.append(sim.mother)
	sim.commands.save_group(1)
	sim.selected.clear()
	check(sim.commands.recall_group(0) and sim.selected==fleet,"all 150 members in order")
	check(sim.commands.order(Vector2(2303,1440)),"large fleet accepts move")
	# CD queues the same tile for everyone, with a delay of 1..4 ticks.
	check(fleet.all(func(u): return u.destination==fleet[0].destination and u.attack_delay in [1,2,3,4]),"150 ships share one destination tile")
	sim.commands.recall_group(1,true)
	check(sim.selected.size()==151 and sim.selected.back()==sim.mother,"merge groups without duplicates")
	sim.commands.select_unit(sim.academy)
	check(not sim.commands.save_group(0) and sim.control_groups[0]==fleet,"station cannot overwrite ships")
	check(not sim.commands.recall_group(2) and sim.selected==[sim.academy],"empty recall preserves selection")
	sim.commands.recall_group(1,true)
	check(sim.selected==sim.control_groups[1],"replace inspected station before merge")
	sim.resolve_effect(fleet[101],PackedInt32Array([200,0,0,0,0,0,0,0]),2); sim.settle_units()
	sim.resolve_effect(fleet[102],PackedInt32Array([0,0,0,0,0,0,200,0]),2); sim.settle_units()
	check(fleet[102].owner==2 and sim.control_groups[0].size()==148 and sim.control_groups[1].size()==49,"death and capture remove members from every group")
	sim.selected.clear()
	check(sim.commands.save_group(1) and not sim.commands.recall_group(1),"clear slot with empty selection")

func test_group():
	var original=m
	m=Mission.new()
	m.commands.group(true)
	var goal:=Vector2(431,240)
	check(m.commands.order(goal),"group rounds Academy")
	run_for(22)
	var arrived:=true
	for scout in m.explorers:
		if not scout.course.is_empty() or scout.pos.distance_to(goal)>100: arrived=false
	check(arrived,"open field regroup")
	for i in 4:
		m.explorers[i].pos=Vector2(263+i*48,216)
		m.explorers[i].course.clear()
	for i in 15: m.explorers[0].gain_credit(true)
	check(m.commands.order(Vector2(671,216),true),"Shift convoy order")
	run_for(18)
	var line:=true
	for i in 4:
		if m.explorers[i].pos!=Vector2(503+i*48,216): line=false
	check(line,"convoy holds order at 48 px spacing")
	var a=m.explorers[0]
	var b=m.explorers[1]
	a.pos=Vector2(287,216)
	b.pos=Vector2(527,216)
	m.commands.select_unit(a)
	m.commands.order(Vector2(575,216))
	m.commands.select_unit(b)
	m.commands.order(Vector2(239,216))
	run_for(16)
	check(a.pos.x>b.pos.x and a.course.is_empty() and b.course.is_empty(),"opposing ships pass")
	m=original

func test_demolition():
	var sim:=Mission.new()
	var school:=sim.academy
	var base:=sim.owned(73)
	var enemy:=sim.units.filter(func(u): return u.kind>=50 and u.owner!=0).front() as Mission.Unit
	for u in [sim.mother,sim.explorers[0],enemy,sim.find_type(44)]:
		sim.commands.destroy(u); sim.settle_units()
		check(u in sim.units and u.alive,"protect non-building or foreign target %s"%u.kind)
	sim.commands.select_unit(school)
	sim.commands.destroy(school); sim.settle_units()
	check(not school.alive and school not in sim.units and school not in sim.schools and sim.selected.is_empty(),"one click removes academy and stops training")
	sim.commands.destroy(base); sim.settle_units()
	check(not base.alive and sim.owned(73)==null and sim.construction.charge_period()==37,"remove unselected base and recalculate production")
	var fx=sim.battle.fx.destruction
	check(fx.blasts.size()==24 and fx.fragments.size()==72,"demolition of academy and main base")
	check(fx.fragments[0].pos==school.pos-Vector2(11,0),"academy debris anchor")
	for i in range(8,24,4):
		var b=fx.blasts[i]
		check(b.effect==119 and b.delay in [0,1] and b.frame>=1 and b.frame<=7,"secondary base fireball %d"%i)

func test_destruction():
	var sim:=Mission.new()
	var fx=sim.battle.fx.destruction
	fx.rng.seed=1234
	var damage:=PackedInt32Array([200,0,0,0,0,0,0,0])
	sim.resolve_effect(sim.find_type(44),damage,0); sim.settle_units()
	check(not fx.active(),"no ship explosion on solinite")
	var droid:=sim.spawn(42,0,Vector2(400,200),"")
	sim.resolve_effect(droid,damage,1); sim.settle_units()
	check(fx.fragments.is_empty() and fx.blasts.size()==1 and fx.blasts[0].effect==120,"droid single small blast")
	for i in 12: fx.advance()
	check(fx.blasts[0].frame==13,"last visible explosion frame")
	fx.advance()
	check(not fx.active(),"droid blast expires")
	var carrier:=sim.spawn(40,2,Vector2(600,280),"")
	var state:=sim.rng.state
	fx.spawn(carrier.kind,carrier.owner,carrier.bounds)
	check(sim.rng.state==state and fx.blasts.size()==4 and fx.fragments.size()==12,"carrier explosion without combat RNG changes")
	check(fx.blasts[0].pos==carrier.pos-Vector2(32,32) and fx.fragments.all(func(f): return f.row>=12 and f.row<18),"carrier centre and debris colour")
	for i in 4:
		var b=fx.blasts[i]
		check(b.effect==[119,118,120,121][i] and b.delay>=i*2 and b.delay<=i*4,"DOS explosion order and delay %d"%i)
	for i in 25: fx.advance()
	check(not fx.active(),"last delayed blast expires")
	sim.resolve_effect(sim.mother,damage,1); sim.settle_units()
	var before:=sim.time
	sim.tick(0.1)
	check(sim.finished and fx.active() and fx.blasts[0].frame==3,"flagship explosion continues after defeat")
	sim.tick(2.0)
	check(not fx.active() and sim.time==before,"defeat animation finishes without advancing gameplay")

func test_salvage():
	var sim:=Mission.new()
	sim.mineral_rng.seed=99
	sim.rng.seed=1234
	sim.resources.clear()
	var stock:=sim.stock.duplicate()
	sim.commands.destroy(sim.academy); sim.settle_units()
	check(sim.stock==stock and sim.resources.size()==2,"demolition leaves two pickups without refund")
	for i in 400:
		sim.step_units()
		harvest(sim)
		if not sim.shuttles.is_empty() and sim.shuttles[0].cargo!=null: break
	check(not sim.shuttles.is_empty() and sim.shuttles[0].cargo!=null and sim.stock==stock,"salvage in flight is not spendable")
	for i in 400:
		sim.step_units()
		harvest(sim)
		if sim.resources.is_empty() and sim.shuttles.is_empty(): break
	stock[106]+=2
	stock[103]+=1
	check(sim.stock==stock and sim.resources.is_empty() and sim.shuttles.is_empty(),"academy delivery gives two solinite and one crystal")
	var totals:={}
	for kind in [54,51,52,53,33,20,6]:
		var u:=sim.find_type(kind)
		var before:=sim.resources.size()
		sim.resolve_effect(u,PackedInt32Array([200,0,0,0,0,0,0,0]),-1); sim.settle_units()
		var expected:=0 if kind==20 else (25 if kind==6 else 2)
		check(sim.resources.size()==before+expected,"combat pickup count %d"%kind)
	for point in sim.resources:
		var code:int=sim.resources[point].code
		totals[code]=totals.get(code,0)+sim.resources[point].quantity
	check(totals=={106:20,104:16,102:16,105:16,103:17},"race-specific wrecks and flagship amounts")
	check(sim.stock==stock,"combat never credits stock immediately")

func test_components():
	var field:=Mission.new()
	var parts:=[field.commands,field.construction,field.movement,field.mining,field.training]
	check(parts.all(func(part): return part.sim!=m and part.sim.movement==parts[2]),"each component uses its own mission")
	field.commands.group(false)
	check(m.commands.reply_count==0 and field.nav!=m.nav,"orders and grids isolated between missions")
	field=null
	check(parts.all(func(part): return part.sim==null),"components do not retain discarded mission")

func test_landing_plan():
	var field:=Mission.new()
	var direct:=Mission.Movement.LandingPlan.new(field.nav,false)
	var indexed:=Mission.Movement.LandingPlan.new(field.nav,true)
	var valid:=true
	for anchor in [Vector2i.ZERO,Vector2i(74,49),Mission.GRID-Vector2i.ONE]:
		var origin:=field.nav.get_point_position(anchor)
		for size in [Vector2(23,23),Mission.SHIP,Vector2(92,46),Vector2(144,144)]:
			var area:=Rect2(origin+Vector2(23,-11.5)-size/2,size)
			direct.reserve(area)
			indexed.reserve(area)
			for y in range(-6,7):
				for x in range(-6,7):
					var cell:Vector2i=anchor+Vector2i(x,y)
					if field.nav.is_in_boundsv(cell) and direct.available(cell)!=indexed.available(cell):
						valid=false
	check(valid,"indexed destinations match rectangle checks at map edges and for mixed hulls")
	var fresh:=Mission.Movement.LandingPlan.new(field.nav,true)
	check(fresh.available(Vector2i(74,49)) and not indexed.available(Vector2i(74,49)),"destination reservations expire with each order")

func test_hull_masks():
	var field:=Mission.new()
	var grid:=field.nav
	var valid:=true
	var center:=grid.get_point_position(Vector2i(16,16))
	for width in [23,46,92,144]:
		for offset in [Vector2(23,0),Vector2(22.5,-11.5),Vector2(-24,17.25)]:
			var obstacle:=Rect2(center+offset,Vector2(width,width))
			grid.fill_solid_region(grid.region,false)
			field.movement.mask_hull(grid,Mission.SHIP,obstacle)
			for y in range(12,26):
				for x in range(12,26):
					var cell:=Vector2i(x,y)
					var hull:=Rect2(grid.get_point_position(cell)-Mission.SHIP/2,Mission.SHIP)
					if grid.is_point_solid(cell)!=obstacle.intersects(hull): valid=false
	check(valid,"navigation mask matches hull overlap including flush edges")

func test_cell_release():
	for indexed in [false,true]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		sim.movement.rebuild_paths()
		var front:=sim.spawn(33,0,Vector2(503,480),"")
		var back:=sim.spawn(33,0,Vector2(455,480),"")
		if indexed:
			for i in sim.movement.INDEX_THRESHOLD:
				sim.spawn(33,0,Vector2(503+i*48,960),"")
		front.course.append(Vector2(527,480))
		back.course.append(Vector2(479,480))
		back.convoy=true
		sim.step_units()
		check(front.moving and back.moving and not front.reserved.intersects(back.reserved),"following ship enters freed cells on same tick, indexed=%s"%indexed)
		check(front.bounds.intersects(back.reserved) and sim.movement.step_blocker(back,front.committed_pos)==front,"only the new cells block a step")
		var cell:=front.committed_pos
		check(sim.movement.route([front],Vector2(503,360)) and front.moving and front.committed_pos==cell,"new order preserves committed step")
		sim.selected.assign([front])
		sim.commands.halt()
		for tick in 12: sim.step_units()
		check(front.pos==cell and back.pos==Vector2(479,480) and front.course.is_empty(),"halt cannot reclaim a vacated cell")

func test_traffic():
	var sim:=Mission.new()
	sim.units.clear()
	sim.terrain_solid.clear()
	var movement:=sim.movement
	movement.rebuild_paths()
	var a:=sim.spawn(33,0,Vector2(72,480),"")
	var b:=sim.spawn(33,0,Vector2(144,480),"")
	var first:=sim.spawn(33,0,Vector2(311,480),"")
	var second:=sim.spawn(33,0,Vector2(239,480),"")
	for i in movement.INDEX_THRESHOLD:
		sim.spawn(33,0,Vector2(503+i*48,960),"")
	movement.begin_step()
	check(movement.step_blocker(b,first.pos)==first,"bucket traversal respects fleet order")
	movement.end_step()
	a.course.append(a.pos+Vector2(24,0))
	b.course.append(b.pos-Vector2(24,0))
	b.convoy=true
	sim.step_units()
	check(a.moving and not b.moving and b.waiting==1,"same tick sees newly reserved crossing")
	check(movement.reservations.is_empty() and movement.buckets.is_empty(),"discard spatial index before combat")
	var cell:=Vector2i(11,20)
	var rock:=cell+Vector2i.UP
	sim.nav.set_point_solid(rock)
	first.pos=sim.nav.get_point_position(cell)+Vector2(24,0)
	second.pos=first.pos-Vector2(48,0)
	first.course.append(first.pos+Vector2(96,0))
	movement.begin_step()
	movement.detour_path(first)
	movement.move_ship(first,2)
	check(first.moving and sim.nav.is_point_solid(cell),"departing ship leaves neighbour's overlapping mask")
	movement.end_step()
	check(not sim.nav.is_point_solid(cell) and sim.nav.is_point_solid(rock),"detour cleanup preserves static terrain")

func test_paths():
	var sim:=Mission.new()
	var origin:=Vector2i(20,14)
	var beyond:=Vector2i(61,22)
	check(sim.nav.get_id_path(origin,beyond).is_empty(),"three stations close the passage")
	sim.commands.destroy(sim.find_type(53)); sim.settle_units()
	check(sim.nav.get_id_path(origin,beyond).is_empty(),"upper station alone leaves no passage")
	sim.commands.destroy(sim.commands.point_unit(Mission.PASS,1)); sim.settle_units()
	check(not sim.nav.get_id_path(origin,beyond).is_empty(),"lower route opens")
	var beyond_pack:=Vector2(97.5,23.5)*Mission.CELL
	check(sim.commands.order(beyond_pack),"accept order beyond the solinite")
	for i in 4: sim.step_units()
	check(not sim.mother.course.is_empty() and sim.mother.course[-1].x<90*Mission.CELL,"flagship approaches the blocked solinite corridor")
	sim.terrain_solid.clear()
	sim.units.clear()
	sim.resources.clear()
	for y in Mission.GRID.y:
		if y!=14: sim.terrain_solid[Vector2i(24,y)]=true
	sim.movement.rebuild_paths()
	check(sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"24-pixel gap rejects 46-pixel hull")
	sim.terrain_solid.erase(Vector2i(24,13))
	sim.movement.rebuild_paths()
	check(not sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"48-pixel gap admits hull")
	var corner:=sim.nav.get_id_path(Vector2i(22,13),Vector2i(23,14))
	check(corner.size()==2,"CD diagonal checks only the landing footprint")

func test_blocked_orders():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.units.clear()
	sim.terrain_solid.clear()
	for y in Mission.GRID.y: sim.terrain_solid[Vector2i(40,y)]=true
	var scout:=sim.spawn(33,0,sim.nav.get_point_position(Vector2i(25,30)),"")
	var enemy:=sim.spawn(53,1,sim.nav.get_point_position(Vector2i(60,30)),"")
	sim.movement.rebuild_paths()
	sim.commands.select_unit(scout)
	var notices:=[]
	sim.notice.connect(func(message): notices.append(message))
	var beyond:=sim.nav.get_point_position(Vector2i(60,40))
	check(sim.commands.order(beyond),"accept order to separate region")
	for tick in 240: sim.step_units()
	check(sim.cell_at(scout.pos)==Vector2i(38,40) and scout.course.is_empty(),"46px hull stops against wall")
	check(sim.commands.order(enemy.pos) and sim.battle.pursuit.get(scout)==enemy,"attack behind wall keeps focus")
	for tick in 240: sim.step_units()
	check(sim.cell_at(scout.pos)==Vector2i(38,30),"approach unreachable attack from near side")
	check(notices.is_empty(),"blocked orders do not report a path error")
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	# CD stops when any part of the footprint covers the clicked tile.
	var tile_center:=(beyond/Mission.CELL).floor()*Mission.CELL+Vector2(12,12)
	check(sim.commands.order(beyond),"repeat order after opening the wall")
	for tick in 360: sim.step_units()
	check(scout.course.is_empty() and scout.bounds.has_point(tile_center),"reissuing after wall removal reaches the clicked tile")
	var edge:=Vector2(1,1)
	check(sim.commands.order(edge),"accept edge click")
	for tick in 900: sim.step_units()
	check(not scout.under_way and scout.bounds.has_point(edge+Vector2(11,11)),"edge click ends with the hull over the corner tile")

func test_basic_passing():
	for vertical in [false,true]:
		var sim:=Mission.new()
		var a:=sim.explorers[0]
		var b:=sim.explorers[1]
		sim.units.assign([a,b])
		sim.movement.rebuild_paths()
		var center:=Vector2i(32,15) if vertical else Vector2i(32,16)
		var axis:=Vector2i.DOWN if vertical else Vector2i.RIGHT
		var right:=Vector2i(-axis.y,axis.x)
		a.pos=sim.nav.get_point_position(center-axis*4)
		b.pos=sim.nav.get_point_position(center+axis*4)
		var end_a:=sim.nav.get_point_position(center+axis*7)
		var end_b:=sim.nav.get_point_position(center-axis*7)
		sim.movement.route([a],end_a)
		sim.movement.route([b],end_b)
		var clear:=true
		var passed:=false
		for i in 200:
			sim.step_units()
			if a.reserved.intersects(b.reserved): clear=false
			if sim.cell_at(a.pos)==center-axis+right and sim.cell_at(b.pos)==center+axis-right:
				passed=true
		check(clear and passed and a.pos==end_a and b.pos==end_b,"BASIC head-on along %s passes right and resumes both orders"%axis)

	# The preferred side may be blocked by a rock. Do not mirror into it.
	var field:=Mission.new()
	var ship:=field.explorers[0]
	var other:=field.explorers[1]
	field.units.assign([ship,other])
	field.terrain_solid[Vector2i(31,17)]=true
	field.movement.rebuild_paths()
	ship.pos=field.nav.get_point_position(Vector2i(31,16))
	other.pos=field.nav.get_point_position(Vector2i(33,16))
	ship.course.append(field.nav.get_point_position(Vector2i(39,16)))
	other.course.append(field.nav.get_point_position(Vector2i(25,16)))
	var path:=field.movement.detour_path(ship,other)
	check(path.size()>1 and field.cell_at(path[1])==Vector2i(31,15),"BASIC keeps clear left detour when right is blocked")

func test_basic_approach(tower:bool):
	var sim:=Mission.new()
	sim.battle.order_rng.seed=145402
	sim.rng.seed=1234
	for u in sim.units.duplicate():
		if u.kind==53: sim.commands.destroy(u); sim.settle_units()
	var start:=Vector2i(29,15)
	var goal:=Vector2i(57,23)
	var path:=Mission.Movement.grid_route(sim.nav,start,goal)
	check(not path.is_empty() and path[-1]==sim.nav.get_point_position(goal) and path.has(sim.nav.get_point_position(Vector2i(50,26))),"BASIC long route passes below the wall")
	sim.explored.fill(1)
	var target:=sim.find_type(44)
	if tower:
		sim.units.erase(target)
		target=sim.spawn(53,2,target.pos,"Missile Base")
		sim.movement.rebuild_paths()
	sim.selected.assign(sim.explorers)
	check(sim.commands.order(target.pos) and sim.battle.pursuit.size()==4,"BASIC four Explorer attack orders")
	# Match the four CD order timers in probe_combat.py.
	var starts:=sim.explorers.map(func(u): return u.pos)
	var delays:=sim.explorers.map(func(u): return u.attack_delay)
	check(delays==[12,15,14,13],"BASIC attack assigns a separate delay to each Explorer")
	# CD 0xB0F4 plans on the ship's own turn once its delay runs out.
	check(sim.explorers.all(func(u): return u.course.is_empty() and u.nav_goal.is_finite()),"BASIC attack order leaves planning to the movement pass")
	var departed:={}
	# CD fixture columns: tick, Explorer index, reserved anchor x and y.
	var steps:=PackedStringArray()
	var last:=starts.duplicate()
	var fired:={}
	var overlap_ticks:=0
	var clear:=true
	for tick in range(1,801):
		sim.tick(Mission.STEP_DT)
		var overlap:=false
		for i in sim.explorers.size():
			var u:=sim.explorers[i]
			if u.committed_pos!=last[i]:
				var c:=sim.cell_at(u.committed_pos)
				steps.append("%d %d %d %d"%[tick,i,c.x,c.y])
				last[i]=u.committed_pos
			if i not in departed and u.pos!=starts[i]: departed[i]=tick
			for j in i:
				var other:=sim.explorers[j]
				if u.reserved.intersects(other.reserved): clear=false
				if u.bounds.intersects(other.bounds): overlap=true
		if overlap: overlap_ticks+=1
		for shot in sim.battle.shots:
			if shot.source in sim.explorers and shot.target==target:
				var index:=sim.explorers.find(shot.source)
				if index not in fired: fired[index]=tick
		# Keep the target alive until the last ship has fired.
		sim.battle.shots.clear()
	check(departed=={0:13,1:16,2:15,3:14},"BASIC group starts on CD movement ticks")
	check(steps==FileAccess.get_file_as_string("res://tests/basic_fleet.txt").split("\n",false),"BASIC all 131 reserved steps match CD")
	check(overlap_ticks==61,"BASIC sprite rectangles overlap on the same number of ticks as CD")
	check(fired=={0:538,1:401,2:346,3:473},"BASIC all four first shots match CD ticks")
	check(sim.explorers.map(func(u): return sim.cell_at(u.pos).y)==[27,23,21,25],"BASIC four CD firing rows")
	var stopped:=sim.explorers.all(func(u): return u.course.is_empty() and sim.cell_at(u.pos).x==57 and sim.battle.in_range(u,target))
	check(clear and stopped and fired.size()==4,"BASIC four Explorers fire from distinct cells at CD firing boundary")

func test_building_approach(auto_scan:bool):
	for kind in [73,61]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		sim.battle.order_rng.seed=145402 if kind==73 else 321905
		var fleet:Array[Mission.Unit]=[]
		for cell in [Vector2i(30,50),Vector2i(70,50),Vector2i(50,30),Vector2i(50,70)]:
			fleet.append(sim.spawn(33,0,sim.nav.get_point_position(cell),""))
		var target:=sim.spawn(kind,2,Vector2.ZERO,"")
		target.pos=Vector2(1200,1223)+target.frame.size*Vector2(0.5,-0.5)
		sim.movement.rebuild_paths()
		sim.explored.fill(1)
		sim.selected.assign(fleet)
		check(sim.commands.order(target.pos),"four-sided attack on %d"%kind)
		var fired:={}
		for tick in range(1,201):
			# Hold the optional scans off, then force them on every tick.
			if auto_scan:
				for u in fleet: u.rescan=true
			sim.rng.seed=7
			sim.tick(Mission.STEP_DT)
			for shot in sim.battle.shots:
				var k:=fleet.find(shot.source)
				if k>=0 and k not in fired: fired[k]=[tick,sim.cell_at(shot.source.committed_pos)]
			sim.battle.shots.clear()
		var expected:=[[156,Vector2i(43,50)],[148,Vector2i(59,52)],[147,Vector2i(48,41)],[157,Vector2i(50,57)]]
		if kind==61:
			expected=[[159,Vector2i(42,46)],[158,Vector2i(58,51)],[141,Vector2i(52,42)],[150,Vector2i(52,58)]]
		if auto_scan:
			if kind==61:
				expected[0]=[147,Vector2i(41,46)]
				expected[2]=[133,Vector2i(52,41)]
			else:
				expected[1]=[113,Vector2i(62,52)]
				expected[2]=[112,Vector2i(48,38)]
		for k in fleet.size():
			var u:=fleet[k]
			check(fired.get(k)==expected[k] and u.course.is_empty() and sim.cell_at(u.pos)==expected[k][1],
				"CD building %d side %d first shot and stop"%[kind,k])

		# Remove the preferred target and offer two alternatives in list order.
		var scout:=fleet[0]
		sim.resolve_effect(target,PackedInt32Array([200,0,0,0,0,0,0,0]),0); sim.settle_units()
		sim.spawn(33,2,scout.pos+Vector2(100,0),"")
		var last:=sim.spawn(33,2,scout.pos+Vector2(180,0),"")
		# First Explorer draws 1, 9 and 0 modulo ten, as in probe_combat.py.
		for seed_value in [5,9]:
			sim.rng.seed=seed_value
			sim.battle.update()
			check(not sim.battle.targets.has(scout) and not sim.battle.pursuit.has(scout),"no forced scan after target loss")
		sim.rng.seed=2
		sim.battle.update()
		check(target not in sim.units and not sim.battle.pursuit.has(scout) and sim.battle.targets.get(scout)==last,
			"first scan after building destruction keeps last eligible target")

func test_obstructed_approach():
	# Rows are west, east, north, south. Each entry is [tick, anchor x, anchor y].
	var samples:={
		"wall":[[157,43,50],[148,59,52],[147,48,41],[157,50,57]],
		"east blocked":[[159,42,52],[158,58,51],[153,53,42],[150,51,58]],
		"surrounded":[[159,42,45],[153,58,50],[153,53,42],[152,53,58]],
		"redirect":[[159,42,46],[158,58,51],[141,52,42],[150,52,58]]}
	for scenario in samples:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		var fleet:Array[Mission.Unit]=[]
		for cell in [Vector2i(30,50),Vector2i(70,50),Vector2i(50,30),Vector2i(50,70)]:
			fleet.append(sim.spawn(33,0,sim.nav.get_point_position(cell),""))
		var kind:=73 if scenario=="wall" else 61
		var target:=sim.spawn(kind,2,Vector2.ZERO,"")
		target.pos=Vector2(1200,1223)+target.frame.size*Vector2(0.5,-0.5)
		match scenario:
			"wall":
				for y in range(46,53): sim.terrain_solid[Vector2i(37,y)]=true
			"east blocked":
				for y in range(47,52): sim.terrain_solid[Vector2i(52,y)]=true
			"surrounded":
				for x in range(49,53):
					for y in range(46,52):
						if x in [49,52] or y in [46,51]: sim.terrain_solid[Vector2i(x,y)]=true
			"redirect":
				var tower:=sim.spawn(53,2,sim.nav.get_point_position(Vector2i(30,30)),"")
				sim.movement.rebuild_paths()
				sim.explored.fill(1)
				sim.selected.assign([fleet[0]])
				sim.battle.order_rng.seed=145402
				check(sim.commands.order(tower.pos),"attack tower before changing target")
				for tick in 18: sim.step_units()
				check(fleet[0].moving and sim.cell_at(fleet[0].committed_pos)==Vector2i(30,49),"redirect during northbound step")
		sim.movement.rebuild_paths()
		sim.explored.fill(1)
		sim.selected.assign(fleet)
		sim.battle.order_rng.seed=145402 if kind==73 else 321905
		var reserved:=fleet[0].committed_pos
		check(sim.commands.order(target.pos) and fleet[0].committed_pos==reserved,"attack keeps committed step: "+scenario)
		var fired:={}
		var clear:=true
		for tick in range(1,201):
			sim.rng.seed=7
			sim.tick(Mission.STEP_DT)
			for u in fleet:
				var c:=sim.cell_at(u.committed_pos)
				if sim.nav.is_point_solid(c) or u.reserved.intersects(target.bounds): clear=false
				if u==fleet[0] and scenario=="wall" and tick in [85,97]:
					check(c==(Vector2i(37,54) if tick==85 else Vector2i(38,53)),"CD turn below wall at tick %d"%tick)
				if u==fleet[0] and scenario=="redirect" and tick in [14,15]:
					check(c==(Vector2i(30,49) if tick==14 else Vector2i(31,48)),"CD change of heading at tick %d"%tick)
			for shot in sim.battle.shots:
				var k:=fleet.find(shot.source)
				if k>=0 and k not in fired:
					var c:=sim.cell_at(shot.source.committed_pos)
					fired[k]=[tick,c.x,c.y] if shot.target==target else []
			sim.battle.shots.clear()
		check(clear and sim.nav.is_point_solid(Vector2i(50,50)),"planning leaves building solid: "+scenario)
		for k in fleet.size():
			var expected:Array=samples[scenario][k]
			var stop:=Vector2i(expected[1],expected[2])
			check(fired.get(k)==expected and fleet[k].course.is_empty() and sim.cell_at(fleet[k].pos)==stop,
				"CD %s side %d shot and stop %s"%[scenario,k,fired.get(k)])

func test_mixed_lane():
	var sim:=Mission.new()
	sim.units.clear()
	sim.terrain_solid.clear()
	for x in range(9,62):
		for y in [22,25]: sim.terrain_solid[Vector2i(x,y)]=true
	for x in [9,61]:
		for y in [23,24]: sim.terrain_solid[Vector2i(x,y)]=true
	sim.movement.rebuild_paths()
	var goals:={}
	var starts:={}
	for spec in [[40,24],[42,23],[37,21]]:
		var u:=sim.spawn(spec[0],0,Vector2.ZERO,"")
		var grid:=sim.movement.pursuit_grid(u.frame.size)
		u.pos=grid.get_point_position(Vector2i(spec[1],25-int(u.frame.size.y/23)))
		starts[u]=u.pos
		goals[u]=u.pos+Vector2.RIGHT*8*Mission.CELL
	check(sim.movement.route(sim.units,goals[sim.units[0]],goals),"mixed fleet accepts lane order")
	# CD 0xAE58 reserves the next cell on ticks 1, 25, 49, 73 and 97.
	for tick in 120:
		sim.step_units()
		var step:=floori(tick/24.0)
		for u in sim.units:
			var expected:Vector2=starts[u]+Vector2.RIGHT*(step+1)*Mission.CELL
			var speed:=1 if u.kind==40 else 2
			var pixels:=step*24+mini(24,(tick%24+1)*speed)
			if u.committed_pos!=expected or u.pos!=starts[u]+Vector2.RIGHT*pixels:
				check(false,"mixed lane CD position for kind %d at tick %d"%[u.kind,tick+1])
				return
	check(true,"mixed lane CD reservations and pixel positions for 120 ticks")

	for shift in [false,true]:
		for u in sim.units:
			u.pos=starts[u]
			u.stop_after_step()
		sim.selected.assign(sim.units)
		for x in [32,40]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"mixed lane click")
			for tick in 300: sim.step_units()
			for k in sim.units.size():
				var u:=sim.units[k]
				var expected:Vector2=starts[u]+Vector2.RIGHT*(x-27)*24
				check(u.course.is_empty() and u.pos==expected,"CD lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])

	# CD 0x2E4BD accepts both a click beyond a sealed wall and on it.
	for y in [23,24]: sim.terrain_solid[Vector2i(32,y)]=true
	sim.movement.rebuild_paths()
	for shift in [false,true]:
		for u in sim.units:
			u.pos=starts[u]
			u.stop_after_step()
		for x in [40,32]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"accept blocked lane click")
			for tick in 300: sim.step_units()
			for u in sim.units:
				check(u.pos==starts[u]+Vector2.RIGHT*96 and u.course.is_empty(),
					"CD sealed lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])
	for y in [23,24]: sim.terrain_solid.erase(Vector2i(32,y))

	# A wall with open ends must not send the followers around its outside.
	for x in range(36,62):
		for y in range(22,26): sim.terrain_solid.erase(Vector2i(x,y))
	for y in [23,24]: sim.terrain_solid.erase(Vector2i(9,y))
	sim.movement.rebuild_paths()
	for shift in [false,true]:
		for u in sim.units:
			u.course.clear()
			u.moving=false
			u.pos=starts[u]
		for x in [32,40]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"open lane click")
			# The CD run uses draw 1 for every order delay.
			for u in sim.units: u.attack_delay=0 if shift else 2
			for tick in 300: sim.step_units()
			for u in sim.units:
				# CD tries only the occupied target from the adjacent diagonal.
				var exit_cell:Vector2i={40:Vector2i(37,24),42:Vector2i(39,25),37:Vector2i(35,24)}[u.kind]
				var anchor:=Vector2i(((u.hull_anchor()-Vector2(0,23))/24).round())
				var arrived:bool=u.pos==starts[u]+Vector2.RIGHT*120 if x==32 else anchor==exit_cell
				check(arrived and not u.moving and not sim.movement.step_blocker(u,u.pos),
					"open lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])

	var droid:=sim.units[1]
	var diagonal:=droid.pos
	sim.units.erase(sim.units[0])
	sim.selected.assign([droid])
	# With the carrier gone the exact same tile must be reachable.
	check(sim.commands.order(Vector2(40,24)*24+Vector2(12,12)),"droid can take vacated tile")
	droid.attack_delay=1
	for tick in 12: sim.step_units()
	check(droid.pos==diagonal+Vector2(24,-24) and droid.course.is_empty(),"droid completes free diagonal")

func test_navigation_cd():
	for kind in [33,6,40,42]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		var u:=sim.spawn(kind,0,Vector2.ZERO,"")
		var span:=Vector2i(u.frame.size/23)
		var start:=Vector2i(50,50)
		var end:=start+Vector2i.ONE
		# Two rectangles of free cells joined only by a diagonal.
		for x in range(48,53+span.x):
			for y in range(48,53+span.y):
				var cell:=Vector2i(x,y)
				if not Rect2i(start,span).has_point(cell) and not Rect2i(end,span).has_point(cell):
					sim.terrain_solid[cell]=true
		sim.movement.rebuild_paths()
		var grid:=sim.movement.pursuit_grid(u.frame.size)
		u.pos=grid.get_point_position(start)
		var goal:=grid.get_point_position(end)
		check(sim.movement.route([u],goal) and u.course.size()==1,"diagonal-only channel %d"%kind)
		for tick in 32: sim.movement.move_ship(u)
		check(u.pos==goal and u.course.is_empty(),"diagonal landing %d"%kind)
		sim.terrain_solid[end+span-Vector2i.ONE]=true
		sim.movement.rebuild_paths()
		check(sim.movement.pursuit_grid(u.frame.size).is_point_solid(end),"corner of hull blocks landing %d"%kind)

	var field:=Mission.new(31)
	field.units.clear()
	field.terrain_solid.clear()
	field.movement.rebuild_paths()
	var line:=Mission.Movement.grid_route(field.nav,Vector2i(50,50),Vector2i(56,52))
	var cells:=[]
	for pos in line: cells.append(field.cell_at(pos)-Vector2i(50,50))
	check(cells==[Vector2i.ZERO,Vector2i(1,1),Vector2i(2,2),Vector2i(3,2),Vector2i(4,2),Vector2i(5,2),Vector2i(6,2)],"CD direct path finishes on the long axis")
	var pilot:=field.spawn(14,2,Vector2(503,480),"")
	pilot.computer_pilot=true
	var obstacle:=field.spawn(42,0,Vector2(539.5,515.5),"")
	var straight:=PackedVector2Array([pilot.pos+Vector2(24,24),pilot.pos+Vector2(48,48)])
	pilot.course=straight.duplicate()
	field.movement.move_ship(pilot)
	check(pilot.course[0]==Vector2(503,504),"computer tries clockwise first")
	pilot.pos=Vector2(503,480)
	pilot.moving=false
	pilot.course=straight.duplicate()
	pilot.previous_cell=Vector2(503,504)
	field.movement.move_ship(pilot)
	check(pilot.course[0]==Vector2(527,480),"skip previous cell, take counterclockwise step")

	# Close the two-cell corridor with a parked hostile. Open a bypass
	# only just before a retry to make both thresholds observable.
	for retry in [15,80,100]:
		pilot.pos=Vector2(503,480)
		pilot.course=PackedVector2Array([Vector2(527,480),Vector2(551,480),Vector2(575,480)])
		pilot.waiting=0
		pilot.moving=false
		obstacle.pos=Vector2(539.5,491.5)
		field.terrain_solid.clear()
		for x in Mission.GRID.x:
			for y in [18,21]: field.terrain_solid[Vector2i(x,y)]=true
		field.movement.rebuild_paths()
		for tick in retry-1: field.movement.move_ship(pilot)
		check(pilot.waiting==retry-1 and not pilot.course.is_empty(),"blocked before attempt %d"%retry)
		if retry<100:
			field.terrain_solid.clear()
			field.movement.rebuild_paths()
		field.movement.move_ship(pilot)
		if retry==100:
			check(pilot.course.is_empty() and pilot.waiting==0,"cancel blocked move on attempt 100")
		else:
			check(not pilot.course.is_empty() and pilot.course[0].y!=480,"replan on attempt %d"%retry)

func test_harvest():
	var sim:=Mission.new()
	var sounds:Array[int]=[]
	var academy:=[Fx.LEARN,Fx.LEVEL]+Fx.TECH
	sim.sound.connect(func(index,_at): if index not in academy: sounds.append(index))
	sim.mineral_rng.seed=1234
	for code in range(102,107):
		var before:int=sim.stock[code]
		var point:=sim.mother.pos+Vector2(120,0)
		sim.resources.clear()
		var quantity:=3 if code==106 else 2
		sim.mining.add_deposit(point,code,quantity,5)
		var item:=sim.resources[point]
		for i in 600:
			sim.tick(1.0/60)
			if not sim.shuttles.is_empty() and sim.shuttles[0].cargo!=null: break
		check(not sim.shuttles.is_empty() and sim.shuttles[0].cargo==item and not sim.resources.has(point) and sim.stock[code]==before,"pickup %d before credit"%code)
		sim.mother.pos+=Vector2(0,-24)
		for i in 480: sim.tick(1.0/60)
		check(sim.shuttles.is_empty() and sim.stock[code]==before+quantity and sim.bay_frame==0,"delivery %d follows mothership"%code)
	var pack:=sim.find_type(Mission.Kind.PACK)
	sim.mother.pos=pack.pos+Vector2.LEFT*72
	for i in 240: sim.tick(1.0/60)
	check(sounds.is_empty(),"the shuttle flies and delivers in silence as on the CD: %s"%[sounds])
	check(sim.shuttles.is_empty() and pack.alive and sim.resources.is_empty(),"shuttle ignores intact packs")

func test_launch_interval():
	var sim:=Mission.new()
	sim.resources.clear()
	sim.mineral_rng.seed=91
	sim.mother.readiness=10
	sim.mining.drop_item(sim.mother.pos+Vector2(64,0),103,1)
	sim.mining.drop_item(sim.mother.pos+Vector2(96,0),103,3)
	var launches:=[]
	for tick in range(1,180):
		harvest(sim)
		if sim.mother.readiness==-149: launches.append(tick)
	check(launches==[8,175],"167 ticks between launches including recharge and bay opening")

func test_shuttle_rules():
	var sim:=Mission.new()
	sim.resources.clear()
	sim.mineral_rng.seed=123
	sim.mother.readiness=10
	var base:=sim.mother.pos
	sim.mining.drop_item(base+Vector2(138,0),103,1)
	harvest(sim)
	check(sim.bay_goal==0,"150 pixels between lower-left anchors is out of range")
	var point:=base+Vector2(137,161)
	sim.mining.drop_item(point,102,2)
	harvest(sim)
	check(sim.bay_goal==7,"diagonal at 149 pixels is in range")
	sim.mother.pos-=Vector2(1,1)
	harvest(sim)
	check(sim.bay_goal==0 and sim.mother.readiness==10,"moving out of range cancels opening for free")
	sim.mother.pos=base
	sim.mother.heading=PI/2
	sim.bay_frame=7
	sim.mining.try_launch()
	var craft:=sim.shuttles[0]
	check(craft.sample==point and craft.primary==4 and craft.secondary==8 and sim.mother.readiness==-150,"launch uses flagship facing and spends charge")
	craft.pos=point-Vector2(20,0)
	sim.mining.collect_nearby(craft)
	check(not craft.cargo,"pickup excludes 20 pixels")
	craft.pos+=Vector2.RIGHT
	sim.mining.collect_nearby(craft)
	check(craft.cargo.code==102 and craft.cargo_offset==Vector2(19,0) and craft.secondary==12,"pickup preserves offset and sets opposite heading")
	var before:=sim.stock.duplicate()
	sim.mother.readiness=10
	sim.mining.drop_item(base+Vector2(110,0),104,1)
	sim.mining.try_launch()
	check(sim.shuttles.size()==2,"a charged flagship launches during a long return")
	for i in 150: harvest(sim)
	before[102]+=2
	before[104]+=1
	check(sim.stock==before and sim.shuttles.is_empty(),"overlapping flights credit each cargo once")

func test_all_panels():
	var sector:=preload("res://scripts/world/units.gd").new()
	for race in 4:
		var sim:=Mission.new()
		sector.sim=sim
		sim.units.clear()
		sim.schools.clear()
		sim.units.append(sim.mother)
		sim.terrain_solid.clear()
		sim.movement.rebuild_paths()
		for code in Mission.MATERIALS: sim.stock[code]=100
		var branch:Mission.Research=sim.research[58+race]
		branch.slots.assign(range(16))
		var panel:=16*race
		var sounds:Array[int]=[]
		var places:Array[Vector2]=[]
		sim.sound.connect(func(index,at):
			sounds.append(index)
			places.append(at))
		for slot in [0,8,9,10,11,14,1,2,3,4,5,6,7,12,13,15]:
			var id:int=panel+slot
			var kind:=Mission.Research.kind_for(id)
			var point:=Vector2(503+slot*168,600)
			sim.mother.pos=point+Vector2(0,120)
			sim.update_exploration()
			sim.production=15
			if slot==11: check(not sim.construction.build(panel+12),"factory required %d"%race)
			if slot==14: check(not sim.construction.build(panel+15,point),"station required %d"%race)
			var before:=sim.stock.duplicate()
			sounds.clear()
			check(sim.construction.build(id,point),"order %d"%id)
			var expected:=Fx.UNIT_BUILT if kind<44 else Fx.STATION_BUILT
			if slot==15: expected=Fx.ABILITY[race]
			check(sounds==[expected] and places.back()==Vector2.INF,"single production sound %d"%id)
			var cost:Array=sim.data.costs[id]
			for i in Mission.MATERIALS.size(): before[Mission.MATERIALS[i]]-=int(cost[i])
			check(sim.stock==before and sim.production==maxi(0,15-int(cost[5])),"cost %d"%id)
			if slot==15:
				if race==0:
					check(sim.owned(66).pos.distance_to(point)<30 and sim.units.filter(func(u): return u.kind==66).size()==1,"fold repositions one station")
				else:
					check(sim.battle.repairs.back().model==114+race,"station projectile %d"%race)
				continue
			var unit:=sim.last_built
			check(unit.kind==kind and unit.mobile==(kind<44),"type and player control %d"%kind)
			var valid:=true
			for owner in 4:
				unit.owner=owner
				var bounds:=Rect2(Vector2.ZERO,sector.sheet_for(unit).get_size())
				for direction in 16:
					unit.heading=direction*PI/8
					valid=valid and bounds.encloses(sector.art(unit))
			unit.owner=0
			check(valid,"all colours and directions %d"%kind)
	sector.free()

# CD numbers, written out so that a slip in the tables of combat.gd shows.
func test_effect_numbers():
	var sim:=Mission.new()
	sim.units.clear()
	var played:Array[int]=[]
	sim.sound.connect(func(fx,_at): played.append(fx))
	for row in [[1,1],[12,14],[23,24],[34,36]]:
		var doc:=sim.spawn(row[0],0,Vector2(500,500),"")
		var ally:=sim.spawn(36,0,Vector2(500,400),"")
		ally.hp=PackedInt32Array([1,1,1,1])
		doc.readiness=10
		for i in 40:
			doc.turned=false
			sim.battle.auto_repair(doc)
		check(played==[row[1]],"repair ship %d plays FX %d: %s"%[row[0],row[1],played])
		played.clear()
		sim.units.clear()

func test_radio():
	var sim:=Mission.new()
	sim.commands.voice_rng.seed=7
	var state:=sim.rng.state
	var spoken:Array[int]=[]
	var effects:Array[int]=[]
	sim.voice.connect(func(fx): spoken.append(fx))
	sim.sound.connect(func(index,_at): effects.append(index))
	sim.commands.select_unit(sim.owned(73))
	sim.commands.select_unit(sim.academy)
	sim.commands.select_unit(sim.find_type(71))
	sim.commands.select_unit(null)
	check(effects==[61,61] and spoken.is_empty() and sim.commands.reply_count==0,"friendly facilities click, enemies and empty space are silent")
	sim.units.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	for race in 4:
		var scout:=sim.spawn(race*11,0,Vector2(503,600),"")
		var tower:=sim.spawn(50+race,0,Vector2(600,600),"")
		var base:=69+11*race
		spoken.clear()
		sim.commands.select_unit(tower)
		sim.commands.select_unit(scout)
		check(spoken.size()==2 and spoken.all(func(id): return id in range(base,base+3)),"faction selection %d"%race)
		sim.commands.select_unit(scout,true)
		check(spoken.size()==2 and sim.selected.is_empty(),"shift toggle stays silent")
		sim.commands.select_unit(scout)
		check(sim.commands.order(Vector2(503,840)) and spoken.back() in range(base+4,base+7),"move reply %d"%race)
		check(not sim.commands.order(Vector2(-100,-100)) and spoken.size()==4,"failed order does not speak")
		for i in 6: sim.commands.select_unit(scout)
		sim.commands.select_unit(scout)
		check(spoken.size()==11 and spoken.back()==base+3 and sim.commands.reply_count==0,"eleventh selection %d"%race)
		sim.units.clear()
	spoken.clear()
	var leader:=sim.spawn(11,0,Vector2(503,600),"")
	sim.spawn(33,0,Vector2(575,600),"")
	var enemy:=sim.spawn(33,1,Vector2(647,600),"")
	sim.commands.select_box(Rect2(450,550,200,100),false)
	check(sim.selected.size()==2 and spoken.size()==1 and spoken[0] in range(80,83),"one voice for a mixed box")
	check(sim.commands.order(enemy.pos) and spoken.size()==2 and spoken[1] in range(84,87),"first ship acknowledges attack")
	for i in 8: sim.commands.select_unit(leader)
	sim.commands.halt()
	check(spoken.back() in range(87,90) and sim.commands.reply_count==0,"shared counter for selections and orders")
	sim.units.append(sim.mother)
	for i in 10: sim.commands.group(false)
	check(sim.commands.order(Vector2(503,360)) and spoken.back()==109,"BASIC flagship special movement reply")
	check(sim.rng.state==state,"radio choices never consume combat randomness")

func test_special_abilities():
	var sim:=Mission.new()
	sim.units.clear()
	sim.units.append(sim.mother)
	sim.terrain_solid.clear()
	sim.spawn(70,0,Vector2(400,800),"")
	var station:=sim.spawn(66,0,Vector2(600,800),"")
	sim.movement.rebuild_paths()
	sim.computron.slots.assign([0,14,15])
	sim.stock[104]=10
	sim.production=15
	var point:=Vector2(2207,1200)
	check(not sim.construction.build(15,point) and sim.production==15 and sim.stock[104]==10,"unexplored Foldspace is free")
	var scout:=sim.spawn(0,0,point,"")
	sim.update_exploration()
	scout.pos=Vector2(900,800)
	var cell:=Vector2i((sim.construction.site(15,point).position/Mission.CELL).floor())
	var index:=cell.y*Mission.GRID.x+cell.x
	sim.explored[index]=0
	check(not sim.construction.build(15,point),"Foldspace requires all sixteen cells")
	sim.explored[index]=1
	var before:=station.bounds
	check(sim.construction.build(15,point) and station.bounds==sim.construction.site(15,point),"Foldspace remembers previously scouted area")
	var fx=sim.battle.fx.transits[0]
	check(fx.first==before and fx.second==station.bounds and fx.strip==2,"Foldspace uses full 92px footprints")
	for tick in 4: sim.battle.fx.advance()
	check(sim.battle.fx.transits.is_empty(),"four paired Foldspace frames")
	var cloaker:=sim.spawn(25,1,Vector2(1000,800),"")
	check(not cloaker.on_minimap and sim.battle.can_target(scout,cloaker),"hostile Cloaker is hidden only on minimap")
	cloaker.owner=0
	check(cloaker.on_minimap,"friendly Cloaker is visible")
	var dev:=sim.spawn(27,0,Vector2(950,800),"")
	var cap:=scout.maximum[3]
	var hp:=scout.hp.duplicate()
	sim.contact(dev,scout)
	check(scout.hp==hp and scout.maximum[3]==cap+1,"friendly Devastator impact increases control limit only")
	var gun:=sim.spawn(2,0,Vector2(1600,900),"")
	var a:=sim.spawn(33,1,Vector2(1700,900),"")
	var b:=sim.spawn(33,1,Vector2(1800,900),"")
	var dummy:=sim.spawn(57,0,Vector2(1600,800),"")
	gun.readiness=10
	sim.battle.fire_driver(gun,a)
	check(sim.battle.shots.size()==2 and sim.battle.shots[1].target==b,"Reflex fires at every hostile in reach")
	sim.battle.shots.clear()
	gun.readiness=10
	sim.battle.fire_driver(gun,dummy)
	check(sim.battle.shots.size()==1 and sim.battle.shots[0].target==dummy,"Reflex fires only at practice Target")
	# CD 0xD23D..0xD42F never looks at the hull type, unlike the gun scan.
	sim.battle.shots.clear()
	var evaser:=sim.spawn(32,1,Vector2(1600,1000),"")
	gun.readiness=10
	sim.battle.fire_driver(gun,a)
	check(sim.battle.shots.map(func(s): return s.target)==[a,b,evaser],"Reflex sweep also hits an Evaser")
	check(not sim.battle.can_target(gun,evaser),"an Evaser alone does not draw Reflex fire")

func test_new_fleet():
	for kind in Mission.REPAIRS:
		var sim:=Mission.new()
		sim.units.clear()
		var healer:=sim.spawn(kind,0,Vector2(300,300),"")
		var ally:=sim.spawn(33,0,Vector2(408,300),"")
		var system:int=Mission.REPAIRS[kind]
		ally.hp[system]=1
		healer.readiness=10
		healer.heading=PI/2
		healer.head_dir=4
		sim.commands.select_unit(healer)
		check(sim.commands.order(ally.pos),"repair order %d"%kind)
		sim.battle.auto_repair(healer)
		for tick in 80: sim.battle.fly_repairs(); sim.battle.land()
		check(ally.hp[system]>1,"repair subsystem %d"%system)
	var model:=Mission.new()
	model.units.clear()
	model.terrain_solid.clear()
	model.movement.rebuild_paths()
	var launcher:=model.spawn(13,0,Vector2(400,600),"")
	var droid:=model.spawn(20,0,Vector2(460,600),"")
	launcher.readiness=0
	model.commands.select_unit(droid)
	model.commands.save_group(2)
	model.commands.select_unit(launcher)
	check(model.commands.order(droid.pos) and droid not in model.units and launcher.payload==droid,"load friendly droid")
	check(not model.commands.recall_group(2) and model.selected==[launcher],"loaded droid leaves saved group")
	check(model.battle.fx.transits[0].first==droid.bounds and model.battle.fx.transits[0].launcher==launcher,"droid effect joins cell and bay")
	check(not model.commands.order(Vector2(900,600)) and launcher.payload==droid,"launcher range is strict")
	check(not model.commands.order(Vector2(1600,600)) and launcher.payload==droid,"out of range retains payload")
	check(model.commands.order(Vector2(700,600)) and droid in model.units and droid.pos.x>680 and not launcher.payload,"deploy same droid")
	for kind in [2,3,4,11,22,24,25,26,27,50,66]:
		var sim:=Mission.new()
		sim.units.clear()
		var unit:=sim.spawn(kind,0,Vector2(500,500),"")
		var target:=sim.spawn(73,1,Vector2(660,500),"")
		unit.readiness=10
		sim.battle.focus(unit,target)
		for tick in 12:
			unit.turned=false
			sim.battle.update()
			if not sim.battle.shots.is_empty(): break
		check(not sim.battle.shots.is_empty(),"fires %d"%kind)
		for tick in 120: sim.battle.fly(); sim.battle.land()
		check(sim.battle.contacts>0,"impact %d"%kind)
		if kind in [26,27]:
			var counts: Array[int]=[]
			for level in range(1,8):
				unit.level=level
				counts.append(unit.volley_size)
			check(counts==[1,1,1,2,2,2,3],"Trium volley by level %d"%kind)

func test_faction_progression():
	var sim:=Mission.new()
	sim.units.clear()
	sim.schools.clear()
	sim.units.append(sim.mother)
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	for code in Mission.MATERIALS: sim.stock[code]=100
	var period:=37
	for race:int in [3,0,1,2]:
		var base:=race*16
		var branch:Mission.Research=sim.research[58+race]
		sim.mother.pos=Vector2(503+race*600,600)
		sim.update_exploration()
		var site:=sim.mother.pos+Vector2(-120,0)
		var campus:=sim.mother.pos+Vector2(48,24)
		sim.production=15
		# The CD never asks for the base here. It opens the panel, the Terran one is open from the start.
		if race!=3: check(not sim.construction.build(base+8,campus),"school opens with the base %d"%race)
		period-=4
		check(sim.construction.build(base,site) and sim.construction.charge_period()==period and branch.slots==Mission.Research.START,"base opens starting panel %d"%race)
		sim.production=15
		check(not sim.construction.build(base,site+Vector2.DOWN*144),"one base per faction %d"%race)
		check(sim.construction.build(base+8,campus) and sim.last_built in sim.schools and sim.training.can_train(sim.mother),"train at constructed school %d"%race)
		var successor:Mission.Research=sim.research[58+(race+1)%4]
		for wave in range(1,51):
			sim.training.teach(sim.owned(58+race))
			if wave==45:
				check(branch.slots.size()==16 and sim.training.can_train(sim.mother)==(race!=2),"skip known treaty %d"%race)
			if wave==49 and race!=2: check(successor.slots.is_empty(),"base still locked %d"%race)
		check(not sim.training.can_train(sim.mother) and branch.progress()==1.0 and branch.waves==0,"school finished %d"%race)
		if race!=2: check(branch.treaty and successor.slots==[0],"treaty opens only next base %d"%race)
		else: check(not branch.treaty and successor.slots.size()==16,"no second Terran treaty")
		sim.commands.destroy(sim.owned(70+race)); sim.settle_units()
		sim.production=15
		check(sim.construction.build(base,site) and branch.slots.size()==16,"rebuild preserves technology %d"%race)

func await_lesson(sim:Mission,school:Mission.Unit) -> int:
	for tick in range(1,400):
		var before:=school.readiness
		sim.step_mission()
		if school.readiness<before: return tick
	return 0

# 0x119F0 teaches from the building's own turn: it recharges for 40 ticks,
# then waits for a one-in-ten draw (0xCE86) like any idle weapon.
func test_school_recharge():
	var sim:=Mission.new()
	var gaps:Array[int]=[]
	await_lesson(sim,sim.academy)
	for i in 120: gaps.append(await_lesson(sim,sim.academy))
	var mean:float=gaps.reduce(func(a,b): return a+b,0)/float(gaps.size())
	check(gaps.min()>=40 and gaps.max()>50 and mean>45 and mean<53,"academy teaches every 40 ticks plus a draw, mean %.1f"%mean)
	sim.academy.stats[8]=-25
	await_lesson(sim,sim.academy)
	check(sim.academy.readiness==-24,"each academy has its own recharge, %d"%sim.academy.readiness)

# CD 0x11A4D..0x11C80, run for every cell around an academy: hulls that
# touch, corners included. The flagship follows the same rule.
func test_school_contact():
	var sim:=Mission.new()
	var school:=sim.academy
	for u in [sim.mother,sim.explorers.back()]:
		var offset:Vector2=u.pos-u.hull_anchor()
		var cells:=[]
		for y in range(-6,5):
			for x in range(-5,6):
				u.pos=school.hull_anchor()+Vector2(x,y)*Mission.CELL+offset
				if sim.training.eligible(u,school): cells.append(Vector2i(x,y))
		var expected:=[]
		for y in range(-4,3):
			for x in range(-2,3): expected.append(Vector2i(x,y))
		check(cells==expected,"type %d studies at %d touching cells"%[u.kind,cells.size()])

# CD 0x3656C. The original gets louder with distance inside each zone. The
# port keeps its zones and levels but fades out. 90 is the level of a click.
func test_loudness():
	var audio:=preload("res://scripts/game_audio.gd")
	var level:=func(d:float,wave:=false,reach:=500.0): return roundi(audio.loudness(d/reach,wave)*90)
	check([0,250,500,750,1000,3000].map(func(d): return level.call(d))==[88,57,25,18,10,10],"effects fade with distance")
	check([0,499,500,999,1000].map(func(d): return level.call(d,true))==[40,40,30,30,10],"academy wave has three levels")
	var last:=1.0
	var falling:=true
	for d in range(0,1200,10):
		var now:float=audio.loudness(d/500.0)
		falling=falling and now<=last
		last=now
	check(falling,"distance never makes an effect louder")

func test_level_sound():
	var sim:=Mission.new()
	var sounds:Array[int]=[]
	sim.sound.connect(func(index,_at): sounds.append(index))
	for owner in [1,0]:
		var u:=sim.spawn(33,owner,Vector2(500,500),"")
		sounds.clear()
		for i in u.threshold: sim.credit(u)
		check(u.level==2 and sounds==([Fx.LEVEL] if owner==0 else []),"promotion sound for owner %d"%owner)

func test_academy():
	var sim:=Mission.new()
	var scout=sim.explorers.back()
	var events:Array[int]=[]
	sim.sound.connect(func(n,_at): events.append(n))
	check(sim.training.can_train(scout),"adjacent scout trains from spawn")
	var thresholds:=true
	for wave in range(1,51):
		await_lesson(sim,sim.academy)
		thresholds=thresholds and sim.terran.completed()==floori(wave/5.0) and scout.level==mini(4,1+floori(wave/5.0))
		if wave==1:
			check(scout.wave_frame(Mission.Wave.GREEN,sim.time)==0 and sim.mother.wave_frame(Mission.Wave.GREEN,sim.time)==0,"shared pulse")
			check(sim.academy.wave_frame(Mission.Wave.GREEN,sim.time)==-1 and sim.explorers[0].wave_frame(Mission.Wave.GREEN,sim.time)==-1,"building and distant ship")
		if wave==15: check(scout.wave_frame(Mission.Wave.LEVEL,sim.time)==0,"gold on final promotion")
		if wave==16: check(scout.wave_frame(Mission.Wave.GREEN,sim.time)==-1 and sim.mother.wave_frame(Mission.Wave.GREEN,sim.time)==0,"only mother learning")
		if wave==45: check(sim.terran.slots.size()==16 and sim.computron.slots.is_empty(),"all Terran buttons before treaty")
	check(thresholds and sim.terran.treaty and sim.computron.slots==[0],"every fifth wave and treaty at 50")
	check(events.count(Fx.LEARN)==50 and events.count(Fx.LEVEL)==3 and events.count(Fx.TECH[3])==10,"shared sound and thresholds")
	events.clear()
	sim.tick(2.5)
	check(sim.mother.wave_frame(Mission.Wave.GREEN,sim.time)==-1 and not events.has(Fx.LEARN),"silent at cap")
	var other=Mission.new()
	other.spawn(58,0,other.mother.pos-Vector2(48,0),"")
	for school in other.schools: other.training.teach(school)
	check(other.terran.waves==1 and other.computron.waves==1,"independent university branches")
	other.mother.pos+=Vector2(0,200)
	other.tick(2.5)
	check(other.terran.waves==1 and other.computron.waves==1,"progress retained away from university")
	var dual=Mission.new()
	dual.spawn(61,0,dual.explorers.back().pos+Vector2(48,0),"")
	for school in dual.schools: dual.training.teach(school)
	check(dual.explorers.back().xp==2,"two universities double training")

func test_systems():
	var sim:=Mission.new()
	var scout:Mission.Unit=sim.explorers.back()
	var enemy:=sim.find_type(5)
	var mother:=sim.mother
	var zero:=PackedInt32Array([0,0,0,0,0,0,0,0])
	check(mother.hp==PackedInt32Array([100,100,100,100]) and mother.maximum==mother.hp and mother.stats[10]==150,"BASIC flagship overrides")
	var before:=enemy.hp.duplicate()
	sim.contact(mother,enemy,PackedInt32Array([10,0,10,0,10,0,10,0]))
	check(enemy.hp==before and mother.volley_size==0 and mother.xp==0,"flagship cannot attack")
	sim.contact(enemy,mother,PackedInt32Array([12,2,50,0,100,0,10,0]))
	check(mother.hp==PackedInt32Array([88,50,0,90]) and mother.maximum[0]==98,"flagship takes independent subsystem damage")
	check(mother.speed==20 and mother.divisor(2)==14,"engine and Tech penalties")
	mother.readiness=0
	harvest(sim)
	check(sim.shuttles.is_empty(),"shuttle waits for Tech readiness")
	mother.readiness=10
	harvest(sim)
	check(sim.bay_goal==Mission.BAY_LAUNCH and sim.shuttles.is_empty() and mother.readiness==10,"opening preserves flagship charge")
	sim.training.teach(sim.academy)
	check(sim.terran.waves==1,"research still progresses with damaged Tech")
	sim.contact(enemy,mother,PackedInt32Array([0,0,0,0,4,0,0,0]))
	check(mother.hp[0]==84,"offline Tech spills damage to shield")
	sim.contact(enemy,mother,PackedInt32Array([-20,0,-10,0,0,0,0,0]))
	check(mother.hp[0]==98 and mother.hp[1]==60,"repair respects permanent damage")
	for i in 4: sim.contact(scout,enemy,zero)
	check(scout.xp==0 and scout.level==2 and scout.wave_frame(Mission.Wave.LEVEL,sim.time)==0,"one wave and four contacts promote")
	scout.apply_effect(PackedInt32Array([0,0,10,0,0,0,0,0]),enemy.owner)
	for i in 10: sim.contact(scout,enemy,zero)
	check(scout.level==4 and scout.hp[1]==10 and scout.maximum[1]==20 and scout.step_size==3,"promotion preserves damage")
	for i in 20: sim.contact(scout,enemy,zero)
	check(scout.level==7 and scout.xp==0 and scout.step_size==4 and scout.volley_size==2 and scout.stats[8]==-50,"level VII cap, step, volley and reset")
	scout.course.append(scout.pos+Vector2.RIGHT*24)
	sim.commands.select_unit(scout)
	sim.contact(enemy,scout,PackedInt32Array([0,0,0,0,0,0,100,0])); sim.settle_units()
	check(scout.owner==enemy.owner and scout.hp[3]==scout.maximum[3] and scout not in sim.explorers and scout.course.size()==1 and sim.selected.is_empty(),"capture clears selection but preserves the unlocked route")
	sim.contact(enemy,mother,PackedInt32Array([0,0,0,0,0,0,100,0])); sim.settle_units()
	check(sim.finished and mother.owner==0 and not mother.alive and mother not in sim.units,"flagship lost instead of captured")
	var fresh:=Mission.new()
	fresh.contact(fresh.find_type(5),fresh.mother,PackedInt32Array([100,0,0,0,0,0,0,0])); fresh.settle_units()
	check(fresh.finished,"shield loss ends BASIC")
	var ship:=fresh.explorers[0]
	var rates:=true
	for health in [10,6,5,1,0]:
		ship.hp[1]=health
		ship.hp[2]=health
		var steps:=0
		var charges:=0
		for draw in 140:
			if ship.can_step(draw): steps+=1
			ship.readiness=0
			ship.recharge(draw)
			charges+=ship.readiness
		var expected:=Vector2i(140,140) if health>5 else (Vector2i(70,35) if health else Vector2i(28,10))
		rates=rates and expected==Vector2i(steps,charges)
	check(rates,"movement and Tech match DOS residue probes")
	check(not ship.can_study(58) and ship.can_study(61),"training requires matching race")
	var moving:=Mission.new()
	var explorer:=moving.explorers[0]
	explorer.pos=Vector2(263,216)
	explorer.course.append(explorer.pos+Vector2.RIGHT*48)
	moving.tick(1.0/60)
	check(explorer.pos==Vector2(263,216),"no movement on a partial game tick")
	moving.tick(2.0/60)
	check(explorer.pos==Vector2(265,216),"healthy Explorer moves two pixels per tick")
	explorer.hp[1]=0
	moving.rng.seed=1234
	moving.units.assign([explorer])
	moving.tick(0.75)
	check(explorer.pos.x>265 and explorer.pos.x<295,"depleted engine skips movement steps")
	var carrier:=fresh.find_type(18)
	for i in 49: carrier.gain_credit()
	check(carrier.level==1 and carrier.gain_credit() and carrier.level==2,"Nom Carrier needs 50 credits")

func test_blockade():
	var sim:=Mission.new()
	sim.commands.group(true)
	var station:=sim.commands.point_unit(Mission.BLOCKADE,1)
	var scout:=sim.explorers[0]
	scout.pos=station.pos+Vector2(72,0)
	sim.explorers[1].pos=station.pos+Vector2(72,48)
	sim.tick(Mission.STEP_DT)
	check(station in sim.units and station.hp[0]==50,"two nearby ships no longer remove the station")
	check(not sim.battle.can_target(scout,sim.find_type(54)),"exit portal is not a combat target")
	station.readiness=10
	sim.battle.fire_driver(station,scout)
	check(station.readiness==6 and sim.battle.shots.size()==1,"driver uses BASIC reset")
	scout.pos+=Vector2(0,120)
	for i in 16: sim.battle.fly(); sim.battle.land()
	check(scout.hp[0]==30 and sim.battle.shots.is_empty(),"fixed shot misses a departing ship")
	for i in 10:
		station.readiness=10
		sim.battle.fire_driver(station,scout)
	check(station.cooling,"eleventh shot starts burst pause")
	for u in sim.explorers.duplicate():
		sim.contact(station,u,PackedInt32Array([100,0,0,0,0,0,0,0])); sim.settle_units()
	check(sim.explorers.is_empty() and not sim.finished and station.alive,"losing scouts does not end play")

	var cell:=sim.cell_at(station.pos)
	check(sim.nav.is_point_solid(cell),"intact station blocks navigation")
	sim.contact(sim.find_type(53),station,PackedInt32Array([100,0,0,0,0,0,0,0])); sim.settle_units()
	check(not station.alive and station not in sim.units and not sim.nav.is_point_solid(cell),"destroyed station clears navigation")

func test_droids():
	var sim:=Mission.new()
	sim.units.clear()
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	for kind in [63,64]:
		var origin:=Vector2i(12 if kind==63 else 32,30)
		var factory:=sim.spawn(kind,2 if kind==63 else 3,Vector2(origin*24)+Vector2(23,-23),"factory")
		sim.movement.rebuild_paths()
		var exits_ok:=true
		for i in Mission.Construction.DOORS.size():
			var droid:=sim.construction.release_droid(factory,12+i%2)
			var pos:=Vector2((origin+Mission.Construction.DOORS[i])*24)+Vector2.ONE*11.5
			exits_ok=exits_ok and droid!=null and droid.pos==pos and droid.owner==factory.owner
			exits_ok=exits_ok and droid.kind==(20 if kind==63 else 31)+i%2
		check(exits_ok and not sim.construction.release_droid(factory,12),"factory %d uses 16 exits in CD order and stops when full"%kind)
	sim=Mission.new()
	sim.commands.group(true)
	var droid:=sim.find_type(20)
	var scout:=sim.explorers[0]
	sim.units.assign([droid,scout])
	sim.terrain_solid.clear()
	sim.resources.clear()
	for y in range(Mission.GRID.y):
		if y!=30: sim.terrain_solid[Vector2i(20,y)]=true
	sim.movement.rebuild_paths()
	droid.pos=Vector2(15,30)*24+Vector2.ONE*11.5
	scout.pos=Vector2(25,30)*24+Vector2(23,0)
	droid.readiness=10
	droid.rescan=true
	sim.battle.order_rng.seed=24 # 0 mod 30 opens the 0xAE6D refresh
	# The weapon pass finds the scout, the next movement pass sets the goal.
	sim.tick(.1)
	check(sim.battle.pursuit.get(droid)==scout and not droid.course.is_empty(),"droid chases beyond firing range")
	var crossed:=false
	for i in 110:
		sim.tick(.05)
		if droid.pos.x>21*24: crossed=true
	check(crossed and droid.course.is_empty() and not droid.bounds.intersects(scout.bounds),"droid crosses single-cell gap and stops in range")
	scout.pos=Vector2(45,30)*24+Vector2(23,0)
	droid.readiness=10
	sim.battle.acquire(droid)
	check(not sim.battle.pursuit.has(droid),"pursuit ends outside scan radius")

func test_defenders():
	var sim:=Mission.new()
	sim.rng.seed=1234
	sim.commands.group(true)
	var battle=sim.battle
	var scout:=sim.explorers[0]
	var laser:=sim.find_type(16)
	var evaser:=sim.find_type(32)
	sim.explored.fill(1) # A click through fog is a movement order.
	check(not battle.can_target(scout,evaser) and not sim.commands.order(evaser.pos),"Evaser rejects scout focus")
	scout.pos=laser.pos+Vector2(180,0)
	laser.readiness=10
	scout.readiness=10
	battle.launch(scout,laser)
	var first=battle.shots[0]
	# Models 23/26/29/32 are fired by the four carrier wings.
	var allowed:=range(14)+range(16,23)+[24,25,27,28,30,31]+range(34,38)+range(43,59)+range(114,118)
	check(range(118).filter(battle.interceptable)==allowed,"CD Point Laser model filter")
	var wing_shot=battle.Shot.new()
	wing_shot.source=scout
	wing_shot.model=23
	wing_shot.pos=laser.pos+Vector2.RIGHT*48
	first.pos=laser.pos+Vector2.RIGHT*72
	battle.shots.push_front(wing_shot)
	battle.intercept(laser)
	check(wing_shot.durability==10 and first.durability==8,"laser skips wing ammunition and intercepts next eligible missile")
	battle.shots.erase(wing_shot)
	first.durability=10
	battle.fx.beams.clear()
	battle.fx.sparks.clear()
	# 0xE722 measures between lower-left corners, 12 px off the round's centre.
	first.pos=scout.pos+Vector2(-12,12)
	battle.intercept(laser)
	check(first.durability==10 and battle.fx.beams.is_empty() and battle.fx.sparks.is_empty(),"laser radius excludes the boundary")
	first.pos.x-=1
	var roster:=sim.units.duplicate()
	sim.units.assign([laser,scout])
	var before:Vector2=first.pos
	battle.update()
	sim.units.assign(roster)
	check(first.pos!=before and battle.fx.beams.size()==1 and battle.fx.beams[0].start==laser.pos+Vector2(0,-19)
		and battle.fx.beams[0].shot==first and battle.fx.beams[0].color in battle.Effects.LASER_COLORS,
		"Point Laser beam starts at the emitter")
	check(battle.fx.sparks.size()==12 and battle.fx.sparks.all(func(s): return s.pos==first.pos and s.variant in [0,1,2]),"12 sparks at interception")
	for i in 10: battle.fx.advance_lasers()
	check(battle.fx.beams.is_empty() and battle.fx.sparks.is_empty(),"beam and impact animation expire")
	for tick in 3: battle.intercept(laser)
	check(first.durability==2 and laser.readiness==10 and laser.xp==0,"partial interception keeps charge")
	battle.intercept(laser)
	battle.fly(); battle.land()
	check(battle.shots.is_empty() and laser.readiness==-30 and laser.xp==1,"interception consumes charge and awards credit")
	var station:=sim.find_type(52)
	station.readiness=10
	battle.fire_driver(station,scout)
	check(battle.shots.size()==3 and station.readiness==-30,"Obliteratoid uses one charge for three shots")
	battle.shots.clear()
	laser.owner=0
	for kind in [18,56]:
		var parent:=sim.find_type(kind)
		scout.pos=parent.pos+Vector2(80,0)
		var delay:=15 if kind==18 else 7
		for tick in 150: battle.hangar.sortie(parent,scout)
		check(battle.hangar.fighters.is_empty() and parent.pads[0].frame==delay,"hangar prepares for 150 ticks")
		for tick in delay-1: battle.hangar.sortie(parent,scout)
		check(battle.hangar.fighters.is_empty() and parent.pads[0].frame==1,"launch animation precedes takeoff")
		battle.hangar.sortie(parent,scout)
		check(battle.hangar.fighters.size()==parent.pads.size(),"launch from each pad")
		if battle.hangar.fighters.is_empty(): return
		var fighter=battle.hangar.fighters[0]
		laser.pos=parent.pos
		laser.readiness=10
		fighter.pos.x+=32
		for tick in 5: battle.intercept(laser)
		if kind==18:
			check(fighter.ammo==0 and laser.readiness==-30,"Nom fighter recalled by Point Laser")
		else:
			check(fighter.ammo==10 and laser.readiness==10,"Omni immune to Point Laser")
			scout.pos=fighter.pos+Vector2.RIGHT*48
			battle.hangar.fly()
			check(fighter.ammo==9 and battle.shots[0].speed==12,"Omni uses its own ammunition")
		scout.alive=false
		# Two wingmen lose the target exactly over their berths. CD 0xC953
		# excludes zero distance, so they fly out before coming back.
		for tick in 150:
			battle.hangar.fly()
			if battle.hangar.fighters.is_empty(): break
		check(battle.hangar.fighters.is_empty() and parent.pads.all(func(p): return not p.away),"fighter docks after recall or target loss")
		scout.alive=true

func test_carrier_idle():
	for kind in [7,18,29,40,56]:
		var sim:=Mission.new()
		sim.units.clear()
		var u:=sim.spawn(kind,0,Vector2(359,240),"carrier")
		var battle=sim.battle
		var last:=7 if kind==56 else 15
		var parked:=true
		var hull:=[]
		for i in 160:
			sim.step_units()
			battle.update()
			if i<8: hull.append(u.hull_frame)
			for p in u.pads:
				parked=parked and not p.away and p.deck_frame==mini(i+1,last)
		check(parked and battle.hangar.fighters.is_empty(),"idle deck holds all craft %d"%kind)
		if kind!=56: check(hull==[0,0,1,0,1,0,1,0],"CD hull blit timing %d"%kind)
		var v:=sim.spawn(71,2,u.pos+Vector2.RIGHT*240,"target")
		var reversed:=[]
		for i in 6:
			battle.hangar.sortie(u,v if i<3 else null)
			reversed.append(last-u.pads[0].deck_frame)
		check(reversed==[1,2,3,2,1,0],"cancel launch folds wing %d"%kind)
		for i in last: battle.hangar.sortie(u,v)
		battle.hangar.fly()
		check(battle.hangar.visible_fighters.size()==u.pads.size() and battle.hangar.visible_fighters.all(func(f): return f.draw_pos==u.pos+f.pad.offset and f.draw_heading==4 and f.pad.deck_frame==0),"takeoff at deck anchor %d"%kind)
		sim.units.erase(v)
		battle.hangar.sortie(u,null)
		for f in battle.hangar.fighters: f.pos=u.pos+f.pad.offset+Vector2.RIGHT*5
		battle.hangar.fly()
		check(battle.hangar.fighters.is_empty() and battle.hangar.visible_fighters.size()==u.pads.size() and u.pads.all(func(p): return p.deck_frame==-1),"landing tick keeps final flight sprite %d"%kind)
		battle.update()
		check(battle.hangar.visible_fighters.is_empty() and u.pads.all(func(p): return p.deck_frame==1),"landing strip starts at one %d"%kind)
		for i in 20: battle.update()
		check(u.pads.all(func(p): return p.deck_frame==p.last),"entire wing parked again %d"%kind)

func test_carrier_wings():
	for kind in [7,18,29,40,56]:
		var sim:=Mission.new()
		sim.rng.seed=1234
		var battle=sim.battle
		sim.units.clear()
		var u:=sim.spawn(kind,0,Vector2(359,240),"carrier")
		var v:=sim.spawn(71,2,u.pos+Vector2.RIGHT*240,"target")
		for i in 200: battle.update()
		var count:=1 if kind==56 else 3
		check(u.pads.size()==count and u.pads.all(func(p): return p.away),"deployed full wing %d"%kind)
		if battle.hangar.fighters.size()!=count:
			check(false,"active wing size %d"%kind)
			continue
		var pads:=[]
		for f in battle.hangar.fighters:
			if not f.pad in pads: pads.append(f.pad)
		check(pads.size()==count,"distinct launch pads %d"%kind)
		for i in 30: battle.hangar.sortie(u,v)
		check(battle.hangar.fighters.size()==count,"one active craft per pad %d"%kind)
		var f=battle.hangar.fighters[0]
		battle.shots.clear()
		battle.hangar.fighter_volley(f)
		check(battle.shots.size()==(2 if kind==7 else 1) and battle.shots[0].fixed==(kind not in [7,40]),"fighter attack mode %d"%kind)
		u.pos+=Vector2(120,72)
		sim.units.erase(v)
		for tick in 600:
			battle.hangar.fly()
			if battle.hangar.fighters.is_empty(): break
		check(battle.hangar.fighters.is_empty() and u.pads.all(func(p): return not p.away and p.ticks==0),"return to relocated carrier %d"%kind)
		for tick in 150: battle.hangar.sortie(u,null)
		battle.forget(u)
		check(u.pads[0].ticks==150 and battle.hangar.fighters.is_empty(),"orders preserve prepared wing %d"%kind)
		sim.units.append(v)
		battle.focus(u,v)
		for tick in (7 if kind==56 else 15): battle.update()
		check(battle.hangar.fighters.size()==count,"full wing relaunches %d"%kind)
		for tick in 600:
			battle.update()
			if battle.contacts>0: break
		check(battle.contacts>0,"fighter hits after relaunch %d"%kind)
		u.alive=false
		battle.hangar.fly()
		check(battle.hangar.fighters.is_empty(),"destroyed carrier clears wing %d"%kind)

func test_transit():
	var sim:=Mission.new()
	var fx:Array=sim.battle.fx.transits
	var pulses:=[]
	sim.pulse.connect(func(pos,_color): pulses.append(pos))
	var portal:=sim.spawn(54,0,Vector2(623,216),"Teleportal")
	var ship:=sim.explorers[0]
	var departure:=ship.bounds
	sim.commands.select_unit(portal)
	check(not sim.commands.order(portal.pos) and fx.is_empty(),"no flash for invalid portal target")
	check(sim.commands.order(ship.pos) and fx.size()==1,"Teleportal creates one pair")
	var arrival:=ship.bounds
	check(fx[0].strip==0 and fx[0].frame==1 and fx[0].first==departure and fx[0].second==arrival,"Teleportal covers departure and arrival")
	ship.pos+=Vector2(24,0)
	for i in 3: sim.battle.fx.advance()
	check(fx[0].frame==4 and fx[0].second==arrival,"transit stays at world coordinates")
	var switcher:=sim.spawn(35,0,Vector2(359,240),"Switcher")
	var first:=switcher.bounds
	var second:=sim.mother.bounds
	sim.commands.select_unit(switcher)
	switcher.readiness=0
	check(sim.commands.order(sim.mother.pos) and fx.size()==2,"swap and portal can overlap")
	check(fx[1].strip==1 and fx[1].first==first and fx[1].second==second and pulses.is_empty(),"Switcher uses both original positions without generic pulses")
	for i in 5: sim.battle.fx.advance()
	check(fx[0].frame==9 and fx[1].frame==6,"independent transit clocks")
	sim.battle.fx.advance()
	check(fx.size()==1 and fx[0].strip==1,"portal expires after nine ticks")
	for i in 3: sim.battle.fx.advance()
	check(fx.is_empty(),"swap expires after nine ticks")
	var droid:=Rect2(10,20,23,23)
	var carrier:=Rect2(100,50,92,46)
	sim.battle.fx.show_swap(droid,carrier)
	check(fx[0].first==Rect2(10,-3,46,46) and fx[0].second==Rect2(100,50,46,46),"native 46px effects anchored at lower left")

func test_station_animation():
	var sim:=Mission.new()
	var view:=preload("res://scripts/world/units.gd").new()
	view.sim=sim
	var atlas:=Rect2(Vector2.ZERO,view.stations.get_size())
	for kind in [54,55,56,57]:
		var count:=8 if kind==54 else 3
		var valid:=true
		for owner in 4:
			sim.units.clear()
			var u:=sim.spawn(kind,owner,Vector2(359,240),"station")
			for tick in range(count*2):
				var tile:=view.art(u)
				valid=valid and view.sheet_for(u)==view.stations and atlas.encloses(tile)
				valid=valid and tile==Rect2(46*(tick%count),46*(4*owner+kind-54),46,46)
				sim.step_units()
			valid=valid and u.alive and u.station_frame==0
		check(valid,"station animation %d loops twice for all owners"%kind)
	view.free()

func test_station_timing():
	# Sample the two original BASIC stations through the full mission clock.
	for fps in [20,30,60,144]:
		var sim:=Mission.new()
		var portal:=sim.find_type(54)
		var bomb:=sim.find_type(55)
		var synced:=true
		for i in range(1,6*fps+1):
			sim.tick(1.0/fps)
			var steps:=floori(i*20.0/fps)
			synced=synced and portal.station_frame==steps%8 and bomb.station_frame==steps%3
		check(synced,"Teleportal 400 ms and Bomb 150 ms at %d FPS"%fps)

func test_ship_heads():
	var sim:=Mission.new()
	var view:=preload("res://scripts/world/units.gd").new()
	view.sim=sim
	var atlas:=Rect2(Vector2.ZERO,view.swivels.get_size())
	var valid:=true
	for kind in [0,1,2,3,4,5,13,14,15,16,66]:
		for owner in 4:
			var u:=sim.spawn(kind,owner,Vector2(359,240),"head")
			valid=valid and u.has_head and view.sheet_for(u)==view.swivels
			for i in 16:
				u.heading=i*PI/8
				u.head_dir=15-i
				var hull:=view.art(u)
				var head:=view.head_art(hull,u.head_dir)
				valid=valid and atlas.encloses(hull) and atlas.encloses(head)
				valid=valid and hull.position.x==(0 if kind==66 else i*46)
				valid=valid and head.position==Vector2(46*(15-i),hull.end.y)
			sim.units.erase(u)
	check(valid and not sim.explorers[0].has_head,"independent hull and head frames for all four owners")
	view.free()
	var battle=sim.battle
	var laser:=sim.find_type(16)
	sim.units.assign([laser])
	battle.idle_rng.seed=1234
	var head_only:=false
	var hull_only:=false
	var smooth:=true
	var start:=laser.pos
	for tick in 1000:
		var old_dir:=laser.head_dir
		var old_angle:=laser.heading
		sim.step_units()
		battle.update()
		var head_step:=posmod(laser.head_dir-old_dir,16)
		var hull_step:=absf(angle_difference(old_angle,laser.heading))
		head_only=head_only or (head_step!=0 and hull_step==0)
		hull_only=hull_only or (head_step==0 and hull_step>0)
		smooth=smooth and head_step in [0,1,15] and hull_step<=PI/8+0.00001
	check(head_only and hull_only and smooth and laser.pos==start,"Point Laser turns head and hull independently in place")
	laser.idle_goal=2
	laser.heading=0
	laser.head_dir=0
	laser.head_goal=14
	laser.course.append(laser.pos+Vector2.RIGHT*24)
	battle.update()
	check(laser.heading==0 and laser.idle_goal==-1 and laser.head_dir==15,"movement takes priority over idle hull turn only")
	for kind in [0,1,2,3,4,5,14,15,16,66]:
		var idle:=sim.spawn(kind,0,start,"idle")
		sim.units.assign([idle])
		var turned:=false
		for i in 1000:
			sim.step_units()
			battle.update()
			if idle.head_dir!=0:
				turned=true
				break
		check(turned and idle.pos==start and (kind!=66 or idle.heading==0),"idle head scans %d"%kind)
	for kind in [0,5,14,15]:
		sim.units.clear()
		var u:=sim.spawn(kind,0,Vector2(359,240),"head")
		var v:=sim.spawn(57,1,u.pos+Vector2.RIGHT*120,"target")
		u.readiness=10
		u.heading=PI
		battle.shots.clear()
		battle.targets[u]=v
		battle.update()
		if kind in [0,5]:
			check(u.head_dir==1 and battle.shots.is_empty(),"head turns before firing %d"%kind)
			for tick in 3: battle.update()
		check(u.heading==PI and not battle.shots.is_empty(),"fires sideways without turning hull %d"%kind)
		if kind in [14,15] and not battle.shots.is_empty():
			check(u.head_dir==battle.sector(battle.shots[0].endpoint-(u.pos+Vector2(0,-8))),"head follows shot %d"%kind)

func test_idle_turrets():
	var sim:=Mission.new()
	var base:=sim.find_type(53)
	var foe:=sim.find_type(15)
	sim.units.assign([base])
	var battle=sim.battle
	battle.idle_rng.seed=1234
	var start:=base.pos
	var moved:=false
	var smooth:=true
	for i in 1000:
		var old:=base.heading
		sim.step_units()
		battle.update()
		var delta:=absf(angle_difference(old,base.heading))
		if delta>0:
			moved=true
			smooth=smooth and is_equal_approx(delta,PI/8)
	check(moved and smooth and base.pos==start and battle.shots.is_empty(),"idle turret turns one sector per tick without firing")
	base.heading=0
	base.idle_goal=14
	sim.step_units()
	battle.update()
	check(is_equal_approx(base.heading,15*PI/8),"idle turret takes shortest path through north")
	foe.pos=base.pos+Vector2.RIGHT*180
	sim.units.append(foe)
	battle.targets[base]=foe
	base.readiness=10
	sim.step_units()
	battle.update()
	check(base.idle_goal==-1 and is_zero_approx(base.heading) and battle.shots.is_empty(),"target interrupts idle turn before launch")
	for i in 4:
		sim.step_units()
		battle.update()
	check(is_equal_approx(base.heading,PI/2) and battle.shots.size()==2,"aligned Missile Base fires both missiles")

func test_clock():
	var sim:=Mission.new()
	var scout:=sim.explorers[0]
	var turns_ok:=true
	for start in 16:
		for goal in 16:
			scout.heading=start*PI/8
			scout.turned=false
			scout.turn_to(goal)
			var diff:=posmod(goal-start,16)
			var step:=0 if diff==0 else (1 if diff<=8 else -1)
			turns_ok=turns_ok and roundi(scout.heading*8/PI)==posmod(start+step,16)
	check(turns_ok,"all 256 DOS turns including wrap and half turns")
	var origin:=Vector2(263,216)
	for fps in [20,30,60,144]:
		sim=Mission.new()
		scout=sim.explorers[0]
		scout.pos=origin
		scout.course.append(origin+Vector2(48,48))
		scout.readiness=-30
		for i in fps: sim.tick(1.0/fps)
		check(scout.pos==origin+Vector2(40,40) and scout.readiness==-10,"one second at %d FPS"%fps)
		sim.tick(0.2)
		check(scout.course.is_empty() and scout.pos==origin+Vector2(48,48),"two diagonal cells in 24 ticks")

func test_waves():
	var sim:=Mission.new()
	var u:=sim.mother
	var impact:=u.pos+Vector2(9,4)
	var rng_state:=sim.rng.state
	for bank in 5:
		var effect:=PackedInt32Array([0,0,0,0,0,0,0,0])
		if bank==4: effect[7]=-1
		else: effect[bank*2]=1
		sim.resolve_effect(u,effect,1,impact)
		var channel:=(bank+1)%5
		var sparks:Array=sim.battle.fx.sparks.slice(bank*12)
		check(u.wave_frame(channel,sim.time)==0 and sparks.size()==12 and sparks.all(
			func(s): return s.pos==impact and s.variant>=bank*3 and s.variant<bank*3+3
		),"wave and matching spark bank %d"%bank)
	check(sim.rng.state==rng_state,"impact visuals preserve combat RNG")
	check(Mission.impact_wave(u,PackedInt32Array([0,9,2,0,2,0,1,0]))==Mission.Wave.ENGINE,"ties use first current damage")
	check(Mission.impact_wave(u,PackedInt32Array([8,0,0,-1,0,0,0,0]))==Mission.Wave.GREEN,"limit repair takes precedence")
	u.hp[Mission.State.System.ENGINE]=0
	check(Mission.impact_wave(u,PackedInt32Array([1,0,3,0,0,0,0,0]))==Mission.Wave.SHIELD,"offline engine spill changes wave colour")
	sim.time=7*Mission.STEP_DT
	sim.resolve_effect(u,PackedInt32Array([1,0,0,0,0,0,0,0]),1)
	check(sim.battle.fx.sparks.size()==72 and u.wave_frame(Mission.Wave.SHIELD,sim.time)==7 and u.wave_frame(Mission.Wave.GREEN,sim.time)==7,"repeat impact adds sparks without restarting overlapping waves")
	sim.time+=Mission.STEP_DT
	check(u.wave_frame(Mission.Wave.SHIELD,sim.time)==-1,"eight ticks per wave")
	u.start_wave(Mission.Wave.SHIELD,sim.time)
	check(u.wave_frame(Mission.Wave.SHIELD,sim.time)==0,"expired wave can restart")
	var carrier:=sim.spawn(40,0,Vector2(400,400),"")
	var droid:=sim.spawn(42,0,Vector2(500,400),"")
	check(carrier.wave_bounds()==Rect2(carrier.bounds.position+Vector2(24,0),Mission.SHIP) and droid.wave_bounds().size==Vector2(23,23),"native carrier and droid overlays")
	for target in [sim.academy,sim.find_type(Mission.Kind.PACK)]:
		target.start_wave(Mission.Wave.GREEN,sim.time)
		check(target.wave_frame(Mission.Wave.GREEN,sim.time)==-1,"no overlay on class %d"%target.kind)

func test_effects():
	var sim:=Mission.new()
	var scout:=sim.explorers[0]
	var scrambler:=sim.find_type(10)
	check(not sim.battle.can_target(sim.find_type(53),scrambler) and sim.battle.can_target(scout,scrambler),"Scrambler targeting")
	var source:=sim.find_type(51)
	var ally:=sim.find_type(14)
	ally.pos=scout.pos
	scout.pos+=Vector2.RIGHT*96
	var hp:int=ally.hp[0]
	sim.battle.resolve_area(ally.pos,5,source)
	check(ally.hp[0]<hp and scout.hp[0]==30,"friendly hull at impact takes damage")
	for tech in [0,1]:
		var bomb:=sim.spawn(21,1,scout.pos+Vector2.RIGHT*36,"")
		bomb.hp[Mission.State.System.TECH]=tech
		hp=scout.hp[0]
		sim.resolve_effect(bomb,PackedInt32Array([100,0,0,0,0,0,0,0]),0); sim.settle_units()
		sim.battle.fly(); sim.battle.land()
		check((scout.hp[0]<hp)==(tech>0),"Bomb Droid blast with Tech %d"%tech)
	var matrix:=sim.spawn(68,0,scout.pos+Vector2.DOWN*250,"")
	sim.production=15
	sim.stock[105]=0
	sim.commands.select_unit(matrix)
	check(not sim.commands.order(scout.pos) and sim.production==15,"Omni-Repair needs gas before launch")
	sim.stock[105]=2
	hp=scout.hp[0]
	check(sim.commands.order(scout.pos) and not sim.commands.order(scout.pos) and scout.hp[0]==hp and sim.stock[105]==1 and sim.production==0,"Omni-Repair pays once at launch")
	for i in 100: sim.battle.fly_repairs(); sim.battle.land()
	check(scout.hp[0]>hp and sim.battle.repairs.is_empty(),"repair on arrival")
	check(scout.wave_frame(Mission.Wave.GREEN,sim.time)==0,"repair matrix emits green wave")

func test_shield_bar():
	var sim:=Mission.new()
	sim.units.clear()
	var ship:=sim.spawn(33,0,Vector2(500,500),"")
	var foe:=sim.spawn(33,1,Vector2(560,500),"")
	var top:int=ship.maximum[0]
	sim.battle.targets[ship]=foe
	check(ship.share(0)==Vector2.ONE and not ship.shows_bar(),"a whole ship that aims has no bar")
	sim.resolve_effect(ship,PackedInt32Array([5,0,0,0,0,0,0,0]),1)
	check(ship.shows_bar() and is_equal_approx(ship.share(0).x,(top-5.0)/top) and ship.share(0).y==1,"a hit shortens the bar")
	sim.resolve_effect(ship,PackedInt32Array([0,10,0,0,0,0,0,0]),1)
	var cut:=float(top-10)/top
	check(ship.hp[0]==ship.maximum[0] and ship.shows_bar() and ship.share(0).is_equal_approx(Vector2(cut,cut)),"a lost maximum stays visible at full shield")
	sim.resolve_effect(ship,PackedInt32Array([-100,-10,0,0,0,0,0,0]),0)
	check(not ship.shows_bar(),"a full repair hides the bar")
	ship.maximum[0]=110
	ship.hp[0]=110
	check(not ship.shows_bar(),"the hit limit of 100 is not a loss")
	ship.maximum[0]=top
	ship.hp[0]=top
	for i in ship.threshold: sim.credit(ship)
	check(ship.level==2 and ship.share(0).y==1,"a promotion raises the whole bar")
	var before:=ship.full.duplicate()
	check(before==ship.maximum and range(4).all(func(i): return ship.lost(i)==0),"a whole ship has lost nothing")
	sim.resolve_effect(ship,PackedInt32Array([0,0,3,4,0,before[2],0,0]),1)
	check(ship.lost(1)==4 and ship.share(1).is_equal_approx(Vector2(before[1]-4,before[1]-4)/before[1]),"lost engine maximum is remembered")
	check(ship.lost(2)==before[2] and ship.share(2)==Vector2.ZERO and ship.lost(3)==0,"a destroyed system is fully lost")
	sim.resolve_effect(ship,PackedInt32Array([0,0,0,-2,0,0,0,0]),0)
	check(ship.lost(1)==2,"a repaired maximum is no longer lost")
	sim.completed=[30]
	sim.mother.maximum[1]=60
	sim.mother.full[1]=60
	sim.regenerate()
	sim.mother.maximum[1]-=5
	check(sim.mother.lost(1)==5,"a loss counts from the maximum raised by a reward")
	sim.completed=[]
	var driver:=sim.spawn(51,1,Vector2(700,500),"")
	driver.configure(51,1,driver.rows,[1,51,29,20,50,50,100,100,100,100,100,100]+Array(driver.stats.slice(4)))
	check(driver.maximum[0]==50 and not driver.shows_bar(),"a sector ship with its own maximum starts whole")
	driver.configure(51,1,driver.rows,[1,51,29,20,50,50,0,0,100,100,100,100]+Array(driver.stats.slice(4)))
	check(driver.lost(1)==0,"a hull without an engine has not lost it")

# CD 0x2E906..0x2F172. Only ships need the main base.
func test_order_rules():
	var sim:=Mission.new()
	sim.units.assign([sim.mother])
	sim.production=15
	for code in Mission.MATERIALS: sim.stock[code]=100
	sim.research[58].slots.assign(range(16))
	var allowed:=func() -> Array: return range(16).filter(func(slot): return sim.construction.requirement(slot).is_empty())
	check(allowed.call()==[0,8,9,10,11,14],"without a base: buildings only %s"%[allowed.call()])
	var base:=sim.spawn(70,0,Vector2(600,600),"")
	check(allowed.call()==[1,2,3,4,5,6,7,8,9,10,11,14],"a base opens ships and closes itself")
	sim.spawn(62,0,Vector2(900,600),"")
	check(allowed.call()==[1,2,3,4,5,6,7,8,9,10,12,13,14],"one droid factory at a time")
	sim.spawn(66,0,Vector2(1200,600),"")
	sim.units.erase(base)
	check(allowed.call()==[0,8,9,10,12,13,15],"droids and the ability outlive the base")
	sim.production=0
	check(sim.construction.requirement(8).is_empty() and not sim.construction.restriction(8).is_empty(),"charge is not a requirement")
	sim.research[58].slots.assign([0])
	check(not sim.construction.requirement(8).is_empty(),"closed technology")

# CD 0x2E1E2..0x2E229: command 5 needs the station alone in the selection.
func test_bomb_click():
	var sim:=Mission.new()
	sim.units.clear()
	var bomb:=sim.spawn(55,0,Vector2(500,500),"")
	var scout:=sim.spawn(33,0,Vector2(300,300),"")
	var commands:=sim.commands
	commands.click_unit(bomb)
	check(sim.selected==[bomb] and sim.battle.shots.is_empty(),"first click selects the Bomb")
	commands.click_unit(scout)
	commands.click_unit(bomb)
	check(sim.selected==[bomb] and sim.battle.shots.is_empty(),"click after another choice selects again")
	commands.click_unit(bomb,true)
	commands.click_unit(bomb,true)
	check(sim.battle.shots.is_empty(),"Shift click never detonates")
	for i in 3: commands.select_unit(bomb)
	check(sim.battle.shots.is_empty(),"last built key never detonates")
	commands.click_unit(bomb)
	check(sim.battle.shots.size()==1,"second click detonates")
	var foreign:=sim.spawn(55,1,Vector2(700,500),"")
	sim.battle.shots.clear()
	for i in 2: commands.click_unit(foreign)
	check(sim.battle.shots.is_empty(),"enemy Bomb is only inspected")

# A port addition, the CD has no double click.
func test_select_same_type():
	var sim:=Mission.new()
	sim.units.clear()
	var ships:Array[Mission.Unit]=[]
	for x in [100,200,300,900]: ships.append(sim.spawn(33,0,Vector2(x,300),""))
	var other:=sim.spawn(0,0,Vector2(200,400),"")
	sim.spawn(33,1,Vector2(250,350),"")
	var view:=Rect2(0,0,600,600)
	sim.commands.select_same(ships[1],view)
	check(sim.selected==[ships[1],ships[0],ships[2]],"own ships of one type on screen, the clicked one leads")
	sim.commands.select_unit(other)
	sim.commands.select_same(ships[1],view,true)
	check(sim.selected==[other,ships[1],ships[0],ships[2]],"Shift adds the type without repeats")
	sim.commands.select_same(ships[1],view,true)
	check(sim.selected.size()==4,"second Shift double click changes nothing")

func test_support_orders():
	var sim:=Mission.new()
	sim.rng.seed=1234
	sim.units.clear()
	var repair:=sim.spawn(34,0,Vector2(200,300),"")
	var scout:=sim.spawn(33,0,Vector2(340,300),"")
	var enemy:=sim.spawn(33,1,Vector2(300,220),"")
	scout.hp[2]=1
	enemy.hp[2]=1
	repair.heading=PI/2
	repair.readiness=10
	sim.battle.auto_repair(repair)
	check(sim.battle.targets.get(repair)==scout,"automatic Tech Repair selects the damaged ally")
	sim.battle.auto_repair(repair)
	var shot=sim.battle.repairs[0]
	check(shot.pos==Vector2(206,292) and shot.primary==4 and shot.secondary==4 and shot.speed==3,"Tech Repair muzzle and both headings")
	scout.pos+=Vector2(20,50)
	for i in 80: sim.battle.fly_repairs(); sim.battle.land()
	check(scout.hp[2]==10 and repair.xp==1 and enemy.hp[2]==1,"moving repair contact and experience")
	var statcon:=sim.spawn(69,0,Vector2(100,300),"")
	enemy.hp[3]=3
	sim.battle.launch_station_charge(statcon,enemy.pos)
	check(enemy.owner==1,"Controller has no effect before contact")
	for i in 100: sim.battle.fly_repairs(); sim.battle.land()
	check(enemy.owner==0 and enemy.hp[3]==enemy.maximum[3],"Controller captures at zero Control")
	sim=Mission.new()
	sim.find_type(72).owner=0
	sim.research[60].slots.assign([14,15])
	sim.stock[105]=5
	sim.production=15
	check(not sim.construction.build(47,Vector2(200,300)) and sim.production==15,"Omni-Repair needs a Matrix")
	check(sim.construction.build(46,Vector2(383,336)) and sim.owned(68)!=null,"Trium Repair Matrix placement")
	sim.production=15
	check(sim.construction.build(47,Vector2(200,300)) and sim.stock[105]==0 and sim.production==0 and sim.battle.repairs.size()==1,"Matrix and one launch consume five gas")

func test_production_particles():
	var sim:=Mission.new()
	var fx=sim.battle.fx.destruction
	fx.rng.seed=1234
	var pulses:=[]
	sim.pulse.connect(func(point,_color): pulses.append(point))
	check(not fx.active(),"no production particles for preplaced BASIC objects")
	sim.production=15
	check(not sim.construction.build(57,sim.mother.pos) and not fx.active(),"blocked construction produces no burst")
	var before:=sim.rng.state
	check(sim.construction.build(49) and fx.fragments.size()==24 and fx.blasts.is_empty(),"ship production emits two bursts without an explosion")
	var ship:=sim.last_built
	var valid:=true
	var rows:={}
	for part in fx.fragments:
		var delta:Vector2=(part.endpoint-ship.pos).abs()
		var speed:float=maxf(absf(part.velocity.x),absf(part.velocity.y))
		valid=valid and part.pos==ship.pos and part.frame==1 and speed>=2 and speed<=5
		valid=valid and minf(delta.x,delta.y)>=35 and maxf(delta.x,delta.y)<=95
		rows[part.row]=true
	check(valid and rows.size()==6 and rows.keys().all(func(row): return row>=24 and row<30),"production uses six CD variants, launch anchor and speed")
	check(before==sim.rng.state and pulses.is_empty(),"production neither changes combat rolls nor emits a command ring")
	ship.pos+=Vector2.RIGHT*120
	for i in 3: fx.advance()
	check(fx.fragments[0].pos.distance_to(ship.pos)>100,"particles stay at the exit when the ship leaves")
	sim.production=15
	check(sim.construction.build(57,Vector2(407,336)) and fx.fragments.size()==48 and pulses.is_empty(),"tower placement overlaps the first burst")
	for i in 12: fx.advance()
	check(not fx.fragments.is_empty() and fx.fragments.all(func(p): return p.frame==13),"only the second burst remains after 15 ticks")
	for i in 3: fx.advance()
	check(not fx.active(),"production particles expire without lingering flashes")
	for kind in [40,42,61,68,73]:
		var u:=sim.construction.produce(kind,2,Vector2(800,600),"")
		var shift:Vector2={40:Vector2(1,0),42:Vector2.ZERO,61:Vector2(0,-1),68:Vector2(1,-1),73:Vector2(-1,1)}[kind]
		check(fx.fragments.size()==24 and fx.fragments.all(func(p): return p.pos==u.pos+shift and p.row>=24),"production anchor and neutral palette for type %d"%kind)
		for i in 15: fx.advance()

func test_build_sites():
	var sim:=Mission.new()
	sim.terrain_solid.clear()
	sim.explored.fill(1)
	for pair in [[Vector2i(20,14),Vector2i(11,7)],[Vector2i(3,4),Vector2i.ZERO],[Vector2i(155,115),Vector2i(140,105)]]:
		sim.mother.pos=sim.nav.get_point_position(pair[0])
		check(sim.construction.build_window()==Rect2i(pair[1],Vector2i(20,15)),"CD viewport at %s"%pair[0])
	sim.mother.pos=sim.nav.get_point_position(Vector2i(80,60))
	var window:=sim.construction.build_window()
	sim.units.assign([sim.mother])
	for id in [48,56,57,58,59,62]:
		var valid:=true
		for x in [70,71,80,90,91]:
			for y in [52,53,60,67,68]:
				if x==80 and y==60: continue
				var cursor:=Vector2(x,y)*Mission.CELL+Vector2(12,12)
				var allowed:bool=x>=71 and x<=90 and y>=53 and y<=67
				if sim.construction.placement_issue(id,cursor).is_empty()!=allowed: valid=false
		check(valid,"CD cursor limit on axes and diagonals %d"%id)
	sim.mother.pos=sim.nav.get_point_position(Vector2i(20,14))
	var far:=Vector2(90,67)*Mission.CELL
	check(sim.construction.placement_issue(57,far,window).is_empty() and not sim.construction.placement_issue(57,far).is_empty(),"moving flagship leaves active window fixed")
	sim.units.append(sim.explorers[0])
	var scout:=sim.explorers[0]
	var click:=Vector2i(140,100)
	var point:=Vector2(click*Mission.CELL)+Vector2(12,12)
	for spec in [[57,2,2],[56,2,4],[62,4,4],[48,6,6]]:
		var id:int=spec[0]
		var span:=Vector2i(spec[1],spec[2])
		var first:=click+Vector2i(1,0)-span/2
		var area:=sim.construction.site(id,point)
		var clear:=sim.construction.site_issue(area).is_empty()
		var same_tile:=sim.construction.site(id,point-Vector2(12,12))==area and sim.construction.site(id,point+Vector2(11,11))==area
		check(clear and same_tile and sim.construction.site_issue(sim.construction.site(id,Vector2(2892,348))).is_empty(),"footprint alone ignores cursor distance %d"%id)
		var terrain_ok:=true
		var fog_ok:=true
		var ship_ok:=true
		for x in range(-1,span.x+1):
			for y in range(-1,span.y+1):
				var cell:=first+Vector2i(x,y)
				var outside:=not Rect2i(first,span).has_point(cell)
				var index:=cell.y*Mission.GRID.x+cell.x
				sim.explored[index]=0
				if sim.construction.site_issue(area).is_empty()!=outside: fog_ok=false
				sim.explored[index]=1
				sim.terrain_solid[cell]=true
				if sim.construction.site_issue(area).is_empty()!=outside: terrain_ok=false
				sim.terrain_solid.erase(cell)
				scout.pos=sim.nav.get_point_position(cell)
				var overlaps:=Rect2i(first,span).intersects(Rect2i(cell+Vector2i.UP,Vector2i(2,2)))
				if sim.construction.site_issue(area).is_empty()==overlaps: ship_ok=false
				scout.pos=scout.home
		check(fog_ok and terrain_ok and ship_ok,"CD footprint %d fog, rock and ship edges"%id)
		var corner:=Vector2((span/2-Vector2i(1,0))*Mission.CELL)
		check(sim.construction.site_issue(sim.construction.site(id,corner)).is_empty() and not sim.construction.site_issue(sim.construction.site(id,corner-Vector2.ONE)).is_empty(),"CD map corner %d"%id)

	# Explore with a scout, then leave before placing the tower.
	sim=Mission.new()
	sim.terrain_solid.clear()
	sim.production=Mission.CAPACITY
	var before:=sim.stock.duplicate()
	sim.mother.pos=sim.nav.get_point_position(click-Vector2i(8,0))
	check(not sim.construction.build(57,point) and sim.production==Mission.CAPACITY and sim.stock==before,"unexplored site costs nothing")
	sim.mother.pos=sim.mother.home
	scout=sim.explorers[0]
	scout.pos=point
	sim.update_exploration()
	scout.pos=scout.home
	sim.update_exploration()
	check(not sim.construction.build(57,point) and sim.production==Mission.CAPACITY and sim.stock==before,"explored terrain outside viewport costs nothing")
	sim.mother.pos=sim.nav.get_point_position(click-Vector2i(8,0))
	check(sim.construction.build(57,point) and sim.cell_at(sim.last_built.pos)==click,"build on explored terrain once flagship is near")

func test_factory_exit():
	# BASIC Terran base has its lower left cell at (20,20).
	for id in [49,55]:
		var sim:=Mission.new()
		var base:=sim.owned(73)
		sim.units.assign([base,sim.mother])
		sim.mother.pos=Vector2(1200,1200)
		sim.terrain_solid.clear()
		sim.movement.rebuild_paths()
		for i in 45: sim.training.study(61)
		for code in Mission.MATERIALS: sim.stock[code]=100
		for expected in [Vector2i(22,14),Vector2i(24,14)]:
			sim.production=15
			# Leave the first Explorer in place for the second order.
			var order:int=49 if expected.x==22 else id
			var built:=sim.construction.build(order)
			check(built and Vector2i((sim.last_built.hull_anchor()/Mission.CELL).floor())==expected,"CD player exit %d at %s"%[order,expected])
		sim.units.assign([base,sim.mother])
		sim.production=15
		check(sim.construction.build(id) and Vector2i((sim.last_built.hull_anchor()/Mission.CELL).floor())==Vector2i(22,14),"free north exit reused for %d"%id)
		for x in range(16,30): sim.terrain_solid[Vector2i(x,14)]=true
		sim.movement.rebuild_paths()
		sim.production=15
		check(sim.construction.build(id) and Vector2i((sim.last_built.hull_anchor()/Mission.CELL).floor())==Vector2i(26,16),"blocked north edge continues clockwise for %d"%id)
		for x in range(16,30):
			for y in range(13,23): sim.terrain_solid[Vector2i(x,y)]=true
		sim.movement.rebuild_paths()
		sim.production=15
		sim.bay_goal=0
		var stock:=sim.stock.duplicate()
		var count:=sim.units.size()
		check(not sim.construction.build(id) and sim.units.size()==count and sim.stock==stock and sim.production==15 and sim.bay_goal==0,"blocked base rejects %d without spending or opening bay"%id)

func test_build_bay():
	var sim:=Mission.new()
	sim.resources.clear()
	check(sim.bay_frame==0 and sim.bay_goal==0 and not sim.construction.build(49) and sim.bay_goal==0,"no bay opening on load or rejected order")
	sim.production=15
	check(sim.construction.build(49) and sim.bay_frame==0 and sim.bay_goal==15,"Explorer signals flagship bay")
	var frames:=true
	for tick in range(1,31):
		sim.tick(Mission.STEP_DT)
		frames=frames and sim.bay_frame==15-absi(15-tick)
	check(frames and sim.shuttles.is_empty() and sim.bay_goal==0,"build animation 0..15..0 without shuttle")
	sim.production=15
	check(not sim.construction.build(57,sim.mother.pos) and sim.bay_goal==0,"blocked placement leaves bay closed")
	check(sim.construction.build(57,Vector2(407,336)) and sim.bay_goal==15,"Missile Base opens bay")
	sim.tick(21*Mission.STEP_DT)
	sim.production=15
	check(sim.bay_frame==9 and sim.construction.build(49) and sim.bay_frame==9,"repeat order preserves closing frame")
	sim.tick(Mission.STEP_DT)
	check(sim.bay_frame==10,"repeat order reverses closing direction")
	sim.tick(1.0)
	sim.mother.readiness=Mission.State.READY
	sim.mineral_rng.seed=17
	sim.mining.drop_item(sim.mother.pos+Vector2(132,0),106,3)
	sim.tick(8*Mission.STEP_DT)
	check(sim.shuttles.size()==1 and not sim.shuttles[0].cargo and sim.bay_frame==7,"shuttle launches at frame 7")
	sim.production=15
	check(sim.construction.build(49),"build while shuttle is away")
	sim.tick(8*Mission.STEP_DT)
	check(sim.shuttles.size()==1 and not sim.shuttles[0].cargo and sim.bay_frame==15,"outbound shuttle does not erase build animation")
	var stock:int=sim.stock[106]
	sim.tick(6.0)
	check(sim.shuttles.is_empty() and sim.bay_frame==0 and sim.stock[106]==stock+3,"overlapping order keeps delivery and closes bay")

func test_production():
	var sim:=Mission.new()
	check(sim.stock[106]==40 and sim.stock[103]==35 and sim.production==0,"BASIC production and resources")
	check(not sim.construction.build(49) and not sim.construction.build(0),"cold production and missing treaty")
	sim.tick(494*Mission.STEP_DT)
	check(sim.production==14 and not sim.construction.build(49),"one tick short of full charge")
	sim.tick(Mission.STEP_DT)
	var crystal:=sim.crystals
	check(sim.production==15 and sim.construction.build(49) and sim.explorers.size()==5,"Explorer exits Terran base")
	check(sim.production==9 and sim.crystals==crystal-2 and sim.stock[106]==36 and not sim.construction.build(49),"pay once and lock all orders")
	sim.tick(198*Mission.STEP_DT)
	var snapshot:=sim.stock.duplicate()
	check(is_equal_approx(sim.construction.recharge_after(57),19.8) and is_equal_approx(sim.construction.recharge_after(49),9.9),"predicted cooldown matches CD charge drain")
	check(not sim.construction.build(57,sim.mother.pos) and not sim.construction.build(57,Vector2(3000,2240)) and sim.production==15 and sim.stock==snapshot,"blocked and unexplored sites cost nothing")
	check(sim.construction.build(57,Vector2(407,336)) and sim.production==3 and sim.nav.is_point_solid(sim.cell_at(sim.last_built.pos)),"place Missile Base and reserve footprint")
	sim=Mission.new()
	for i in 50: sim.training.study(61)
	sim.production=15
	check(not sim.construction.build(0,Vector2(384,336)),"missing plasma")
	sim.stock[104]=20
	check(sim.construction.build(0,Vector2(384,336)) and sim.construction.charge_period()==29 and sim.construction.unlocked(8),"Computron Base accelerates production")
	sim.tick(319*Mission.STEP_DT)
	check(sim.construction.build(8,Vector2(503,216)) and sim.last_built in sim.schools,"place Programming")
	for i in 45: sim.training.study(58)
	sim.production=15
	check(sim.construction.build(10,Vector2(623,216)),"place Teleportal")
	sim.commands.select_unit(sim.last_built)
	check(sim.commands.order(sim.mother.pos) and sim.mother.pos.distance_to(sim.last_built.pos)<80 and sim.explorers[0].pos.x==719,"transfer one ship")
	sim.production=15
	check(sim.construction.build(1) and sim.last_built.mobile and sim.last_built.kind==0,"XPLR production")

func test_terran_orders():
	var sim:=Mission.new()
	sim.production=15
	check(not sim.construction.build(50) and not sim.construction.build(60),"new orders require academy projects")
	for i in 45: sim.training.study(61)
	check(not sim.construction.build(60) and not sim.construction.build(61) and not sim.construction.build(63),"orders require Droid HQ or StatCon")
	for id in [58,59,62]:
		var placed:=false
		for x in range(13,27):
			if placed: break
			for y in range(9,24):
				var point:=Vector2(x*24+23,y*24)
				if not sim.construction.site_issue(sim.construction.site(id,point)).is_empty(): continue
				sim.production=15
				placed=sim.construction.build(id,point)
				break
		check(placed and sim.last_built.kind==Mission.Research.kind_for(id),"Terran station %d"%id)
	for code in Mission.MATERIALS: sim.stock[code]=100
	for id in [49,50,51,52,53,54,55,60,61]:
		sim.production=15
		var stock:=sim.stock.duplicate()
		var count:=sim.units.size()
		sim.bay_goal=0
		var built:=sim.construction.build(id)
		var u:=sim.last_built
		var kind:=Mission.Research.kind_for(id)
		check(built and sim.units.size()==count+1 and u.kind==kind and u.mobile and u.owner==0,"produce %d as mobile unit %d"%[id,kind])
		if not built: continue
		check(sim.bay_goal==15,"ship or droid %d opens bay"%id)
		var size:=Vector2(92,46) if id==55 else (Vector2(23,23) if id in [60,61] else Mission.SHIP)
		check(u.frame.size==size and not sim.occupied(u.bounds,[u]),"free berth for %d"%kind)
		var cost:Array=sim.data.costs[id]
		for index in Mission.MATERIALS.size(): stock[Mission.MATERIALS[index]]-=int(cost[index])
		check(sim.stock==stock and sim.production==15-int(cost[5]) and not sim.construction.build(id),"charge once for %d"%kind)
		sim.commands.select_unit(u)
		check(sim.commands.order(Vector2(335,240)) and u.under_way,"move production unit %d"%kind)
		sim.commands.halt()
	check(sim.explorers.size()==5,"scout shortcut excludes specialists")
	var trainees:=sim.units.filter(func(u): return u.mobile and u!=sim.mother)
	for u in trainees: u.pos=sim.academy.pos+Vector2.LEFT*(24+u.frame.size.x/2)
	for i in 5:
		sim.training.teach(sim.academy)
	check(trainees.all(func(u): return u.level==2),"academy trains all Terran ship classes")

	var hq:=sim.owned(65)
	sim.commands.destroy(hq); sim.settle_units()
	sim.production=15
	var before:=sim.stock.duplicate()
	check(not sim.construction.build(61) and sim.production==15 and sim.stock==before,"no charge after HQ demolition")
	var station:=sim.owned(69)
	sim.bay_goal=0
	check(sim.construction.build(63,station.pos+Vector2.RIGHT*120) and sim.production==0 and sim.battle.repairs.size()==1,"Controller launches from StatCon")
	check(sim.bay_goal==0,"Controller is not a production spawn")
	sim=Mission.new()
	for i in 45: sim.training.study(61)
	sim.production=15
	check(sim.construction.build(59,Vector2(383,336)),"place HQ at base")
	for i in 16: sim.construction.release_droid(sim.owned(65),12)
	before=sim.stock.duplicate()
	sim.production=15
	check(not sim.construction.build(60) and sim.stock==before and sim.production==15,"blocked droid exits do not cost anything")

func test_terran_fleet():
	var sim:=Mission.new()
	for i in 45: sim.training.study(61)
	sim.production=15
	check(sim.construction.build(59,Vector2(383,336)),"Droid HQ available after research")
	for id in [55,60,61,53]:
		var wait:=sim.construction.cooldown()
		sim.tick(wait-Mission.STEP_DT)
		check(not sim.construction.build(id),"order waits for last charge %d"%id)
		sim.tick(Mission.STEP_DT)
		check(sim.construction.build(id),"normal cooldown allows %d"%id)
	var carrier:=sim.owned(40)
	var droid:=sim.owned(42)
	var rocket:=sim.owned(37)
	if not carrier or not droid or not rocket: return
	sim.units.assign([carrier,droid,rocket])
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	carrier.pos=Vector2(286,240)
	droid.pos=Vector2(251.5,323.5)
	rocket.pos=Vector2(263,384)
	sim.battle.order_rng.seed=1
	sim.commands.select_box(Rect2(200,190,170,230),false)
	check(sim.selected.size()==3 and sim.commands.order(Vector2(527,312)),"order mixed hulls by rectangle")
	var clear:=true
	for i in 400:
		sim.step_units()
		for a in sim.units:
			for b in sim.units:
				if a!=b and a.reserved.intersects(b.reserved): clear=false
	check(clear and sim.units.all(func(u): return u.course.is_empty() and u.pos.x>450),"carrier, droid and ROC4 reserve distinct footprints")
	# Same passage for a single-cell droid and a four-cell carrier.
	for y in range(Mission.GRID.y):
		if y!=13: sim.terrain_solid[Vector2i(25,y)]=true
	sim.movement.rebuild_paths()
	sim.commands.select_unit(droid)
	sim.commands.order(Vector2(779.5,323.5))
	for i in 200: sim.step_units()
	sim.commands.select_unit(carrier)
	sim.commands.order(Vector2(782,240))
	for i in 400: sim.step_units()
	check(droid.pos.x>720 and carrier.bounds.end.x<=600,"only droid fits one-cell opening")

func test_weapon_dispatch():
	var sim:=Mission.new()
	sim.units.clear()
	var v:=sim.spawn(33,1,Vector2(644,500),"")
	var battle=sim.battle
	var sounds:Array[int]=[]
	var places:Array[Vector2]=[]
	sim.sound.connect(func(index:int,at:Vector2):
		sounds.append(index)
		places.append(at))
	for kind in [0,33,3,5,11,26,27,37,52,66]:
		var gun:=sim.spawn(kind,0,Vector2(500,500),"")
		var reset:int=gun.stats[8]
		for level in range(1,8):
			if level>1:
				if kind>=44: break
				for j in gun.threshold: gun.gain_credit()
			battle.shots.clear()
			gun.readiness=10
			if kind in battle.GUIDED: battle.launch(gun,v)
			else: battle.fire_driver(gun,v)
			var delayed:bool=kind in [3,5] and level==7
			check(gun.readiness==(8 if delayed else reset) and battle.shots.size()==gun.volley_size,"dispatch %d level %d"%[kind,level])
			if delayed:
				gun.hp[2]=0
				gun.recharge(1)
				check(gun.readiness==8,"damaged Tech delays second round %d"%kind)
				gun.recharge(0)
				battle.fire_driver(gun,v)
				check(battle.shots.size()==1,"second round waits %d"%kind)
				gun.recharge(0)
				battle.fire_driver(gun,v)
				check(battle.shots.size()==2 and gun.readiness==reset and not gun.follow_up,"second round resets %d"%kind)
			if kind in [0,33]:
				var model:=0 if kind==0 else 16
				check(places.back()==gun.pos and sounds.back()==(0 if kind==0 else 35) and battle.shots.all(func(s): return s.model==model),"CD scout sound and model %d level %d"%[kind,level])
			if kind==11 and level==7:
				check(battle.shots[0].secondary==8 and battle.shots[1].secondary==8,"parallel Scout salvo")
			if kind==37 and level==7:
				check(battle.shots.map(func(s): return s.secondary)==[8,6,2,0],"ROC4 spread")
			if kind==27:
				check(battle.shots[0].extra_radius==(35 if level>=4 else 40) and battle.shots.back().extra_radius==40,"Devastator blast %d"%level)
			if kind==66:
				check(battle.shots[0].endpoint==v.pos and battle.shots[0].extra_radius==30,"Foldspacer precision and blast")

	# 21px hull + 30px Foldspacer impact, strict boundary at 51.
	sim.units.clear()
	battle.shots.clear()
	var station:=sim.spawn(66,0,Vector2(500,500),"")
	var aim:=Vector2(644,500)
	var center:=aim+Vector2(23,-23)
	var target:=sim.spawn(33,1,aim,"")
	station.readiness=10
	battle.fire_driver(station,target)
	sim.spawn(33,1,center+Vector2(50,0),"")
	sim.spawn(33,1,center+Vector2(51,0),"")
	battle.contacts=0
	for tick in 15: battle.fly(); battle.land()
	check(battle.contacts==2,"Foldspacer blast hits aim and inside neighbour only")

func test_terran_roles():
	var model:=Mission.new()
	var roc:=model.spawn(37,0,Vector2(359,216),"ROC4")
	var sizes:=[]
	for i in 7:
		sizes.append(roc.volley_size)
		for j in roc.threshold: roc.gain_credit()
	check(sizes==[1,1,1,2,2,3,4],"ROC4 volley increases at IV, VI and VII")
	for pair in [[36,51],[43,20]]:
		var unit:=model.spawn(pair[0],0,Vector2(287,216),"attacker")
		var victim:=model.find_type(pair[1])
		var hp:=victim.hp[0]
		model.contact(unit,victim)
		check(hp-victim.hp[0]>=11,"special damage bonus for %d"%unit.kind)

	var sim:=Mission.new()
	var scout:=sim.explorers[0]
	var repair:=sim.spawn(34,0,scout.pos+Vector2.LEFT*96,"Tech Repair")
	scout.hp[2]=1
	repair.readiness=10
	sim.commands.select_unit(repair)
	check(sim.commands.order(scout.pos) and scout.hp[2]==1,"Tech Repair accepts a damaged target")
	sim.tick(Mission.STEP_DT)
	check(sim.battle.repairs.is_empty() and repair.readiness==10,"Tech Repair waits for alignment")
	sim.tick(3*Mission.STEP_DT)
	check(sim.battle.repairs.size()==1 and repair.readiness==-34,"Tech Repair launches on alignment")
	for i in 24: sim.battle.fly(); sim.battle.land()
	check(scout.hp[2]==10,"Tech Repair restores Tech on arrival")
	var switcher:=sim.spawn(35,0,Vector2(359,240),"Switcher")
	switcher.readiness=10
	sim.commands.select_unit(switcher)
	var old:=switcher.pos
	check(sim.commands.order(sim.mother.pos) and sim.mother.pos==old,"Switcher swaps allied ships")
	# CD 0xFD6D accepts classes 0, 1, 4 and 5 only, all of them 46x46.
	for kind in [40,42,61,66]:
		var field:=Mission.new()
		field.units.clear()
		field.terrain_solid.clear()
		field.movement.rebuild_paths()
		var actor:=field.spawn(35,0,Vector2(503,480),"Switcher")
		actor.readiness=10
		var other:=field.spawn(kind,0,Vector2(599,480),"Other")
		var place:=other.pos
		check(not field.commands.switch_places(actor,other) and actor.pos==Vector2(503,480) and other.pos==place and actor.readiness==10,"Switcher refuses hull %d"%kind)
	for kind in [36,37,38,40,42,43]:
		sim=Mission.new()
		var attacker:=sim.spawn(kind,0,Vector2(335,240),"attacker")
		var target:=sim.spawn(57,0,Vector2(407,240),"Target")
		sim.units.assign([attacker,target])
		sim.commands.select_unit(attacker)
		sim.rng.seed=1234
		check(sim.commands.order(target.pos),"order %d to attack training target"%kind)
		for i in 200:
			sim.step_units()
			sim.battle.update()
			if attacker.xp>0: break
		check(attacker.xp>0,"unit %d scores a hit"%kind)

func test_solinite_timing():
	var sector:=preload("res://scripts/world/units.gd").new()
	for fps in [20,30,60,144]:
		var sim:=Mission.new()
		sector.sim=sim
		var pack:=sim.find_type(Mission.Kind.PACK)
		pack.hull_frame=13
		var fragment:=Vector2(2000,2400)
		var wreck:=fragment+Vector2.RIGHT
		sim.mining.add_deposit(fragment,106,3,7)
		sim.mining.drop_item(wreck,106,2)
		sim.resources[wreck].period=2
		var start:=sim.mining.resource_frame(sim.resources[fragment])
		var slow:=sim.mining.resource_frame(sim.resources[wreck])
		var synced:=true
		var minerals:=true
		var samples:=[]
		for code in range(102,106):
			for period in [1,2]:
				var p:=Vector2(code,period)
				sim.mining.add_deposit(p,code,2,7)
				sim.resources[p].period=period
				samples.append(p)
		for i in range(2*fps):
			var tick:=floori(i*Mission.STEP_HZ/fps)
			var frame:=13+tick*2 if tick<2 else ((tick-2)*2)%16
			var tile:=Vector2(frame%8,floori(frame/8.0))*46
			for p:Vector2 in samples:
				var count:=16 if p.x<104 else 8
				minerals=minerals and sim.mining.resource_frame(sim.resources[p])==(7+floori(tick/p.y))%count
			synced=synced and sector.art(pack).position==tile
			synced=synced and sim.mining.resource_frame(sim.resources[fragment])==(start+tick)%16
			synced=synced and sim.mining.resource_frame(sim.resources[wreck])==(slow+floori(tick/2.0))%16
			sim.tick(1.0/fps)
		check(minerals,"eight DOS resource clocks at %d FPS"%fps)
		check(synced,"solinite 13,15,0 then 400 ms cycle and independent pickups at %d FPS"%fps)
	sector.free()

func test_fog():
	var sim:=Mission.new()
	var scout:=sim.explorers[0]
	var point:=Vector2(2423,1680)
	var cell:=Vector2i((point/Mission.CELL).floor())
	var enemy:=sim.spawn(53,1,point,"")
	sim.commands.select_unit(scout)
	check(scout.stats[28]==4 and sim.is_explored(sim.cell_at(scout.pos)),"BASIC Explorer uses field sight")
	check(not sim.is_explored(Vector2i(-1,1)) and not sim.is_explored(Mission.GRID),"fog bounds")
	check(sim.fog_tile(cell)==1 and not sim.known_unit(enemy) and not sim.commands.player_unit_at(point,0),"fog hides enemy and its tooltip")
	sim.commands.order(point)
	check(not sim.battle.pursuit.has(scout) and not sim.battle.targets.has(scout),"blind order cannot acquire hidden target")
	sim.commands.halt()
	var before:=sim.discoveries.size()
	scout.pos=point-Vector2(72,0)
	sim.update_exploration()
	check(sim.discoveries.size()-before==52,"four-cell circle from lower-left CD anchor")
	check(sim.known_unit(enemy) and sim.commands.player_unit_at(point,0)==enemy and sim.fog_tile(cell)==0,"reveal enemy and select it")
	check(sim.commands.order(point) and sim.battle.pursuit.get(scout)==enemy,"attack after reveal")
	scout.pos=Vector2(719,360)
	sim.update_exploration()
	check(sim.is_explored(cell) and sim.known_unit(enemy),"scouted terrain persists after departure")
	sim.commands.select_unit(enemy)
	enemy.pos+=Vector2(500,0)
	sim.update_exploration()
	check(sim.selected.is_empty() and not sim.known_unit(enemy),"enemy cannot reveal terrain or be followed into fog")
	var known:=sim.discoveries.size()
	sim.update_exploration()
	check(known==sim.discoveries.size(),"stationary ships do not dirty fog")
	# CD edge table from tools/probe_combat.py, N/E/S/W bits.
	var offsets:=[Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
	var expected:=[0,4,5,6,2,4,7,6,3,9,3,9,8,9,8,9]
	for mask in 16:
		for i in 4:
			var p:Vector2i=cell+offsets[i]
			sim.explored[p.y*Mission.GRID.x+p.x]=0 if mask&(1<<i) else 1
		check(sim.fog_tile(cell)==expected[mask],"CD fog neighbours %d"%mask)

func test_solinite():
	var sim:=Mission.new()
	var scout:=sim.explorers[0]
	var pack:=sim.commands.point_unit(Vector2(65*24+23,21*24),0)
	var other:=sim.commands.point_unit(Vector2(64*24+23,23*24),0)
	var cell:=sim.cell_at(pack.pos)
	# BASIC's initial Explorer has four cells of sight. Scout the
	# deposit first, then return to the original firing distance.
	scout.pos=pack.pos+Vector2.LEFT*72
	sim.update_exploration()
	scout.pos=pack.pos+Vector2.LEFT*120
	sim.rng.seed=1234
	sim.tick(4)
	check(pack.hp[0]==100 and not sim.battle.targets.has(scout) and not sim.commands.order(pack.pos),"pack needs explicit scout order")
	sim.commands.select_unit(scout)
	check(sim.commands.order(pack.pos),"order solinite attack")
	sim.tick(.05)
	check(pack.hp[0]==100 and sim.packs==0,"proximity never cracks solinite")
	var hits:=0
	var saw_flight:=false
	var previous:=100
	var existing:=sim.resources.keys()
	for i in 400:
		sim.tick(Mission.STEP_DT)
		if not sim.battle.shots.is_empty() and pack.hp[0]==100: saw_flight=true
		if pack.hp[0]==previous: continue
		hits+=1
		if hits<=3:
			check(previous-pack.hp[0] in [26,27] and sim.nav.is_point_solid(cell),"pack resists hit %d"%hits)
		previous=pack.hp[0]
		if not pack.alive: break
	check(saw_flight and hits==4 and scout.xp==4 and not pack.alive,"four guided hits and combat credit")
	var drops:=sim.resources.keys().filter(func(p): return p not in existing)
	check(drops.all(func(p): return sim.resources[p].fragment and sim.resources[p].period==1),"pack drops immediately collectible three-unit fragments")
	check(sim.packs==1 and drops.size()==15 and other.hp[0]==100 and pack not in sim.units,"only targeted pack bursts")
	check(not sim.nav.is_point_solid(cell),"pack destruction releases its cells")
	sim.tick(4)
	check(other.hp[0]==100 and not sim.battle.pursuit.has(scout),"no retarget to next pack")
	sim.commands.select_unit(sim.mother)
	sim.commands.select_unit(scout,true)
	check(sim.commands.order(other.pos) and sim.mother.course.is_empty() and sim.battle.pursuit.get(scout)==other,"mixed selection sends only scouts")
	sim.commands.halt()
	sim.tick(4)
	check(other.hp[0]==100,"halt cancels solinite fire")

func _initialize():
	test_burst_orders()
	test_components()
	test_hull_masks()
	test_landing_plan()
	test_cell_release()
	test_traffic()
	test_fog()
	test_demolition()
	test_destruction()
	test_salvage()
	test_build_sites()
	test_factory_exit()
	test_build_bay()
	test_production_particles()
	test_support_orders()
	test_production()
	test_terran_orders()
	test_weapon_dispatch()
	test_terran_roles()
	test_terran_fleet()
	test_waves()
	test_effects()
	test_droids()
	test_defenders()
	test_carrier_idle()
	test_carrier_wings()
	test_blockade()
	test_transit()
	test_station_animation()
	test_station_timing()
	test_ship_heads()
	test_idle_turrets()
	test_clock()
	test_systems()
	test_loudness()
	test_level_sound()
	test_effect_numbers()
	test_shield_bar()
	test_order_rules()
	test_bomb_click()
	test_select_same_type()
	test_academy()
	test_school_recharge()
	test_school_contact()
	test_faction_progression()
	test_all_panels()
	test_new_fleet()
	test_special_abilities()
	test_radio()
	test_paths()
	test_blocked_orders()
	test_building_approach(false)
	test_building_approach(true)
	test_obstructed_approach()
	test_mixed_lane()
	test_navigation_cd()
	test_basic_passing()
	test_basic_approach(false)
	test_basic_approach(true)
	test_close_attack()
	test_halt_ownership()
	test_control_groups()
	test_group()
	test_harvest()
	test_shuttle_rules()
	test_launch_interval()
	check(m.units.size()==48 and m.resources.size()==138 and m.explorers.size()==4,"load BASIC")
	# Subtract the DOS camera origin to compare with the 640x480 reference.
	var camera:=Vector2(129,142)
	check(m.mother.bounds==Rect2(camera+Vector2(351,171),Vector2(46,46)),"DOS mothership")
	check(m.find_type(61).bounds==Rect2(camera+Vector2(399,125),Vector2(46,92)),"DOS Academy")
	check(m.find_type(73).bounds==Rect2(camera+Vector2(351,217),Vector2(144,144)),"DOS base")
	check(m.explorers.back().bounds==Rect2(camera+Vector2(447,171),Vector2(46,46)),"DOS explorer")
	check(m.find_type(53).bounds==Rect2(1176,601,46,46),"DOS missile base")
	check(m.commands.point_unit(m.academy.pos+Vector2.UP*40,6)==m.find_type(61),"Academy top")
	check(m.commands.point_unit(m.academy.pos+Vector2(32,-12),6)==null,"empty space beside Academy")
	check(m.commands.point_unit(m.academy.pos+Vector2(32,12),6)==m.explorers.back(),"adjacent explorer")
	m.tick(1.0/60)
	check(m.explorers.back().xp==0,"wait for first wave")
	var berth:Vector2=m.mother.pos
	check(m.commands.order(Mission.FINISH),"accept order to the asteroid belt")
	for i in 4: m.step_units()
	check(not m.mother.course.is_empty() and m.mother.course[-1].distance_to(Mission.FINISH)<m.mother.pos.distance_to(Mission.FINISH),"flagship approaches the asteroid belt")
	m.commands.halt()
	check(not m.commands.order(Vector2.ZERO-Vector2(200,200)),"out-of-bounds click")
	# A step away the flagship no longer touches the academy.
	run_for(2)
	m.mother.pos=berth
	m.commands.select_box(Rect2(560,300,190,220),false)
	check(m.selected.size()==4,"box selection")
	check(m.commands.order(m.academy.pos),"order four explorers to Academy")
	run_for(160)
	var clear:=true
	for scout in m.explorers:
		for other in m.units:
			if scout!=other and scout.bounds.intersects(other.bounds): clear=false
	check(clear,"scouts stop clear of buildings and one another")
	check(m.best_level()==4 and m.crystals>=3 and m.terran.treaty,"1 / research, mining and training")
	check(not clipped,"movement around Academy")
	test_solinite_timing()
	test_solinite()
	print("Mission test failures: ", failures)
	quit(failures)
