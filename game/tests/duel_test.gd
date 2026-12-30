extends SceneTree
const Duel=preload("res://tests/duel.gd")
const Shots=preload("res://scripts/combat/shots.gd")
const Sim=preload("res://scripts/mission.gd")
var failures:=0
func check(ok:bool,what:String):
	if ok: print("OK  ",what)
	else:
		printerr("FAIL  ",what)
		failures+=1

class FlightProbe extends Duel.Combat:
	var draw:=0
	func turn_draw() -> int: return draw

# CD 0x1220C and 0x12254 give whole pixels, so a round cannot circle a point
# at the distance of 10.5 that the blast radius of 10 never reaches.
func test_no_endless_rounds():
	var sim:=Duel.new().sim
	sim.units.clear()
	var foe:=sim.spawn(33,2,Vector2(1000,1000),"")
	for sample in [[33,Vector2.ZERO],[43,Vector2(-.5,.5)],[7,Vector2(1,0)],[58,Vector2(0,-1)],[66,Vector2(1,-1)],[73,Vector2(-1,1)]]:
		var hull:=sim.spawn(sample[0],2,Vector2(300,300),"")
		check(hull.aim-hull.pos==sample[1],"CD aim point of type %d"%sample[0])
		sim.units.erase(hull)
	var droid:=sim.spawn(43,2,Vector2(1100.5,1000.5),"")
	var carrier:=sim.spawn(7,0,Vector2(400,400),"")
	var gun:=sim.spawn(20,0,Vector2(600.5,600.5),"")
	var stuck:=0
	var fractions:=0
	var rolls:=RandomNumberGenerator.new()
	rolls.seed=11
	for n in 3000:
		sim.battle.shots.clear()
		var victim:Sim.Unit=foe if n%2 else droid
		if n%3:
			var craft:=Shots.Fighter.new()
			craft.source=carrier
			craft.target=victim
			craft.pos=Vector2(1000+rolls.randi_range(-99,99),1000+rolls.randi_range(-99,99))+Vector2(.5,.5)
			craft.primary=sim.battle.sector(victim.pos-craft.pos)
			sim.battle.hangar.fighter_volley(craft)
		else:
			gun.pos=victim.pos.floor()+Vector2(rolls.randi_range(-99,99),rolls.randi_range(-99,99))+Vector2(.5,.5)
			gun.facing=rolls.randi_range(0,15)
			sim.battle.guided_volley(gun,victim)
		for i in 300:
			if sim.battle.shots.all(func(s): return s.arrived): break
			sim.battle.fly()
		for s in sim.battle.shots:
			stuck+=int(not s.arrived)
			fractions+=int(s.pos!=s.pos.round() or s.endpoint!=s.endpoint.round())
	# Every start inside the 50 pixels where turns stop being random.
	for x in range(-49,49):
		for y in range(-49,49):
			sim.battle.shots.clear()
			var craft:=Shots.Fighter.new()
			craft.source=carrier
			craft.target=foe
			craft.pos=foe.pos+Vector2(x+.5,y+.5)
			craft.primary=sim.battle.sector(foe.pos-craft.pos)
			sim.battle.hangar.fighter_volley(craft)
			for s in sim.battle.shots: s.endpoint=foe.aim
			for i in 80:
				if sim.battle.shots.all(func(s): return s.arrived): break
				sim.battle.fly()
			for s in sim.battle.shots: stuck+=int(not s.arrived)
	check(stuck==0,"%d rounds circle for ever"%stuck)
	check(fractions==0,"%d rounds off the CD pixel grid"%fractions)
	var station:=sim.spawn(68,0,Vector2(700,700),"")
	sim.battle.launch_station_charge(station,Vector2(812.37,655.81))
	check(sim.battle.repairs.back().endpoint==Vector2(812,656),"a charge flies to a whole pixel")

func test_carrier_flight():
	for kind in [7,18,29,40,56]:
		var d:=Duel.new()
		var sim:=d.sim
		sim.units.clear()
		var probe:=FlightProbe.new(sim)
		var parent:=sim.spawn(kind,0,Vector2(503,480),"")
		var enemy:=sim.spawn(33,2,parent.pos+Vector2.RIGHT*300,"")
		parent.maximum[2]=10
		for tech in [10,5,0]:
			parent.hp[2]=tech
			parent.readiness=-150
			probe.hangar.fighters.clear()
			for pad in parent.pads:
				pad.away=false
				pad.frame=0
				pad.ticks=0
			for i in 150+parent.pads[0].last-1: probe.hangar.sortie(parent,enemy)
			var waiting:=probe.hangar.fighters.is_empty()
			probe.hangar.sortie(parent,enemy)
			check(waiting and probe.hangar.fighters.size()==parent.pads.size(),"launch %d at Tech %d"%[kind,tech])
		if probe.hangar.fighters.is_empty(): continue
		var f:=probe.hangar.fighters[0]
		probe.hangar.fighters.resize(1)
		var origin:=parent.pos
		var berth:=origin+f.pad.offset
		sim.units.erase(enemy)
		var bounds_ok:=true
		for distance in [0,5,6,29,30]:
			f.pad.away=true
			f.pos=berth+Vector2.RIGHT*distance
			f.speed=2
			probe.hangar.fly()
			bounds_ok=bounds_ok and (f.pad.away==(distance!=5))
			if f.pad.away: bounds_ok=bounds_ok and f.speed==(1 if distance in [6,29] else 2)
			else: probe.hangar.fighters.append(f)
		check(bounds_ok,"CD landing boundaries %d"%kind)
		f.pos=berth+Vector2(144,-40)
		f.primary=4
		f.secondary=4 if kind==56 else 13
		f.speed=2
		var trace:=[]
		var landed:=0
		for tick in range(1,151):
			if kind!=56: parent.pos=origin+Vector2(tick,tick>>1)
			probe.draw=tick%5
			probe.hangar.fly()
			if tick in [15,30,45]: trace.append([f.pos-berth,f.primary,f.secondary,f.speed])
			if probe.hangar.fighters.is_empty():
				landed=tick
				break
		if kind!=56:
			check(landed==46 and trace==[[Vector2(164,-46),10,3,2],[Vector2(144,10),12,9,2],[Vector2(48,22),13,13,1]],"CD moving deck %d %d %s"%[kind,landed,trace])
		else: check(landed>0,"Omni returns to its station")

		# Move the target away and put a different hull at the original aim.
		sim.units.append(enemy)
		parent.stats[5]=1
		parent.stats[12]=1
		parent.stats[13]=1
		f.ammo=5
		f.primary=4
		f.pos=enemy.pos-Vector2(60,0)
		var point:=enemy.pos
		var other:=sim.spawn(33,2,point,"")
		for hp in [30,1]:
			other.hp[0]=hp
			enemy.pos=point
			probe.hangar.fighter_volley(f)
			var shot:=probe.shots[0]
			check(shot.endpoint==point and shot.source==parent and (shot.fixed or shot.target==null),"fighter records attack point %d"%kind)
			probe.shots.resize(1)
			enemy.pos+=Vector2(0,200)
			for tick in 100:
				probe.draw=tick%5
				probe.fly(); probe.land()
				if probe.shots.is_empty(): break
			var credit:=0 if kind==56 else (1 if hp==30 else 2)
			check(other.hp[0]==hp-1 and parent.xp==credit,"carrier credit %d for hit at %d HP"%[kind,hp])

