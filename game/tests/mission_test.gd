extends SceneTree
const Mission=preload("res://scripts/mission.gd")
var m=Mission.new()
var failures:=0
var clipped:=false

func check(result:bool, case:String):
	if not result:
		printerr("FAIL  ",case)
		failures+=1
	else: print("OK  ",case)

func run_for(seconds:float):
	for i in roundi(seconds*60):
		m.tick(1.0/60)
		for ship in [m.mother]+m.explorers:
			if ship.course.is_empty() and i>0: continue
			var hull:Rect2=ship.bounds
			var first:=Vector2i((hull.position/Mission.CELL).floor())
			var last:=Vector2i(((hull.end-Vector2.ONE*0.001)/Mission.CELL).floor())
			for y in range(first.y,last.y+1):
				for x in range(first.x,last.x+1):
					if Vector2i(x,y) in m.terrain_solid: clipped=true
			for station in m.units:
				if station.kind>=50 and hull.intersects(station.bounds): clipped=true
				if station.mobile and station!=ship and hull.intersects(station.bounds): clipped=true

func test_group():
	var original=m
	m=Mission.new()
	m.group(true)
	var goal:=Vector2(431,240)
	check(m.order(goal),"group rounds Academy")
	run_for(22)
	var arrived:=true
	for scout in m.explorers:
		if not scout.course.is_empty() or scout.pos.distance_to(goal)>100: arrived=false
	check(arrived,"open field regroup")
	for i in 4:
		m.explorers[i].pos=Vector2(263+i*48,216)
		m.explorers[i].course.clear()
	for i in 15: m.explorers[0].gain_credit(true)
	check(m.order(Vector2(671,216),true),"Shift convoy order")
	run_for(18)
	var line:=true
	for i in 4:
		if m.explorers[i].pos!=Vector2(527+i*48,216): line=false
	check(line,"convoy holds order at 48 px spacing")
	var a=m.explorers[0]
	var b=m.explorers[1]
	a.pos=Vector2(287,216)
	b.pos=Vector2(527,216)
	m.select_unit(a)
	m.order(Vector2(575,216))
	m.select_unit(b)
	m.order(Vector2(239,216))
	run_for(16)
	check(a.pos.x>b.pos.x and a.course.is_empty() and b.course.is_empty(),"opposing ships pass")
	m=original

func test_paths():
	var sim:=Mission.new()
	var origin:=Vector2i(20,14)
	var beyond:=Vector2i(61,22)
	check(sim.nav.get_id_path(origin,beyond).is_empty(),"three stations close the passage")
	sim.stage=1
	sim.destroy(sim.find_type(53))
	check(sim.stage==1 and sim.nav.get_id_path(origin,beyond).is_empty(),"upper station alone leaves no passage")
	sim.destroy(sim.point_unit(Mission.PASS,1))
	check(sim.stage==2 and not sim.nav.get_id_path(origin,beyond).is_empty(),"lower route opens")
	check(not sim.order(Mission.BEACON),"packed solinite blocks the next corridor")
	sim.terrain_solid.clear()
	sim.units.clear()
	sim.resources.clear()
	for y in Mission.GRID.y:
		if y!=14: sim.terrain_solid[Vector2i(24,y)]=true
	sim.rebuild_paths()
	check(sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"24-pixel gap rejects 46-pixel hull")
	sim.terrain_solid.erase(Vector2i(24,13))
	sim.rebuild_paths()
	check(not sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"48-pixel gap admits hull")
	var corner:=sim.nav.get_id_path(Vector2i(22,13),Vector2i(23,14))
	check(corner.size()>2,"diagonal cannot cut the corner")

func test_harvest():
	var sim:=Mission.new()
	for code in range(102,107):
		var point:=sim.mother.pos+Vector2(120,0)
		sim.resources.clear()
		sim.resources[point]=code
		for i in 360:
			sim.tick(1.0/60)
			if sim.cargo!=0: break
		check(sim.cargo==code and not sim.resources.has(point) and sim.stock[code]==0,"pickup %d before credit"%code)
		sim.mother.pos+=Vector2(0,-24)
		for i in 240: sim.tick(1.0/60)
		check(sim.cargo==0 and sim.stock[code]==1 and sim.bay_frame==0,"delivery %d follows mothership"%code)
	sim.resources[sim.mother.pos+Vector2(24,0)]=107
	for i in 240: sim.tick(1.0/60)
	check(sim.sample==Vector2.ZERO and sim.resources.size()==1,"shuttle ignores intact packs")

