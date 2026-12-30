extends "suite.gd"
# Mining, construction, production and lessons.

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
		sim.paths.rebuild()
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

func test_faction_progression():
	var sim:=Mission.new()
	sim.units.clear()
	sim.schools.clear()
	sim.units.append(sim.mother)
	sim.terrain_solid.clear()
	sim.paths.rebuild()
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
		sim.paths.rebuild()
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
		sim.paths.rebuild()
		sim.production=15
		check(sim.construction.build(id) and Vector2i((sim.last_built.hull_anchor()/Mission.CELL).floor())==Vector2i(26,16),"blocked north edge continues clockwise for %d"%id)
		for x in range(16,30):
			for y in range(13,23): sim.terrain_solid[Vector2i(x,y)]=true
		sim.paths.rebuild()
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

func _initialize():
	test_salvage()
	test_build_sites()
	test_factory_exit()
	test_build_bay()
	test_production_particles()
	test_production()
	test_station_animation()
	test_academy()
	test_school_recharge()
	test_school_contact()
	test_faction_progression()
	test_all_panels()
	test_harvest()
	test_shuttle_rules()
	test_launch_interval()
	finish()