# CD retarget_after_hit, with fixed steering and search draws.
func test_retarget_after_hit():
	var sim:=Duel.Sim.new()
	sim.units.clear()
	var battle:=FlightProbe.new(sim)
	sim.battle=battle
	var gun:=sim.spawn(33,0,Vector2(1056,1200),"")
	var other:=sim.spawn(15,2,Vector2(1152,1200),"")
	var base:=sim.spawn(53,2,Vector2(1200,1200),"")
	other.readiness=-100
	base.readiness=-100
	base.hp[0]=1
	gun.readiness=10
	gun.heading=PI/2
	battle.targets[gun]=base
	battle.pursuit[gun]=base
	var events:=[]
	for tick in range(1,63):
		sim.step_units()
		if tick in [18,19,20]: sim.rng.seed=[5,9,2][tick-18]
		battle.update()
		if events.is_empty() and base not in sim.units: events.append(tick)
		if events.size()==1 and battle.targets.get(gun)==other: events.append(tick)
		if events.size()==2 and battle.shots.any(func(s):return s.source==gun and s.target==other):
			events.append(tick)
			break
	check(events==[18,20,61],"CD building death, new lock and second launch %s"%str(events))

# CD runs guns, flight, removal, impacts. A hull lost on one tick stays a
# target and fires once more on the next (0x143F5 follows 0xCB78, 0x1EB17).
func test_last_shot():
	var sim:=Duel.Sim.new()
	sim.units.clear()
	var battle:=FlightProbe.new(sim)
	sim.battle=battle
	var gun:=sim.spawn(33,0,Vector2(1056,1200),"")
	var enemy:=sim.spawn(53,2,Vector2(1200,1200),"")
	enemy.readiness=-100
	gun.readiness=10
	gun.heading=PI/2
	battle.targets[gun]=enemy
	battle.pursuit[gun]=enemy
	sim.resolve_effect(gun,PackedInt32Array([200,0,0,0,0,0,0,0]),2)
	check(gun in sim.units and gun.hp[0]==0,"hull stays until the object pass")
	battle.update()
	check(gun not in sim.units and not gun.alive,"object pass removes the hull")
	check(battle.shots.size()==1 and battle.shots[0].source==null and battle.shots[0].target==enemy,"destroyed Explorer fires a last missile")
	# The droid's blast is a projectile created by its removal (0x14488).
	var bomb:=sim.spawn(21,0,Vector2(600,600),"")
	var near:=sim.spawn(33,2,Vector2(630,600),"")
	near.readiness=-100
	var shield:=near.hp[0]
	sim.resolve_effect(bomb,PackedInt32Array([200,0,0,0,0,0,0,0]),2)
	battle.update()
	check(bomb not in sim.units and near.hp[0]==shield,"droid removal precedes its blast")
	battle.update()
	check(near.hp[0]<shield,"blast lands one tick later")