func test_academy():
	var sim:=Mission.new()
	var scout=sim.explorers.back()
	var events:Array[int]=[]
	sim.sound.connect(func(n): events.append(n))
	check(sim.can_train(scout),"adjacent scout trains from spawn")
	var thresholds:=true
	for wave in range(1,51):
		sim.tick(sim.next_training-sim.time)
		thresholds=thresholds and sim.terran.completed()==floori(wave/5.0) and scout.level==mini(4,1+floori(wave/5.0))
		if wave==1:
			check(sim.academy_frame(scout)==0 and sim.academy_frame(sim.mother)==0,"shared pulse")
			check(sim.academy_frame(sim.academy)==-1 and sim.academy_frame(sim.explorers[0])==-1,"building and distant ship")
		if wave==15: check(sim.academy_frame(scout)==8,"gold on final promotion")
		if wave==16: check(sim.academy_frame(scout)==-1 and sim.academy_frame(sim.mother)==0,"only mother learning")
		if wave==45: check(sim.terran.slots.size()==16 and sim.computron.slots.is_empty(),"all Terran buttons before treaty")
	check(thresholds and sim.terran.treaty and sim.computron.slots==[0],"every fifth wave and treaty at 50")
	check(events.count(Mission.LEARN_SOUND)==50 and events.count(Mission.LEVEL_SOUND)==3 and events.count(Mission.TECH_SOUND[61])==10,"shared sound and thresholds")
	events.clear()
	sim.tick(2.5)
	check(sim.academy_frame(sim.mother)==-1 and not events.has(Mission.LEARN_SOUND),"silent at cap")
	var other=Mission.new()
	other.spawn(58,0,other.mother.pos-Vector2(48,0),"")
	other.tick(0.25)
	check(other.terran.waves==1 and other.computron.waves==1,"independent university branches")
	other.mother.pos+=Vector2(0,200)
	other.tick(2.5)
	check(other.terran.waves==1 and other.computron.waves==1,"progress retained away from university")
	var dual=Mission.new()
	dual.spawn(61,0,dual.explorers.back().pos+Vector2(48,0),"")
	dual.tick(0.25)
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
	sim.mine(0.5)
	check(sim.flight==Mission.Flight.IDLE,"shuttle waits for Tech readiness")
	mother.readiness=10
	sim.mine(0.5)
	check(sim.flight==Mission.Flight.OPENING and mother.readiness==-150,"launch consumes flagship charge")
	sim.tick(0.25)
	check(sim.terran.waves==1,"research still progresses with damaged Tech")
	sim.contact(enemy,mother,PackedInt32Array([0,0,0,0,4,0,0,0]))
	check(mother.hp[0]==84,"offline Tech spills damage to shield")
	sim.contact(enemy,mother,PackedInt32Array([-20,0,-10,0,0,0,0,0]))
	check(mother.hp[0]==98 and mother.hp[1]==60,"repair respects permanent damage")
	for i in 4: sim.contact(scout,enemy,zero)
	check(scout.xp==0 and scout.level==2 and sim.academy_frame(scout)==8,"one wave and four contacts promote")
	scout.apply_effect(PackedInt32Array([0,0,10,0,0,0,0,0]),enemy.owner)
	for i in 10: sim.contact(scout,enemy,zero)
	check(scout.level==4 and scout.hp[1]==10 and scout.maximum[1]==20 and scout.step_size==3,"promotion preserves damage")
	for i in 20: sim.contact(scout,enemy,zero)
	check(scout.level==7 and scout.xp==0 and scout.step_size==4 and scout.volley_size==2 and scout.stats[8]==-50,"level VII cap, step, volley and reset")
	scout.course.append(scout.pos+Vector2.RIGHT*24)
	sim.select_unit(scout)
	sim.contact(enemy,scout,PackedInt32Array([0,0,0,0,0,0,100,0]))
	check(scout.owner==enemy.owner and scout.hp[3]==scout.maximum[3] and scout not in sim.explorers and scout.course.is_empty() and sim.selected.is_empty(),"control capture clears orders")
	sim.contact(enemy,mother,PackedInt32Array([0,0,0,0,0,0,100,0]))
	check(sim.finished and mother.owner==0 and not mother.alive and mother not in sim.units,"flagship lost instead of captured")
	var fresh:=Mission.new()
	fresh.contact(fresh.find_type(5),fresh.mother,PackedInt32Array([100,0,0,0,0,0,0,0]))
	check(fresh.finished and fresh.stage==0,"shield loss ends BASIC")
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
	moving.tick(0.75)
	check(explorer.pos.x>265 and explorer.pos.x<295,"depleted engine skips movement steps")
	var carrier:=fresh.find_type(18)
	for i in 49: carrier.gain_credit()
	check(carrier.level==1 and carrier.gain_credit() and carrier.level==2,"Nom Carrier needs 50 credits")

