extends "suite.gd"
# The BASIC mission, selection and orders.
var m=Mission.new()
var clipped:=false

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

func test_control_groups():
	var sim:=Mission.new()
	sim.terrain_solid.clear()
	sim.units.clear()
	sim.paths.rebuild()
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

func test_components():
	var field:=Mission.new()
	var parts:=[field.commands,field.construction,field.movement,field.mining,field.training]
	check(parts.all(func(part): return part.sim!=m and part.sim.movement==parts[2]),"each component uses its own mission")
	field.commands.group(false)
	check(m.commands.reply_count==0 and field.nav!=m.nav,"orders and grids isolated between missions")
	field=null
	check(parts.all(func(part): return part.sim==null),"components do not retain discarded mission")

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

func _initialize():
	test_components()
	test_fog()
	test_support_orders()
	test_clock()
	test_order_rules()
	test_bomb_click()
	test_select_same_type()
	test_control_groups()
	test_group()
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
	finish()