func test_guidance():
	var d:=Duel.new()
	var probe:=FlightProbe.new(d.sim)
	# Same controlled turns as the two CD legs in tools/probe_combat.py.
	var craft:=Duel.Combat.Sim.Shuttle.new()
	craft.speed=1
	craft.secondary=4
	for inbound in [false,true]:
		var goal:=Vector2.ZERO if inbound else Vector2(120,0)
		var tick:=0
		while tick<180:
			tick+=1
			probe.draw=tick%5
			if probe.guide_to(craft,goal): break
		var expected:=[32,Vector2(6,2),12,12] if inbound else [29,Vector2(112,-3),4,4]
		check([tick,craft.pos,craft.primary,craft.secondary]==expected,"DOS shuttle leg %s"%str(expected))
		craft.secondary=(craft.primary+8)%16
		craft.locked=false
	for sample in [[2,4,8,19,138,2],[3,12,0,13,-135,-5],[3,12,8,13,-135,7]]:
		var shot:=Duel.Combat.Shot.new()
		shot.speed=sample[0]
		shot.primary=sample[1]
		shot.secondary=sample[2]
		shot.pos=Vector2(0,0 if shot.speed==2 else -8)
		shot.target=d.opponent
		d.opponent.pos=Vector2(144 if shot.speed==2 else -144,0)
		var tick:=0
		while tick<80:
			tick+=1
			probe.draw=tick%5
			if probe.guide(shot): break
		check(tick==sample[3] and shot.pos==Vector2(sample[4],sample[5]),"DOS guided trajectory %s"%str(sample))
	# CD dispatch at 144 px with a controlled turn draw (tools/probe_combat.py).
	for sample in [[12,11,138,-2],[37,37,137,-3],[11,19,142,2],[0,13,141,6],[1,17,140,0],[23,17,140,0]]:
		var kind:int=sample[0]
		var gun:=d.sim.spawn(kind,0,Vector2.ZERO,"")
		gun.readiness=10
		gun.heading=PI/2
		gun.head_dir=4 # CD salvo fixture sets both direction fields.
		var repair:=Duel.Combat.Sim.REPAIRS.has(kind)
		var hull:=d.sim.spawn(33,0 if repair else 1,Vector2(144,0),"")
		if repair:
			hull.hp[Duel.Combat.Sim.REPAIRS[kind]]=1
			probe.targets[gun]=hull
			probe.auto_repair(gun)
		else: probe.launch(gun,hull)
		var missile=probe.repairs.pop_back() if repair else probe.shots.pop_back()
		var tick:=0
		while tick<100:
			tick+=1
			probe.draw=tick%5
			if probe.guide(missile): break
		check(tick==sample[1] and missile.pos==Vector2(sample[2],sample[3]),"CD dispatch trajectory %d"%kind)
	var shot:=Duel.Combat.Shot.new()
	shot.target=d.opponent
	shot.speed=2
	shot.primary=4
	shot.secondary=4
	d.opponent.pos=Vector2(18,0)
	check(not probe.guide(shot) and shot.pos.x==8,"10 pixels is outside arrival threshold")
	check(probe.guide(shot),"arrival inside 10 pixels")

func test_charges():
	var duel:=Duel.new(1,false,true)
	var sim:=duel.sim
	var probe:=FlightProbe.new(sim)
	var matrix:=sim.owned(68)
	sim.commands.select_unit(matrix)
	check(sim.commands.order(Vector2(230,260)) and not sim.commands.order(Vector2(230,260)),"duel Matrix has a local cooldown")
	for kind in [68,69]:
		var station:=sim.spawn(kind,0,Vector2(80,200),"")
		var origin:=station.pos+Vector2(23,-47)
		probe.launch_station_charge(station,origin+Vector2(140,0))
		var shot:=probe.repairs[0]
		check(shot.model==kind+48 and shot.pos==origin and shot.speed==3 and shot.sprite().size==Vector2(46,46),"CD station launch %d"%kind)
		var tick:=0
		while tick<80 and not probe.repairs.is_empty():
			tick+=1
			probe.draw=tick%5
			probe.fly_repairs()
			probe.land()
		check(tick==15 and shot.pos==origin+Vector2(135,-3),"CD guided point arrival %d"%kind)
		var fx:=probe.fx.flashes[0]
		check(fx.size==92 and fx.frame==1 and fx.row==fx.LARGE+(kind-66)*92,"station impact strip %d"%kind)
		for i in 4: probe.fx.advance()
		check(probe.fx.flashes.is_empty(),"station impact ends after frame 4")
	var texture:=load("res://assets/textures/projectiles.png") as Texture2D
	var bounds:=Rect2(Vector2.ZERO,texture.get_size())
	var fits:=true
	for model in Duel.Combat.IMPACT:
		var s:=Duel.Combat.Shot.new()
		s.model=model
		var fx:=Duel.Combat.Effects.Flash.new(Duel.Combat.IMPACT[model],Vector2.ZERO)
		fx.frame=fx.last
		fits=fits and bounds.encloses(fx.sprite())
		for j in 20:
			s.ticks=j
			s.primary=j%16
			fits=fits and bounds.encloses(s.sprite())
	check(fits,"all projectile and impact strips fit the imported atlas")
	var repair:=Duel.Combat.Shot.new()
	repair.model=17
	repair.primary=13
	var sequence:=[]
	for tick in range(1,7):
		repair.ticks=tick
		sequence.append(int(repair.sprite().position.x/23))
	check(sequence==[1,2,0,1,2,0] and not repair.mirrored(),"Tech Repair rotates through three frames")
	repair.model=117
	check(repair.mirrored() and repair.sprite().position.x==3*46,"Controller mirrors sector 13")

func test_targets():
	var d:=Duel.new(4)
	d.sim.rng.seed=123
	var b:=d.opponent
	var a:=d.sim.explorers[0]
	var z:=d.sim.explorers[1]
	var battle:=d.battle
	a.pos=b.pos-Vector2(180,0)
	z.pos=b.pos-Vector2(100,0)
	b.readiness=10
	check(battle.acquire(b)==a,"equal shields keep first even if farther")
	z.hp[0]=10
	check(battle.acquire(b)==a,"current target held while in range")
	battle.forget(b)
	check(battle.acquire(b)==z,"fresh AI scan prefers low current shield")
	battle.respond(b)
	check(battle.targets.get(b)==z,"station keeps lock when hit")
	z.pos=b.pos-Vector2(301,0)
	b.readiness=9
	check(battle.acquire(b)==null,"no new AI target while recharging")
	b.readiness=10
	check(battle.acquire(b)==a,"reacquire after target leaves range")
	var enemy:=d.sim.spawn(33,1,a.pos+Vector2(0,120),"")
	check(battle.acquire(a)==enemy,"player scan keeps last match")
	battle.focus(a,b)
	battle.respond(a)
	check(battle.acquire(a)==b,"player order survives hit")
	battle.targets[enemy]=a
	battle.respond(enemy)
	check(not battle.targets.has(enemy) and enemy.rescan,"computer scout resets lock on hit")
	var chase:=Duel.new(1,true)
	chase.sim.rng.seed=123
	# Idle turns also affect time to acquire a firing angle.
	chase.battle.idle_rng.seed=123
	chase.battle.order_rng.seed=123
	chase.start()
	chase.halt()
	var scout:=chase.sim.explorers[0]
	var start:=scout.pos
	chase.advance(1.0)
	check(not chase.battle.pursuit.has(scout) and scout.pos==start,"stop cancels pursuit")
	chase.advance(12.0)
	check(chase.opponent.pos.x<479 and chase.battle.in_range(chase.opponent,scout),"computer closes to firing range")
	check(scout.pos==start and chase.battle.contacts>0,"stationary scout exchanges fire")
	chase.command(chase.opponent.pos)
	check(chase.battle.pursuit.get(scout)==chase.opponent,"explicit attack selects moving target")
	chase.command(Vector2(71,72))
	check(not chase.battle.pursuit.has(scout),"move cancels explicit target")
	chase.advance(70.0)
	check(chase.ended,"mobile round completes")