func test_blockade():
	var sim:=Mission.new()
	sim.stage=4
	sim.mother.pos=sim.target
	sim.activate()
	var station:=sim.blockade
	var scout:=sim.explorers[0]
	scout.pos=station.pos+Vector2(72,0)
	sim.explorers[1].pos=station.pos+Vector2(72,48)
	sim.tick(Mission.STEP_DT)
	check(sim.blockade==station and station.hp[0]==50,"two nearby ships no longer remove the station")
	check(not sim.battle.can_target(scout,sim.find_type(54)),"exit portal is not a combat target")
	station.readiness=10
	sim.battle.fire_driver(station,scout)
	check(station.readiness==6 and sim.battle.shots.size()==1,"driver uses BASIC reset")
	scout.pos+=Vector2(0,120)
	for i in 16: sim.battle.fly()
	check(scout.hp[0]==30 and sim.battle.shots.is_empty(),"fixed shot misses a departing ship")
	for i in 10:
		station.readiness=10
		sim.battle.fire_driver(station,scout)
	check(sim.battle.cooling.has(station),"eleventh shot starts burst pause")
	for u in sim.explorers.duplicate():
		sim.contact(station,u,PackedInt32Array([100,0,0,0,0,0,0,0]))
	check(sim.fleet_lost and sim.finished and station.alive,"loss with no scouts before passage opens")

func test_droids():
	var sim:=Mission.new()
	sim.units.clear()
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.rebuild_paths()
	for kind in [63,64]:
		var origin:=Vector2i(12 if kind==63 else 32,30)
		var factory:=sim.spawn(kind,2 if kind==63 else 3,Vector2(origin*24)+Vector2(23,-23),"factory")
		sim.rebuild_paths()
		var exits_ok:=true
		for i in Mission.DOORS.size():
			var droid:=sim.release_droid(factory,12+i%2)
			var pos:=Vector2((origin+Mission.DOORS[i])*24)+Vector2.ONE*11.5
			exits_ok=exits_ok and droid!=null and droid.pos==pos and droid.owner==factory.owner
			exits_ok=exits_ok and droid.kind==(20 if kind==63 else 31)+i%2
		check(exits_ok and not sim.release_droid(factory,12),"factory %d uses 16 exits in CD order and stops when full"%kind)
	sim=Mission.new()
	sim.stage=4
	sim.mother.pos=sim.target
	sim.activate()
	var droid:=sim.find_type(20)
	var scout:=sim.explorers[0]
	sim.units.assign([droid,scout])
	sim.terrain_solid.clear()
	sim.resources.clear()
	for y in range(Mission.GRID.y):
		if y!=30: sim.terrain_solid[Vector2i(20,y)]=true
	sim.rebuild_paths()
	droid.pos=Vector2(15,30)*24+Vector2.ONE*11.5
	scout.pos=Vector2(25,30)*24+Vector2(23,0)
	droid.readiness=10
	sim.battle.rescan[droid]=true
	sim.tick(.05)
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
	sim.stage=4
	sim.mother.pos=sim.target
	sim.activate()
	var battle=sim.battle
	var scout:=sim.explorers[0]
	var laser:=sim.find_type(16)
	var evaser:=sim.find_type(32)
	check(not battle.can_target(scout,evaser) and not sim.order(evaser.pos),"Evaser rejects scout focus")
	scout.pos=laser.pos+Vector2(180,0)
	laser.readiness=10
	scout.readiness=10
	battle.launch(scout,laser)
	var first=battle.shots[0]
	first.pos=scout.pos
	battle.intercept(laser)
	check(first.durability==10,"laser radius excludes the boundary")
	first.pos.x-=1
	for tick in 4: battle.intercept(laser)
	check(first.durability==2 and laser.readiness==10 and laser.xp==0,"partial interception keeps charge")
	battle.intercept(laser)
	battle.fly()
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
		for tick in 149: battle.sortie(parent,scout)
		check(battle.fighters.is_empty(),"hangar waits 150 ticks")
		battle.sortie(parent,scout)
		var fighter=battle.fighters[0]
		laser.pos=parent.pos
		laser.readiness=10
		fighter.pos.x+=32
		for tick in 5: battle.intercept(laser)
		if kind==18:
			check(fighter.ammo==0 and laser.readiness==-30,"Nom fighter recalled by Point Laser")
		else:
			check(fighter.ammo==10 and laser.readiness==10,"Omni immune to Point Laser")
			battle.fly_fighters()
			check(fighter.ammo==9 and battle.shots[0].speed==12,"Omni uses its own ammunition")
			scout.hp[0]=0
		for tick in 10: battle.fly_fighters()
		check(battle.fighters.is_empty(),"fighter docks after recall or target loss")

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

