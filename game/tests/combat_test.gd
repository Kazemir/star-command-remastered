extends "suite.gd"
# Guns, hits, repairs, captures and their sounds.

func test_burst_orders():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.rng.seed=1234
	sim.units.clear()
	sim.terrain_solid.clear()
	var gun:=sim.spawn(14,0,Vector2(503,480),"Spreadfire")
	var enemy:=sim.spawn(33,2,Vector2(599,480),"Explorer")
	sim.paths.rebuild()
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
	sim.paths.rebuild()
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
	test_demolition()
	test_destruction()
	test_weapon_dispatch()
	test_waves()
	test_effects()
	test_blockade()
	test_station_timing()
	test_ship_heads()
	test_idle_turrets()
	test_systems()
	test_loudness()
	test_level_sound()
	test_effect_numbers()
	test_shield_bar()
	test_radio()
	test_solinite_timing()
	test_solinite()
	finish()