# Same positions, turns and damage draws as after_death in probe_combat.py.
func test_after_death():
	for guided in [false,true]:
		for kill_gun in [true,false]:
			var sim:=Duel.Sim.new(31)
			sim.units.clear()
			sim.terrain_solid.clear()
			var battle:=FlightProbe.new(sim)
			sim.battle=battle
			var gun:=sim.spawn(53 if guided else 15,0 if guided else 2,Vector2(960,1200),"")
			var victim:=sim.spawn(15 if guided else 33,2 if guided else 0,Vector2(1200,1200),"")
			var other:=sim.spawn(14 if guided else 53,victim.owner,Vector2(1200,960),"")
			gun.readiness=10
			sim.rng.seed=6677 # Rifleman centre aim
			if guided: battle.launch(gun,victim)
			else: battle.fire_driver(gun,victim)
			var rounds:=battle.shots.duplicate()
			var arrival:=19 if guided else 17
			var count:=2 if guided else 1
			var timing:=rounds.size()==count
			for tick in range(1,arrival+1):
				if guided and tick==2: victim.pos.y=1224
				if tick==4:
					var dead:=gun if kill_gun else victim
					sim.resolve_effect(dead,PackedInt32Array([100,0,0,0,0,0,0,0]),2 if dead.owner==0 else 0); sim.settle_units()
					if not kill_gun: other.pos=victim.pos
				if guided and kill_gun and tick==6: victim.pos.y=1248
				if tick==arrival: sim.rng.seed=334 # Zero shield rolls for both impacts
				battle.fly(); battle.land()
				timing=timing and battle.shots.size()==(0 if tick==arrival else count)
			var hit:=victim if kill_gun else other
			var point:=Vector2(1191,1243 if kill_gun else 1219) if guided else Vector2(1200,1200)
			var expected:=[29,29,0] if kill_gun else [49,50,1]
			if guided: expected=[26,28,0] if kill_gun else [28,30,0]
			var actual:=[hit.hp[0],hit.maximum[0],gun.xp]
			var label:="weapon %d after %s death"%[gun.kind,"shooter" if kill_gun else "target"]
			check(timing and rounds.all(func(s): return s.pos==point),label+" flight")
			check(actual==expected,label+" shield, maximum and XP %s"%[actual])

func capture_unit(sim:Duel.Sim,u:Duel.Sim.Unit):
	sim.resolve_effect(u,PackedInt32Array([0,0,0,0,0,0,100,0]),2 if u.owner==0 else 0); sim.settle_units()

func test_after_capture():
	for kind in [53,15,38,1]:
		for capture_gun in [true,false]:
			var sim:=Duel.Sim.new(31)
			sim.units.clear()
			sim.terrain_solid.clear()
			var battle:=FlightProbe.new(sim)
			sim.battle=battle
			var gun:=sim.spawn(kind,0 if kind==53 else 2,Vector2(960,1200),"")
			var victim:=sim.spawn(15 if kind==53 else 33,2 if kind in [53,1] else 0,Vector2(1200,1200),"")
			var other:=sim.spawn(14 if kind==53 else 53,2 if kind==53 else 0,Vector2(1200,960),"")
			gun.readiness=10
			gun.stats[10]=280 # Match direct CD dispatch at 240 pixels.
			battle.targets[gun]=victim
			battle.pursuit[gun]=victim
			if kind==53:
				battle.launch(gun,victim)
			elif kind==1:
				gun.head_dir=4
				victim.hp[0]=10
				other.hp[0]=10
				battle.auto_repair(gun)
			else:
				if kind==38: victim.hp[3]=1
				sim.rng.seed=4037 if kind==38 else 6677 # Centre aim
				battle.fire_driver(gun,victim)
			var rounds:=battle.shots+battle.repairs
			var arrival:=19 if kind==53 else (29 if kind==1 else 17)
			var point:=Vector2(1200,1200)
			var expected:=[1,29 if kind==15 else 30,50]
			if kind==53:
				point=Vector2(1191,1243 if capture_gun else 1219)
				expected=[0,28,30] if capture_gun else [0,30,28]
			elif kind==1:
				point=Vector2(1196,1248 if capture_gun else 1224)
				expected=[1,13,10] if capture_gun else [1,10,13]
			var label:="weapon %d after %s capture"%[kind,"launcher" if capture_gun else "target"]
			for tick in range(1,arrival+1):
				if tick==2 and kind in [53,1]: victim.pos.y=1224
				if tick==4:
					capture_unit(sim,gun if capture_gun else victim)
					check(not battle.targets.has(gun) and not battle.pursuit.has(gun),label+" drops orders")
				if tick==6 and kind in [53,1]:
					victim.pos.y=1248 if capture_gun else 1320
					if not capture_gun: other.pos=Vector2(1200,1224)
				if tick==arrival:
					sim.rng.seed=334 if kind==53 else minimum_roll_seed(Array(gun.stats.slice(12,28)))
				battle.fly(); battle.land()
			var actual:=[gun.xp,victim.hp[0],other.hp[0]]
			check(rounds.size()==(2 if kind==53 else 1) and rounds.all(func(s): return s.ticks==arrival and s.pos==point and s.source==gun) and battle.shots.is_empty() and battle.repairs.is_empty(),label+" flight")
			check(actual==expected,label+" XP and shields %s"%[actual])
			if kind==38:
				check([victim.owner,victim.hp[3]]==([0,25] if capture_gun else [2,24]),label+" Control follows current owner")