func _initialize():
	test_droids()
	test_defenders()
	test_blockade()
	test_clock()
	test_systems()
	test_academy()
	test_paths()
	test_group()
	test_harvest()
	check(m.units.size()==46 and m.resources.size()==140 and m.explorers.size()==4,"load BASIC")
	# Subtract the DOS camera origin to compare with the 640x480 reference.
	var camera:=Vector2(129,142)
	check(m.mother.bounds==Rect2(camera+Vector2(351,171),Vector2(46,46)),"DOS mothership")
	check(m.find_type(61).bounds==Rect2(camera+Vector2(399,125),Vector2(46,92)),"DOS Academy")
	check(m.find_type(73).bounds==Rect2(camera+Vector2(351,217),Vector2(144,144)),"DOS base")
	check(m.explorers.back().bounds==Rect2(camera+Vector2(447,171),Vector2(46,46)),"DOS explorer")
	check(m.find_type(53).bounds==Rect2(1176,601,46,46),"DOS missile base")
	check(m.point_unit(m.target+Vector2.UP*40,6)==m.find_type(61),"Academy top")
	check(m.point_unit(m.target+Vector2(32,-12),6)==null,"empty space beside Academy")
	check(m.point_unit(m.target+Vector2(32,12),6)==m.explorers.back(),"adjacent explorer")
	m.tick(1.0/60)
	check(m.explorers.back().xp==0,"wait for first wave")
	check(not m.order(Mission.FINISH),"asteroid belt blocks direct path")
	check(not m.order(Vector2.ZERO-Vector2(200,200)),"out-of-bounds click")
	m.select_box(Rect2(560,300,190,220),false)
	check(m.selected.size()==4,"box selection")
	check(m.order(m.target),"order four explorers to Academy")
	run_for(125)
	var clear:=true
	for scout in m.explorers:
		for other in m.units:
			if scout!=other and scout.bounds.intersects(other.bounds): clear=false
	check(clear,"scouts stop clear of buildings and one another")
	check(m.best_level()==4 and m.crystals>=3 and m.terran.treaty and m.stage==1,"1 / research, mining and training")
	var station=m.point_unit(m.target,14)
	m.destroy(m.mother)
	check(m.stage==1,"protect mothership")
	m.destroy(station)
	check(m.stage==2 and station not in m.units,"2 / remove station")
	m.group(true)
	check(m.order(m.target),"scouts navigate pass")
	run_for(0.73)
	check(m.order(m.target),"redirect while moving")
	run_for(42)
	check(m.stage==3 and m.packs==2,"3 / solinite")
	check(m.resources.values().count(106)>=40,"loose solinite after opening packs")
	m.group(false)
	m.activate()
	check(m.find_type(58)==null,"build range")
	check(m.order(m.target),"travel to university site")
	run_for(90)
	m.activate()
	run_for(112)
	check(m.stage==4,"4 / Teleportal")
	check(m.order(m.target),"travel to gate")
	run_for(42)
	m.activate()
	check(m.stage==5 and m.mother.pos.distance_to(Mission.EXIT)<80,"5 / teleport")
	check(not m.order(Mission.FINISH),"station blocks final passage")
	m.rng.seed=123
	var station_target:Mission.Unit=m.blockade
	for i in Mission.RALLY.size():
		check(m.rally==i and m.order(m.target),"take position %d"%(i+1))
		run_for(75)
		check(m.rally>i and m.blockade==station_target,"repel defenders %d"%(i+1))
	check(m.order(m.target),"approach blockade")
	check(m.explorers.all(func(u):return m.battle.pursuit.get(u)==station_target),"explicit group attack on Mass Driver")
	var exchanged:=false
	for second in 110:
		run_for(1)
		if station_target.alive and station_target.hp[0]<50 and m.explorers.any(func(u): return u.hp[0]<30):
			exchanged=true
		if not station_target.alive or m.finished: break
	check(exchanged and m.battle.contacts>0,"both sides take damage before passage opens")
	check(not station_target.alive and station_target not in m.units,"passage requires destruction")
	check(not m.blockade and m.selected==[m.mother],"scouts clear station")
	check(m.order(m.target),"course to exit")
	m.group(true)
	for u in m.rear_guard:
		check(m.objective==u and m.order(m.target),"attack "+u.title)
		for second in 30:
			run_for(1)
			if not u.alive: break
		check(not u.alive,"clear "+u.title)
	check(m.order(m.target),"send escort as flagship approaches the breach")
	run_for(123)
	check(m.stage==6,"6 / complete")
	check(not clipped,"no moving hull crosses rocks or stations during BASIC")
	print("Mission test failures: ", failures)
	quit(failures)
