extends "suite.gd"
# What each class of ship and station does.

func test_special_abilities():
	var sim:=Mission.new()
	sim.units.clear()
	sim.units.append(sim.mother)
	sim.terrain_solid.clear()
	sim.spawn(70,0,Vector2(400,800),"")
	var station:=sim.spawn(66,0,Vector2(600,800),"")
	sim.paths.rebuild()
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
	model.paths.rebuild()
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

func test_droids():
	var sim:=Mission.new()
	sim.units.clear()
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.paths.rebuild()
	for kind in [63,64]:
		var origin:=Vector2i(12 if kind==63 else 32,30)
		var factory:=sim.spawn(kind,2 if kind==63 else 3,Vector2(origin*24)+Vector2(23,-23),"factory")
		sim.paths.rebuild()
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
	sim.paths.rebuild()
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
	sim.paths.rebuild()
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
	sim.paths.rebuild()
	sim.commands.select_unit(droid)
	sim.commands.order(Vector2(779.5,323.5))
	for i in 200: sim.step_units()
	sim.commands.select_unit(carrier)
	sim.commands.order(Vector2(782,240))
	for i in 400: sim.step_units()
	check(droid.pos.x>720 and carrier.bounds.end.x<=600,"only droid fits one-cell opening")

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
		field.paths.rebuild()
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

func _initialize():
	test_terran_orders()
	test_terran_roles()
	test_terran_fleet()
	test_droids()
	test_defenders()
	test_carrier_idle()
	test_carrier_wings()
	test_transit()
	test_new_fleet()
	test_special_abilities()
	finish()