# A CAMP arena without terrain or enemy orders, for rules the whole CD tick
# confirmed in tools/cd_arena.py.
func arena() -> Duel.Sim:
	var sim:=Duel.Sim.new(31)
	sim.units.clear()
	sim.terrain_solid.clear()
	sim.data.enemy_plans=[]
	return sim

# 0xE935 only marks a destroyed round as arrived. The impact pass then
# resolves its blast wherever the laser caught it.
func test_intercepted_blast():
	var sim:=arena()
	var battle:=sim.battle
	var gun:=sim.spawn(33,0,Vector2(960,1200),"")
	var laser:=sim.spawn(16,2,Vector2(1200,1200),"")
	var second:=sim.spawn(16,2,Vector2(1200,1272),"")
	gun.readiness=10
	battle.launch(gun,laser)
	var round:Duel.Combat.Shot=battle.shots[0]
	round.pos=laser.pos-Vector2(12,0)
	round.durability=2
	laser.readiness=10
	second.readiness=10
	battle.intercept(laser)
	check(round.arrived and battle.shots==[round],"a destroyed round stays until the impact pass")
	# 0xE70B..0xE796 never test the durability: both lasers claim the kill.
	battle.intercept(second)
	check([laser.xp,second.xp,laser.readiness,second.readiness]==[1,1,-30,-30],"two lasers claim one round in the same pass")
	battle.fly(); battle.land()
	check(battle.shots.is_empty() and laser.hp[0]<laser.maximum[0] and gun.xp==1,"a round destroyed over a hull still explodes")

# 0xE722 compares the lower-left corner of the hull with the round's own.
func test_laser_range():
	var sim:=arena()
	var battle:=sim.battle
	var gun:=sim.spawn(33,0,Vector2(960,1200),"")
	var laser:=sim.spawn(16,2,Vector2(1200,1200),"")
	gun.readiness=10
	battle.launch(gun,laser)
	var round:Duel.Combat.Shot=battle.shots[0]
	var reach:=laser.stats[10]
	var seen:=[]
	for offset in [Vector2(reach-13,0),Vector2(reach-12,0),Vector2(-reach-11,0),Vector2(-reach-12,0),
			Vector2(0,reach+11),Vector2(0,reach+12),Vector2(0,13-reach),Vector2(0,12-reach)]:
		laser.readiness=10
		round.durability=10
		round.pos=laser.pos+offset
		battle.intercept(laser)
		seen.append(round.durability<10)
	check(seen==[true,false,true,false,true,false,true,false],"laser range from the lower-left corners %s"%[seen])

# 0xCE86 lets types 6, 13, 16, 35 and 51 search on every tick.
func test_driver_search():
	var hits:=0
	for n in 20:
		var sim:=arena()
		sim.rng.seed=n
		var driver:=sim.spawn(51,2,Vector2(960,1200),"")
		driver.readiness=10
		sim.spawn(33,0,Vector2(1100,1200),"")
		sim.battle.update()
		hits+=int(sim.battle.targets.has(driver))
	check(hits==20,"Mass Driver searches every tick, %d of 20"%hits)

# 0xAFBC and 0xAFC1 exempt types 21 and 2 from stopping on a gun target.
func test_reflex_approach():
	for kind in [2,14]:
		var sim:=arena()
		sim.battle.idle_rng.seed=1
		var ship:=sim.spawn(kind,2,Vector2(41*24+23,50*24),"")
		var victim:=sim.spawn(33,0,Vector2(48*24+23,50*24),"")
		victim.maximum[0]=100
		victim.hp[0]=100
		victim.readiness=-10000
		var start:=ship.pos
		for tick in 400:
			sim.step_units()
			sim.battle.update()
		check((ship.pos.x>start.x+48)==(kind==2),"computer type %d in range moves %s"%[kind,ship.pos-start])

# 0xAFAE stops a computer ship on a gun lock, not on entering the range.
# Until the one-in-ten search succeeds it keeps flying.
func test_stop_on_lock():
	var sim:=arena()
	var ship:=sim.spawn(14,2,Vector2(960,1200)+Vector2(23,0),"")
	var victim:=sim.spawn(33,0,ship.pos+Vector2(240,0),"")
	ship.readiness=-10000 # no search while the gun recharges (0x1C28C)
	sim.battle.set_pursuit(ship,victim)
	for tick in 600:
		sim.step_units()
		sim.battle.update()
	check(sim.battle.scan_distance(ship,victim)<=48,"an unlocked computer ship flies on to the hull, %s away"%sim.battle.scan_distance(ship,victim))
	ship=sim.spawn(14,2,Vector2(960,1800)+Vector2(23,0),"")
	var other:=sim.spawn(33,0,ship.pos+Vector2(240,0),"")
	sim.battle.set_pursuit(ship,other)
	sim.battle.targets[ship]=other
	sim.step_units()
	var held:=ship.pos
	for tick in 60: sim.step_units()
	check(ship.pos==held,"a gun lock holds a computer ship in place")

# 0xAFB4: only a foreign gun target stops a computer ship. A repair ship
# keeps flying to its own patient until the hulls touch.
func test_repairer_approach():
	var sim:=arena()
	var medic:=sim.spawn(12,2,Vector2(960,1200)+Vector2(23,0),"")
	var patient:=sim.spawn(33,2,medic.pos+Vector2(144,0),"")
	patient.hp[1]=1
	medic.readiness=10
	for tick in 400:
		sim.step_units()
		sim.battle.update()
	check(absf(medic.pos.x-patient.pos.x)==48,"computer repair ship flies up to its patient, %s away"%(patient.pos-medic.pos))

# 0xB0BE: no new step while the gun target is also the pursued one. 0x1C2D4:
# a computer keeps the lock on a healed patient until the next charge is ready.
func test_repairer_holds():
	var sim:=arena()
	var medic:=sim.spawn(12,2,Vector2(960,1200)+Vector2(23,0),"")
	var patient:=sim.spawn(33,2,medic.pos+Vector2(120,0),"")
	var start:=medic.pos
	patient.hp[1]=1
	medic.readiness=-1000
	sim.battle.targets[medic]=patient
	for tick in 200:
		sim.step_units()
		sim.battle.update()
	check(sim.battle.pursuit.get(medic)==patient and medic.pos==start,"a locked computer repair ship stays in place, moved %s"%(medic.pos-start))
	patient.hp[1]=patient.maximum[1]
	for tick in 60:
		sim.step_units()
		sim.battle.update()
	check(sim.battle.targets.get(medic)==patient and medic.pos==start,"the lock outlives the repair while charging")
	medic.readiness=10
	for tick in 100:
		sim.step_units()
		sim.battle.update()
	check(not sim.battle.targets.has(medic) and medic.pos.x>start.x,"a full charge drops the lock and the ship moves on")

# 0x1CC68, campaign: only class 0 ships miss type 32 and only turrets miss
# type 10. Carriers and droids of either side see both.
func test_campaign_filter():
	var sim:=arena()
	for row in [[40,32,true],[42,32,true],[14,32,false],[42,10,true],[14,10,true],[53,10,false]]:
		for owner in [0,2]:
			var gun:=sim.spawn(row[0],owner,Vector2(960,1200),"")
			var prey:=sim.spawn(row[1],2-owner,Vector2(1010,1200),"")
			check(sim.battle.can_target(gun,prey)==row[2],"owner %d type %d against type %d"%[owner,row[0],row[1]])

# 0xE925 recalls a fighter but leaves it in the list, still a valid target.
func test_laser_wastes_charge():
	var sim:=arena()
	var carrier:=sim.spawn(18,0,Vector2(960,1200),"")
	var victim:=sim.spawn(33,2,Vector2(1200,1200),"")
	var laser:=sim.spawn(16,2,Vector2(1100,1200),"")
	for tick in 165: sim.battle.hangar.sortie(carrier,victim)
	var craft:=sim.battle.hangar.fighters[0]
	craft.ammo=0
	craft.pos=laser.pos
	craft.durability=0
	laser.readiness=10
	sim.battle.intercept(laser)
	check(laser.readiness==-30 and laser.xp==1,"laser spends a charge on a returning fighter")

# 0x15974 walks one list in launch order, repairs and shells alike.
func test_impact_order():
	var sim:=arena()
	var battle:=sim.battle
	var gun:=sim.spawn(33,0,Vector2(960,1200),"")
	var medic:=sim.spawn(1,2,Vector2(1200,1080),"")
	var ally:=sim.spawn(33,2,Vector2(1200,1200),"")
	ally.hp[0]=1
	gun.readiness=10
	battle.launch(gun,ally)
	medic.readiness=10
	battle.targets[medic]=ally
	medic.head_dir=battle.sector(ally.pos-medic.pos+Vector2(12,-12))
	battle.auto_repair(medic)
	check(battle.repairs.size()==1,"repair charge launched after the shell")
	for s in [battle.shots[0],battle.repairs[0]]:
		s.pos=ally.pos
		s.arrived=true
	battle.land()
	check(ally.hp[0]>0 and medic.xp==1 and gun.xp==1,"the shell lands before the later repair charge")

# CD 0x15CC5 credits the launcher for every hull under an impact before it
# looks at the model. A docking fighter lands on its own carrier, and a blast
# that covers the shooter counts too, though neither does any harm.
func test_landing_credit():
	var sim:=arena()
	var battle:=sim.battle
	var carrier:=sim.spawn(29,0,Vector2(1200,1200),"")
	var foe:=sim.spawn(33,2,Vector2(1700,1200),"")
	carrier.pads[0].ticks=carrier.stats[8]
	carrier.pads[0].frame=1
	battle.hangar.sortie(carrier,foe)
	check(battle.hangar.fighters.size()==1,"one fighter leaves the deck")
	var craft=battle.hangar.fighters[0]
	craft.ammo=0
	craft.pos=carrier.pos+craft.pad.offset+Vector2(3,0)
	battle.hangar.fly()
	battle.land()
	check(battle.hangar.fighters.is_empty() and carrier.xp==1,"a landing earns the carrier one credit, got %d"%carrier.xp)
	battle.land()
	check(carrier.xp==1,"a landing counts once")
	var hp:Array=Array(carrier.hp)
	battle.resolve_area(carrier.pos,5,carrier,31)
	check(carrier.xp==2 and Array(carrier.hp)==hp,"own hull under the blast gives a credit without damage")

# 0xDEE7, 0xEAA2, 0xF911 and 0x104E8 store the hull goal but never compare it
# with the heading. The round leaves along the hull and homes in by itself.
func test_unaligned_launch():
	for kind in [9,20,31,42,11]:
		var sim:=arena()
		var ship:=sim.spawn(kind,2,Vector2(960,1200)+Vector2(23,0),"")
		var victim:=sim.spawn(33,0,ship.pos+Vector2(120,0),"")
		ship.facing=12
		ship.readiness=10
		sim.battle.targets[ship]=victim
		sim.battle.aim_and_fire(ship,victim,false,false)
		var shots:=sim.battle.shots
		if kind==11: check(shots.is_empty() and ship.facing!=12,"type 11 turns before it fires")
		else:
			check(not shots.is_empty() and shots[0].primary==12 and shots[0].secondary==0,"type %d fires along its hull at once"%kind)
			check(ship.readiness<10 and ship.facing==13,"type %d starts to turn after the launch, facing %d"%[kind,ship.facing])

# CD 0xE796 skips rounds without a launcher even halfway through a burst.
func test_laser_after_launch():
	for death_tick in [0,1,3,-1]: # -1 captures the launcher after two pulses
		var sim:=Duel.Sim.new(31)
		sim.units.clear()
		sim.terrain_solid.clear()
		var battle:=FlightProbe.new(sim)
		sim.battle=battle
		var base:=sim.spawn(53,0,Vector2(960,1200),"")
		var victim:=sim.spawn(15,2,Vector2(1200,1200),"")
		var laser:=sim.spawn(16,2,Vector2(1080,1272),"")
		base.readiness=10
		laser.readiness=10
		battle.launch(base,victim)
		var rounds:=battle.shots.duplicate()
		for tick in range(1,6):
			if death_tick==-1 and tick==3:
				capture_unit(sim,base)
				var defender:=sim.spawn(16,0,laser.pos,"")
				defender.readiness=10
				battle.intercept(defender)
				check(rounds[0].durability==6,"former owner ignores its own salvo")
			if tick==death_tick:
				sim.resolve_effect(base,PackedInt32Array([100,0,0,0,0,0,0,0]),2); sim.settle_units()
			battle.intercept(laser)
			battle.fly(); battle.land()
			var pulses:=tick if death_tick<=0 else mini(tick,death_tick-1)
			var intercepted:=pulses==5
			var actual:=[rounds[0].durability,rounds[1].durability,battle.shots.size(),laser.readiness,laser.xp]
			var expected:=[10-2*pulses,10,2-int(intercepted),-30 if intercepted else 10,int(intercepted)]
			check(actual==expected,"Point Laser base loss %d tick %d %s"%[death_tick,tick,actual])

		if death_tick==-1:
			var defender:=sim.spawn(16,0,Vector2(1104,1200),"")
			defender.readiness=10
			base.readiness=10
			battle.launch(base,defender)
			battle.intercept(defender)
			check(rounds[1].durability==10 and battle.shots[1].durability==8,"former owner intercepts only the new volley")

# Reproduce the zero remainders used in the CD damage probe.
func minimum_roll_seed(stats:Array) -> int:
	var rng:=RandomNumberGenerator.new()
	for n in 100000:
		rng.seed=n
		var matched:=true
		for i in 8:
			if rng.randi()%int(stats[2*i])!=0:
				matched=false
				break
		if matched: return n
	return -1

# Replay CD launch records in their native pixel coordinates. The first
# two loss cases share the stationary baseline after one guidance step.
func test_projectile_loss():
	var sim:=Duel.Sim.new(31)
	sim.terrain_solid.clear()
	var models:={}
	for line in FileAccess.get_file_as_string("res://tests/projectile_loss.txt").split("\n",false):
		var r:=PackedInt32Array(Array(line.split_floats(" ")))
		var kind:=r[0]
		var repair:=Duel.Sim.REPAIRS.has(kind)
		models[r[1]]=true
		for loss in ["source","target","early"]:
			if loss=="early" and not (r[2] and r[3]): continue
			sim.units.clear()
			var battle:=FlightProbe.new(sim)
			sim.battle=battle
			var gun:=sim.spawn(kind,0,Vector2(112,188),"")
			var victim:=sim.spawn(33,0 if repair else 2,Vector2(172,188),"")
			var origin:=Vector2(r[4],r[5])
			var aim:=Vector2(r[6],r[7])
			var s:Duel.Combat.Shot
			gun.readiness=10
			gun.heading=PI/2
			gun.head_dir=4
			if repair:
				victim.hp[Duel.Sim.REPAIRS[kind]]=1
				battle.targets[gun]=victim
				battle.auto_repair(gun)
				s=battle.repairs[0]
			elif kind in [67,68,69]:
				gun.pos=origin-Vector2(23,-47)
				battle.launch_station_charge(gun,aim)
				s=battle.repairs[0]
			elif r[2] and r[3]:
				if kind in [9,20,31,42]: gun.pos=Vector2(100.5,199.5) # CD corner (100, 200)
				battle.launch(gun,victim)
				s=battle.shots[0]
				battle.shots.resize(1)
			else:
				# Use the CD spread result for straight and fighter rounds.
				s=Duel.Combat.Shot.new()
				s.source=gun
				if r[3]: s.target=victim
				s.model=r[1]
				s.pos=origin
				s.endpoint=aim
				s.speed=r[8]
				s.primary=r[9]
				s.secondary=r[10]
				s.turn_period=r[11]
				s.extra_radius=r[12]
				s.fixed=r[2]==0
				if s.fixed:
					var delta:=aim-origin
					var distance:=maxf(absf(delta.x),absf(delta.y))
					s.flight_pos=origin
					s.direction=delta/distance
					s.remaining=floori(distance/s.speed)
				battle.shots.append(s)
			var index:=16 if loss=="early" else 13
			var arrival:=r[index]
			var point:=Vector2(r[index+1],r[index+2])
			var recipient:Duel.Sim.Unit
			var stats:Array=Duel.Combat.missile_stats[r[1]]
			var ok:=s.model==r[1] and s.extra_radius==r[12] and s.endpoint==aim
			for tick in range(1,arrival+1):
				if tick==(1 if loss=="early" else 2):
					var dead:=gun if loss=="source" else victim
					sim.resolve_effect(dead,PackedInt32Array([200,0,0,0,0,0,0,0]),-1); sim.settle_units()
					ok=ok and not dead.alive and s.source!=dead and s.target!=dead
				if tick==arrival and loss=="source":
					recipient=sim.spawn(33,2,point,"")
					sim.units.erase(recipient)
					sim.units.push_front(recipient)
					recipient.hp.fill(50)
					recipient.maximum.fill(75)
					if s.model==117: recipient.hp[3]=1
					var seed_value:=minimum_roll_seed(stats)
					ok=ok and seed_value>=0
					sim.rng.seed=seed_value
				battle.draw=tick%5
				battle.fly(); battle.land()
				ok=ok and battle.shots.size()+battle.repairs.size()==int(tick<arrival)
			if recipient:
				ok=ok and recipient.owner==2 and gun.xp==0 and battle.contacts>0
				for i in 4:
					var expected:=0 if s.model==117 and i==3 else 50-int(stats[4*i+1])
					ok=ok and recipient.hp[i]==expected and recipient.maximum[i]==75-int(stats[4*i+3])
			check(ok and s.pos==point,"model %d loss %s at %s expected %s"%[r[1],loss,s.pos,point])
	check(models.size()==42,"all CD combat projectile models")

func test_long_flight():
	var sim:=Duel.Sim.new(31)
	sim.units.clear()
	var battle:=FlightProbe.new(sim)
	sim.battle=battle
	var gun:=sim.spawn(9,0,Vector2(700.5,199.5),"")
	var victim:=sim.spawn(33,2,Vector2(772,188),"")
	gun.facing=battle.sector(victim.pos-gun.pos) # type 9 fires along its hull
	battle.guided_volley(gun,victim)
	var s:=battle.shots[0]
	sim.resolve_effect(victim,PackedInt32Array([200,0,0,0,0,0,0,0]),-1); sim.settle_units()
	for tick in range(1,189):
		battle.draw=tick%5
		battle.fly(); battle.land()
		if tick==120: check(s.pos==Vector2(281,70),"CD model 21 at six seconds")
	check(s.ticks==188 and s.pos==Vector2(9,2) and battle.shots.is_empty(),"CD model 21 long flight")

func _initialize():
	test_after_capture()
	test_long_flight()
	test_projectile_loss()
	test_laser_after_launch()
	test_intercepted_blast()
	test_laser_range()
	test_driver_search()
	test_reflex_approach()
	test_impact_order()
	test_landing_credit()
	test_unaligned_launch()
	test_stop_on_lock()
	test_campaign_filter()
	test_repairer_approach()
	test_repairer_holds()
	test_laser_wastes_charge()
	test_after_death()
	test_no_endless_rounds()
	test_carrier_flight()
	test_targets()
	test_retarget_after_hit()
	test_last_shot()
	test_guidance()
	test_charges()
	var demo:=Duel.new()
	demo.sim.rng.seed=1234
	var b:=demo.opponent
	var s:=demo.sim.explorers[0]
	check(b.stats[10]==280 and s.stats[10]==180 and s.level==4,"CD values")
	check(not demo.battle.in_range(s,b) and not demo.battle.in_range(b,s),"outside both ranges")
	s.pos=b.pos-Vector2(250,0)
	check(demo.battle.in_range(b,s) and not demo.battle.in_range(s,b),"base reaches farther")
	s.pos=b.pos-Vector2(200,200)
	check(demo.battle.in_range(s,b),"DOS greater-axis check")
	s.pos=b.pos-Vector2(201,0)
	check(not demo.battle.in_range(s,b),"strict range boundary")
	b.readiness=10
	demo.battle.launch(b,s)
	demo.battle.launch(b,s)
	check(demo.battle.shots.size()==2 and b.readiness==-30,"double launch and reset")
	s.pos-=Vector2(50,30)
	for i in 60: demo.battle.fly(); demo.battle.land()
	check(demo.battle.contacts==2 and s.hp[0]<30 and b.xp==0,"moving target and base hits")
	s.readiness=10
	s.spend_charge()
	for i in 39: demo.sim.settle_units()
	check(b.readiness==9,"no second volley before 2 seconds")
	demo.sim.settle_units()
	check(b.readiness==10 and s.readiness==-10,"40 shared DOS readiness updates")
	for i in 20: demo.sim.settle_units()
	check(s.readiness==10,"promoted Explorer retains 60-update cycle")
	check(demo.sim.mother==null,"no BASIC flagship in duel")
	var squad:=Duel.new(4)
	check(squad.battle.acquire(squad.sim.explorers[0])==null,"no friendly fire")
	squad.start()
	squad.advance(4.0)
	for u in squad.sim.explorers:
		check(u.course.is_empty() and squad.battle.in_range(u,squad.opponent) and u.readiness<0,"each scout arrives and fires")
	for size in [1,4]:
		var d:=Duel.new(size)
		d.sim.rng.seed=123
		d.start()
		d.advance(0.5)
		d.running=false
		var instant:=d.sim.time
		d.advance(1.0)
		check(d.sim.time==instant,"pause")
		d.start()
		var at_end:=-1
		for i in 3600:
			d.advance(Duel.DT)
			if d.ended and at_end<0: at_end=d.battle.contacts
			if not d.running: break
		print("size ",size," elapsed ",d.sim.time," contacts ",d.battle.contacts," scouts ",d.sim.explorers.size()," base ",d.opponent.hp[0])
		check(d.ended and not d.running and d.battle.shots.is_empty(),"round ends cleanly")
		check(at_end==d.battle.contacts,"no hits during final explosion")
		check(not d.battle.fx.destruction.active(),"duel waits for final explosions")
		check(d.opponent.alive==(size==1),"solo loss and group victory")
		var codes:=d.sim.resources.values().map(func(item): return item.code)
		check(codes.has(103) and codes.has(106),"crystal and solinite")
	print("Duel test failures: ",failures)
	quit(failures)
