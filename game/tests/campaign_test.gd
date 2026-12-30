extends SceneTree

const Campaign=preload("res://scripts/campaign.gd")
const Sim=preload("res://scripts/mission.gd")
var failures:=0
# One tick of the flagship alone: its slot in the gun pass, then charging
# and the shuttles.
func harvest(sim,flagship=null):
	for u in sim.units.filter(func(u): return u==flagship if flagship else u==sim.mother or (u.kind==6 and sim.sector_id and u.owner>1)):
		sim.mining.work(u)
		if u.readiness<10: u.recharge(sim.rng.randi())
	sim.mining.fly()

func defend(sim):
	for u in sim.units.duplicate():
		if u.kind==6 and u.owner>1: sim.enemy_ai.defend(sim,u)

func check(test:bool,label:String):
	if not test:
		failures+=1
		print("FAIL ",label)
	else: print("OK ",label)

func test_solinite():
	# Count type 112 separately from the three-unit fragments and intact packs.
	for sector in [20,42,67]:
		var sim:=Sim.new(sector)
		var points:=sim.resources.keys().filter(func(p):
			var item:=sim.resources[p]
			return item.code==106 and item.quantity==2)
		var expected:int={20:3,42:6,67:9}[sector]
		check(points.size()==expected,"CAMP%d loose solinite count"%sector)
		# Isolate each imported pickup so adjacent deposits cannot redirect the shuttle.
		var deposits:=sim.resources.duplicate()
		var before:=int(sim.stock[106])
		for point:Vector2 in points:
			sim.resources.clear()
			sim.resources[point]=deposits[point]
			sim.mother.pos=point+Vector2.LEFT*120
			for i in 300:
				harvest(sim)
				if sim.resources.is_empty() and sim.shuttles.is_empty(): break
		check(sim.stock[106]==before+2*expected,"CAMP%d solinite delivery"%sector)

const SECTOR_ART:={10:12,13:5,20:20,23:2,30:6,31:2,32:2,34:2,35:8,48:38,53:5,57:5,66:24,77:18}

# CD 0x527D draws the gates as still tiles. 0xD8A2 and 0xEBC5 swap the 25
# tiles of a hyperlock for the open ones.
func test_gate_art():
	for id in [32,21,38]:
		var field:=Sim.new(id,Vector2i(80,60),1)
		var terrain=preload("res://scenes/world/terrain.tscn").instantiate()
		terrain.setup(field)
		var layer:=terrain.get_node_or_null("Gates") as TileMapLayer
		var expected:={}
		for y in 120:
			for x in 160:
				var tile:=int(field.data.terrain[y][x])
				if id!=32 and tile>=6175 and tile<6200 or tile>=6225 and tile<6245: expected[Vector2i(x,y)]=tile
		check(layer!=null and layer.material.get_shader_parameter("original_palette")==true and gate_tiles(layer)==expected,"gates keep the CD colours %d"%id)
		if id!=32:
			field.unlock()
			terrain.refresh()
			for cell in expected:
				if expected[cell]<6200: expected[cell]+=25
			check(layer!=null and gate_tiles(layer)==expected,"open hyperlock turns green %d"%id)
		terrain.free()
	var Gates:=preload("res://scripts/world/gates.gd")
	# Sector 32: north tiles 60..64, south 90..94, west 35..39, east 40..44.
	for sample in [[Vector2i(61,1),Vector2(1500,44)],[Vector2i(91,119),Vector2(2220,2836)],[Vector2i(0,37),Vector2(44,900)],[Vector2i(158,42),Vector2(3796,1020)]]:
		check(Gates.label_center(sample[0])==sample[1],"gate number is centred %s"%sample[0])

# CD 0xEC35 gives the droid -100 shields, so its own blast follows.
func test_droid_lock():
	for tech in [0,15]:
		var field:=Sim.new(21,Vector2i(80,60),1)
		var at:=field.nav.get_point_position(Vector2i(2,102))
		var droid:=field.spawn(21,0,at,"Bomb Droid")
		var near:=field.spawn(33,0,at+Vector2(48,0),"")
		var spare:=field.spawn(21,0,at+Vector2(400,0),"Bomb Droid")
		field.units.assign([field.mother,droid,near,spare])
		droid.hp[2]=tech
		field.selected.assign([droid,near])
		var hp:=near.hp[0]
		var stats:=field.campaign_stats.duplicate()
		field.check_gates()
		check(field.lock_open and not droid.alive and droid not in field.units and field.selected==[near],"the lock consumes the droid, Tech %d"%tech)
		check(field.reward_at>field.time and field.campaign_stats==stats,"report waits for the explosion, no loss credit %d"%tech)
		field.battle.fly(); field.battle.land()
		check((near.hp[0]<hp)==(tech>0) and spare.alive,"droid blast at the lock, Tech %d"%tech)
	var sealed:=Sim.new(38,Vector2i(126,117),1)
	sealed.check_gates()
	check(sealed.lock_open and sealed.mother.alive,"the flagship survives its own lock")

func gate_tiles(layer:TileMapLayer) -> Dictionary:
	var tiles:={}
	if layer:
		for cell in layer.get_used_cells():
			var at:=layer.get_cell_atlas_coords(cell)
			tiles[cell]=6000+at.y*30+at.x
	return tiles

func test_sector_art(field:Sim):
	var view:=preload("res://scripts/world/units.gd").new()
	view.sim=field
	# Four 5x5 blocks form a single background, including the gaps between modules.
	var group:=field.sector_id in [13,23,30,31,32,34,35,53,57]
	if group or field.sector_id in [21,38]:
		var terrain=preload("res://scenes/world/terrain.tscn").instantiate()
		terrain.setup(field)
		var hull:=terrain.get_node_or_null("SectorHull") as TileMapLayer
		if group:
			var complete:=hull!=null and hull.get_used_cells().size()==100 and hull.get_used_rect().size==Vector2i(10,10)
			if complete:
				var area:=Rect2(hull.get_used_rect())
				for u in field.units:
					if u.objective: complete=complete and area.encloses(Rect2(u.bounds.position/24,u.bounds.size/24))
			check(complete,"MAP hull under modules %d"%field.sector_id)
		else:
			check(hull==null,"hyperlock stays on terrain %d"%field.sector_id)
		terrain.free()
	var bounds:=Rect2(Vector2.ZERO,view.shipsc.get_size())
	var seen:=0
	var valid:=true
	for u in field.units:
		var special:=view.sheet_for(u)==view.shipsc
		valid=valid and special==(u.objective and field.sector_id in SECTOR_ART)
		if not special: continue
		seen+=1
		var heading:=u.heading
		var station:=u.station_frame
		for i in Sim.STATION_FRAMES.get(u.kind,16):
			u.heading=i*PI/8
			u.station_frame=i
			var rect:=view.art(u)
			var frame:int=16-i if u.campaign_tag==-2 and i>8 else i
			valid=valid and bounds.encloses(rect) and rect.position.x==frame*u.frame.size.x
			if u.has_head: valid=valid and bounds.encloses(view.head_art(rect,i))
		u.heading=heading
		u.station_frame=station
		u.owner=0
		valid=valid and view.sheet_for(u)!=view.shipsc
		u.owner=3
	check(valid and seen==SECTOR_ART.get(field.sector_id,0),"sector sprites %d"%field.sector_id)
	view.free()

func test_campaign_specialists():
	var count:=0
	for sector in [12,13,30,32,35,37,53,57]:
		var sim:=Sim.new(sector)
		var ships:=sim.units.filter(func(u): return u.kind==35 and u.owner==3)
		for ship:Sim.Unit in ships:
			count+=1
			sim.units.assign([ship])
			var target:=sim.spawn(33,0,ship.pos+Vector2(120,0),"Explorer")
			var initial_shield:=target.hp[0]
			ship.readiness=10
			ship.heading=PI/2
			sim.battle.shots.clear()
			sim.battle.update()
			check(sim.battle.targets.get(ship)==target and sim.battle.shots.is_empty() and not ship.objective,"alien Switcher scans without a swap in %d"%sector)
			sim.battle.update()
			var rounds:Array=sim.battle.shots
			check(rounds.size()==1 and rounds[0].fixed and rounds[0].model==ship.stats[11] and rounds[0].speed==29 and ship.readiness-ship.stats[8] in [0,1],"CAMP%d alien gun uses field weapon"%sector)
			for i in 6: sim.battle.fly(); sim.battle.land()
			check(target.hp[0]<initial_shield,"alien gun hits in %d"%sector)
			check(ship.level==Sim.State.MAX_LEVEL and ship.xp==0,"max rank Switcher in %d"%sector)
	check(count==15,"all armed campaign Switchers")
	var field:=Sim.new(32)
	field.units.clear()
	field.terrain_solid.clear()
	field.movement.rebuild_paths()
	var scout:=field.spawn(33,0,Vector2(983,480),"Scout")
	var actor:=field.spawn(35,3,Vector2(503,480),"Alien")
	actor.readiness=10
	field.battle.order_rng.seed=24 # 0 mod 30 opens the 0xAE6D refresh
	field.battle.update()
	field.step_units()
	check(field.battle.pursuit.get(actor)==scout and not actor.course.is_empty(),"armed Switcher pursues distant scout")
	var normal:=field.spawn(35,2,actor.pos,"Switcher")
	check(not field.battle.can_target(normal,scout) and not field.battle.can_pursue(normal),"ordinary Switcher has no gun")
	var traps:=Sim.new(10)
	var launchers:=traps.units.filter(func(u): return u.kind==13 and u.owner==3)
	traps.units.assign(launchers)
	var friendly:=traps.spawn(20,3,launchers[0].pos+Vector2(48,0),"BattleMech")
	traps.spawn(33,0,launchers[0].pos+Vector2(96,0),"Scout")
	for tick in 30: traps.battle.update()
	check(launchers.size()==12 and friendly in traps.units and launchers.all(func(u): return not u.payload and not traps.battle.targets.has(u)),"CAMP10 launchers require an explicit load")

func test_computer_repair():
	for kind in Sim.REPAIRS:
		var sim:=Sim.new(31)
		sim.units.clear()
		var healer:=sim.spawn(kind,3,Vector2(300,300),"Repair")
		var ally:=sim.spawn(33,2,Vector2(420,300),"Ally")
		var system:int=Sim.REPAIRS[kind]
		ally.hp[system]=1
		healer.readiness=10
		healer.head_dir=4
		sim.battle.auto_repair(healer)
		check(sim.battle.targets.get(healer)==ally,"repair %d chooses allied faction"%kind)
		sim.battle.auto_repair(healer)
		check(sim.battle.repairs.size()==int(kind in [1,12]),"repair %d launch alignment"%kind)
		if sim.battle.repairs.is_empty():
			healer.heading=PI/2
			sim.battle.auto_repair(healer)
		for tick in 80: sim.battle.fly_repairs(); sim.battle.land()
		check(ally.hp[system]>1,"repair %d restores allied subsystem"%kind)

func test_raid_contacts():
	for kind in [14,15]:
		var sim:=Sim.new(31)
		sim.units.clear()
		var origin:=Vector2(1000,1000)
		var gun:=sim.spawn(kind,2,origin,"Raider")
		var school:=sim.spawn(58,0,origin,"Academy")
		var scout:=sim.spawn(33,0,origin,"Explorer")
		var battle=sim.battle
		gun.readiness=Sim.State.READY
		# Offsets from the raider to sprite centres. Same cases as raid_contacts on CD.
		var reach:=gun.stats[10]+400+33
		for row in [[reach+7,0,900,school],[reach+10,0,900,school],[reach+11,0,900,null],
				[11-reach,0,900,null],[0,reach-4,900,null],[410,0,405,school],
				[411,0,400,school],[412,0,400,scout]]:
			school.pos=origin+Vector2(row[0],row[1])
			scout.pos=origin+Vector2(0,-row[2])
			battle.forget(gun)
			check(battle.acquire(gun)==null and battle.pursuit.get(gun)==row[3],"raider %d pursuit at %s vs %d"%[kind,school.pos-origin,row[2]])
		school.pos=origin+Vector2(180,0)
		scout.pos=origin+Vector2(0,-96)
		school.hp[0]=10
		scout.hp[0]=30
		battle.pursuit[gun]=scout
		gun.rescan=true
		battle.update()
		check(battle.targets.get(gun)==school and battle.pursuit.get(gun)==school and gun.readiness==10,"raider %d acquires weaker shield before firing"%kind)
		battle.pursuit[gun]=scout
		scout.hp[0]=5
		gun.readiness=9
		battle.update()
		check(battle.targets.get(gun)==school and battle.pursuit.get(gun)==school,"raider %d retains lock over new pursuit while charging"%kind)
		gun.readiness=10
		battle.update()
		check(gun.readiness<10 and battle.shots.any(func(s): return s.source==gun and s.target==school),"raider %d fires on locked school"%kind)
		battle.respond(gun)
		gun.readiness=10
		battle.update()
		check(battle.targets.get(gun)==scout and battle.pursuit.get(gun)==scout and gun.readiness==10,"raider %d hit prompts fresh choice"%kind)
		battle.update()
		check(gun.readiness<10 and battle.shots.any(func(s): return s.source==gun and s.target==scout),"raider %d fires on new contact next tick"%kind)

# CD capture_orders. Keep the 1/30 movement refresh separate from the
# weapon scan, which may replace the AI's movement target on that tick.
func test_capture_orders():
	for owner in [0,2]:
		for station in [false,true]:
			for scan in [false,true]:
				var sim:=Sim.new(31)
				sim.units.clear()
				sim.terrain_solid.clear()
				var u:=sim.spawn(14,2-owner,sim.nav.get_point_position(Vector2i(35,50)),"")
				var point:=sim.nav.get_point_position(Vector2i(40,50))
				var gun:=sim.spawn(69 if station else 38,owner,point+(Vector2(24,-24) if station else Vector2.ZERO),"")
				sim.contact(gun,u,PackedInt32Array([0,0,0,0,0,0,100,0])); sim.settle_units()
				u.readiness=10
				var ok:=true
				for tick in range(1,221):
					if tick==110 and not station: gun.pos=sim.nav.get_point_position(Vector2i(46,50))
					sim.battle.order_rng.seed=24 if tick in [1,110] else 1
					sim.step_units()
					if scan: sim.battle.acquire(u)
					sim.battle.follow(u)
					var linked:bool=owner==0 or (not scan and not (station and tick>=172))
					var x:=36+mini(2,floori((tick-1)/24.0))
					if tick>=110 and not station: x=39+(floori((tick-110)/24.0) if linked else 0)
					var cell:=sim.cell_at(u.committed_pos)
					if cell!=Vector2i(x,50) or sim.battle.pursuit.get(u)!=(gun if linked else null) or sim.battle.targets.has(u):
						check(false,"capture owner %d station %s scan %s tick %d cell %s linked %s"%[owner,station,scan,tick,cell,sim.battle.pursuit.has(u)])
						ok=false
						break
				if ok: check(true,"capture route owner %d station %s scan %s"%[owner,station,scan])
		for kind in [14,15]:
			test_capture_lock(owner,kind,false)
			if owner==0: test_capture_lock(owner,kind,true)

func test_capture_lock(owner:int,kind:int,release:bool):
	var sim:=Sim.new(31)
	sim.units.clear()
	sim.terrain_solid.clear()
	var u:=sim.spawn(kind,2-owner,sim.nav.get_point_position(Vector2i(35,50)),"")
	var gun:=sim.spawn(38,owner,sim.nav.get_point_position(Vector2i(40,50)),"")
	var foe:=sim.spawn(53,2-owner,sim.nav.get_point_position(Vector2i(35,45)),"")
	sim.contact(gun,u,PackedInt32Array([0,0,0,0,0,0,100,0])); sim.settle_units()
	if release:
		sim.commands.select_unit(u)
		sim.commands.halt()
		check(not sim.battle.pursuit.has(u),"halt releases captor")
	u.readiness=10
	sim.battle.order_rng.seed=24
	u.rescan=true
	for tick in range(1,4):
		sim.step_units()
		sim.battle.update()
		var preferred:=foe if owner!=0 else (null if release else gun)
		check(sim.battle.targets.get(u)==foe and sim.battle.pursuit.get(u)==preferred and sim.battle.shots.size()==int(tick>=2),"capture %d owner %d released %s tick %d"%[kind,owner,release,tick])

# CD capture_fire. Force the random search to succeed only on gate and tick 10.
func test_capture_fire():
	var sim:=Sim.new(31)
	sim.terrain_solid.clear()
	for owner in [0,2]:
		for kind in [14,15]:
			for ready in [10,6]:
				for moving in [false,true]:
					for gate in [1,8]:
						check_capture_fire(sim,owner,kind,ready,moving,gate)

func check_capture_fire(sim:Sim,owner:int,kind:int,ready:int,moving:bool,gate:int):
	sim.units.clear()
	sim.battle=preload("res://scripts/combat.gd").new(sim)
	var start:=sim.nav.get_point_position(Vector2i(35,50))
	var u:=sim.spawn(kind,2-owner,start,"")
	var gun:=sim.spawn(38,owner,sim.nav.get_point_position(Vector2i(40,50)),"")
	var foe:=sim.spawn(53,2-owner,sim.nav.get_point_position(Vector2i(35,45)),"")
	u.computer_pilot=u.owner!=0
	if moving:
		for i in range(1,6): u.course.append(start+Vector2.RIGHT*24*i)
		for i in 12: sim.step_units()
	gun.readiness=-100
	foe.readiness=-100
	u.readiness=ready
	u.hp[3]=1
	sim.battle.resolve_area(u.pos,5,gun,20)
	var lock_tick:=1 if owner==0 else (10 if gate==1 and ready<10 else gate)
	# Charging follows the guns (0x15954), so the last point counts one tick later.
	var fire_tick:=maxi(lock_tick+1,11-ready if ready<10 else 0)
	var label:="capture fire %d owner %d ready %d moving %s gate %d"%[kind,owner,ready,moving,gate]
	check(u.owner==owner and u.rescan==(owner==0),label+" hit")
	for tick in range(1,fire_tick+1):
		sim.battle.order_rng.seed=1
		sim.step_units()
		sim.rng.seed=24 if tick in [gate,10] else 1
		sim.battle.update()
		var target:=foe if tick>=lock_tick else null
		if sim.battle.targets.get(u)!=target or u.rescan or sim.battle.shots.size()!=int(tick==fire_tick):
			check(false,label+" tick %d lock %s shots %d"%[tick,sim.battle.targets.has(u),sim.battle.shots.size()])
			return
	check(true,label)

# moving_capture in probe_combat.py uses the full hit response before
# transfer. Isolate movement by leaving automatic weapon scans disabled.
func test_moving_capture():
	var sim:=Sim.new(31)
	sim.terrain_solid.clear()
	for owner in [0,2]:
		for locked in [false,true]:
			for refresh in [false,true]:
				for capture_tick in [1,12,23]:
					for diagonal in [0,1]:
						check_moving_capture(sim,owner,locked,refresh,capture_tick,diagonal)

func check_moving_capture(sim:Sim,owner:int,locked:bool,refresh:bool,capture_tick:int,diagonal:int):
	sim.units.clear()
	sim.battle=preload("res://scripts/combat.gd").new(sim)
	var start:=sim.nav.get_point_position(Vector2i(35,50))
	var u:=sim.spawn(14,2-owner,start,"")
	var gun:=sim.spawn(38,owner,sim.nav.get_point_position(Vector2i(36,45)),"")
	u.computer_pilot=u.owner!=0
	u.hp[3]=1
	for i in range(1,6): u.course.append(start+Vector2(1,diagonal)*24*i)
	var label:="capture owner %d lock %s refresh %s tick %d diagonal %d"%[owner,locked,refresh,capture_tick,diagonal]
	var goal:=Vector2i(40,50+5*diagonal)
	for tick in range(1,61):
		sim.battle.order_rng.seed=24 if refresh and tick==capture_tick+1 else 1
		sim.step_units()
		if tick==capture_tick:
			if locked: sim.battle.targets[u]=gun
			sim.battle.resolve_area(u.pos,5,gun,20)
			if owner==0 and locked: goal=Vector2i(36,50+diagonal)
		if refresh and tick==capture_tick+1: goal=Vector2i(36,45)
		var offset:=Vector2(1,diagonal)*tick
		var cell:=Vector2i(35,50)+Vector2i(1,diagonal)*ceili(tick/24.0)
		if tick>24 and refresh:
			var delay:=maxi(0,capture_tick+9-24) if owner==0 else 0
			var north:=maxi(0,tick-24-delay)
			offset=Vector2(24,24*diagonal-north)
			cell=Vector2i(36,50+diagonal-ceili(north/24.0))
		elif tick>24 and owner==0 and locked:
			offset=Vector2(24,24*diagonal)
			cell=Vector2i(36,50+diagonal)
		if u.pos!=start+offset or sim.cell_at(u.committed_pos)!=cell or (tick>=capture_tick and (u.owner!=owner or u.goal_cell!=goal)):
			check(false,"%s at %d got %s cell %s goal %s"%[label,tick,u.pos-start,sim.cell_at(u.committed_pos),u.goal_cell])
			return
	check(true,label)

func test_raid_pair():
	var sim:=Sim.new(31)
	sim.units.clear()
	var spread:=sim.spawn(14,2,Vector2(480,480),"Spreadfire")
	var rifle:=sim.spawn(15,2,Vector2(480,552),"Rifleman")
	var tower:=sim.spawn(53,0,Vector2(648,516),"Missile Base")
	var scout:=sim.spawn(33,0,Vector2(576,516),"Explorer")
	tower.hp[0]=10
	scout.hp[0]=30
	for u in [spread,rifle]:
		u.readiness=Sim.State.READY
		u.rescan=true
	sim.battle.update()
	check(sim.battle.targets.get(spread)==tower and sim.battle.targets.get(rifle)==tower,"both raiders prefer the weaker tower to a closer escort")
	scout.hp[0]=5
	sim.battle.respond(spread)
	sim.battle.update()
	check(sim.battle.targets.get(spread)==scout and sim.battle.pursuit.get(spread)==scout and spread.readiness==10,"hit raider switches to the damaged escort")
	check(sim.battle.targets.get(rifle)==tower and sim.battle.pursuit.get(rifle)==tower and rifle.readiness<10,"unhit wingman keeps firing on tower")

# Observe the unmodified seeded fight. Read future draws on a copy so
# capturing a turn or damage roll never advances the simulation RNG.
class RaidFlight extends "res://scripts/combat.gd":
	var tick:=0
	var missiles:Array[Shot]=[]
	var samples:=PackedStringArray()
	var landing:Array[int]=[]
	var copy:=RandomNumberGenerator.new()

	# First burst and concurrent Rifleman shots, in launch order.
	var rounds:Dictionary[Shot,Array]={}

	func fixed_shot(u:Sim.Unit,v:Sim.Unit,origin:Vector2,speed:int,index:=0):
		copy.state=sim.rng.state
		super.fixed_shot(u,v,origin,speed,index)
		if tick>221: return
		var s:=shots[-1]
		var aim:=s.endpoint-sim.nav.offset
		rounds[s]=[tick,u.kind,copy.randi()%u.stats[5],copy.randi()%u.stats[4],
			int(origin.x-sim.nav.offset.x),int(aim.x),int(aim.y),0,0]

	func fly():
		super.fly()
		if tick>237: return
		for s in shots:
			if rounds.has(s) and not s.arrived:
				var p:=s.pos-sim.nav.offset
				rounds[s].append_array([p.x,p.y])

	# Same 0xAE6D draws as nomad_raid on CD: 1 while contact is lost, else 30.
	func chase(u:Sim.Unit,v:Sim.Unit,cell:Vector2i):
		order_rng.seed=6580 if tick>=901 and tick<960 else 24
		super.chase(u,v,cell)

	func resolve_area(origin:Vector2,extra:int,source:Sim.Unit,model:=-1):
		if model==37 and not landing.is_empty():
			copy.state=sim.rng.state
			var shield:=copy.randi()%2
			copy.randi() # Maximum shield uses a separate roll.
			samples[landing.pop_front()]+=" %d %d"%[shield,copy.randi()%2]
		if tick<=237 and model in [8,9]:
			for s in rounds:
				if s.source!=source or s.endpoint!=origin or rounds[s][7]!=0: continue
				var before:=s.target.hp[0]
				super.resolve_area(origin,extra,source,model)
				rounds[s][7]=tick
				rounds[s][8]=before-s.target.hp[0]
				return
		super.resolve_area(origin,extra,source,model)

	func guide(s:Shot)->bool:
		if tick>=142 or s.model!=37: return super.guide(s)
		if not missiles.has(s): missiles.append(s)
		copy.state=sim.rng.state
		var arrived:=super.guide(s)
		var p:=s.pos-sim.nav.offset
		var sample:="%d %d %d %d %d %d %d %d %d %d %d %d"%[
			tick,missiles.find(s),copy.randi()%12,copy.randi()%12,copy.randi()%12,
			p.x,p.y,s.primary,s.secondary,int(s.locked),int(arrived),s.target.pos.x-sim.nav.offset.x]
		if arrived: landing.append(samples.size())
		samples.append(sample)
		return arrived

# Tick, actor, reserved x/y, gun target, pursuit, remaining shield, new shots.
# Only changes and shots are stored. CD consumes the same shield losses.
func test_raid_battle(turn_first:bool):
	var sim:=Sim.new(31)
	sim.battle=RaidFlight.new(sim)
	sim.units.clear()
	sim.terrain_solid.clear()
	sim.rng.seed=19
	sim.battle.fx.rng.seed=31
	sim.battle.fx.destruction.rng.seed=31
	for row in [[14,35,50],[15,65,50],[53,50,50],[33,50,35]]:
		var u:=sim.spawn(row[0],2 if row[0]<20 else 0,sim.nav.get_point_position(Vector2i(row[1],row[2])),"")
		u.readiness=Sim.State.READY
		u.heading=0.0 if turn_first else PI/2
	var fleet:=sim.units.duplicate()
	sim.movement.rebuild_paths()
	var trace:={}
	for line in FileAccess.get_file_as_string("res://tests/nomad_raid.txt").split("\n",false):
		var row:=line.split_floats(" ")
		trace[Vector2i(row[0],row[1])]=PackedInt32Array(Array(row.slice(2)))
	var expected:={}
	for tick in range(1,67 if turn_first else 990):
		sim.battle.tick=tick
		sim.time+=Sim.STEP_DT
		# Hold idle headings and allow a fresh search on every weapon pass.
		sim.battle.idle_rng.seed=31
		if tick==901: fleet[3].pos=sim.nav.get_point_position(Vector2i(100,35))
		if tick==960:
			var flagship:=sim.spawn(6,0,sim.nav.get_point_position(Vector2i(10,46)),"Flagship")
			fleet[0].campaign_tag=3
			sim.enemy_ai.direct(sim,fleet[0],{})
			check(sim.battle.pursuit.get(fleet[0])==flagship,"renewed raid order selects distant flagship")
		sim.step_units()
		for u in fleet:
			if u.alive: u.rescan=true
		sim.battle.update()
		for k in 3:
			var u:Sim.Unit=fleet[k]
			var key:=Vector2i(tick,k)
			if trace.has(key): expected[k]=trace[key]
			var row:PackedInt32Array=expected[k]
			var shots:=0
			for s in sim.battle.shots:
				if s.source==u and s.ticks==1: shots+=1
			var count:=row[5] if trace.has(key) else 0
			if turn_first and k==2: count=2 if tick==66 else 0
			var cell:=sim.cell_at(u.committed_pos)
			var actual:=[cell.x,cell.y,fleet.find(sim.battle.targets.get(u)),fleet.find(sim.battle.pursuit.get(u)),u.hp[0],shots]
			var wanted:=[row[0],row[1],row[2],row[3],row[4],count]
			if actual!=wanted:
				check(false,"raid tick %d actor %d expected %s got %s"%[tick,k,wanted,actual])
				return
	if not turn_first:
		var samples:=FileAccess.get_file_as_string("res://tests/nomad_missiles.txt").split("\n",false)
		check(samples.size()==90 and samples==sim.battle.samples,"four Missile Base rounds match CD flight samples")
		var shots:=FileAccess.get_file_as_string("res://tests/nomad_return_fire.txt").split("\n",false)
		var actual:Array=sim.battle.rounds.values()
		check(actual.size()==shots.size() and shots.size()==18,"complete Nomad return fire")
		for i in mini(actual.size(),shots.size()):
			var wanted:=shots[i].split_floats(" ")
			check(PackedFloat64Array(actual[i])==wanted,"CD return fire at tick %d: aim, flight and impact"%wanted[0])
	check(true,"Missile Base turns before firing" if turn_first else "Nomad raid through tower destruction, lost contact and new orders")

# One aimed shot, two Explorers moving south 48 px apart. A tower lies
# between the shooter and their lane. Only this shot is allowed to fire.
func test_crossing_fire():
	var cases:=FileAccess.get_file_as_string("res://tests/nomad_crossing.txt").split("\n",false)
	check(cases.size()==17,"complete moving target cases")
	for line in cases:
		# Gun, seed, vertical spread, trailing owner (-1 absent), contact tick, losses.
		var row:=PackedInt32Array(Array(line.split_floats(" ")))
		var sim:=Sim.new(31)
		sim.units.clear()
		sim.terrain_solid.clear()
		var start:=sim.nav.get_point_position(Vector2i(50,50))
		var gap:=192 if row[0]==14 else 240
		var gun:=sim.spawn(row[0],2,start-Vector2(gap,0),"Nomad")
		var tower:=sim.spawn(53,0,start-Vector2(96,0),"Missile Base")
		var lead:=sim.spawn(33,0,start,"Explorer")
		var trail:=sim.spawn(33,row[3],start-Vector2(0,48),"Explorer") if row[3]>=0 else null
		sim.movement.rebuild_paths()
		for u:Sim.Unit in [lead,trail]:
			if not u: continue
			u.computer_pilot=u.owner!=0
			u.course=PackedVector2Array([u.pos+Vector2(0,24),u.pos+Vector2(0,48)])
		var aim:=start+Vector2(0,2+row[2])
		for tick in range(1,row[4]+1):
			sim.step_units()
			if tick==1:
				sim.rng.seed=row[1]
				gun.readiness=Sim.State.READY
				sim.battle.fire_driver(gun,lead)
			if lead.pos!=start+Vector2(0,tick*2) or (trail and trail.pos!=lead.pos-Vector2(0,48)):
				check(false,"crossing movement %s tick %d"%[line,tick])
				return
			if sim.battle.shots.size()!=1 or sim.battle.shots[0].endpoint!=aim:
				check(false,"fixed aim %s tick %d"%[line,tick])
				return
			sim.battle.fly(); sim.battle.land()
		var losses:=[lead.maximum[0]-lead.hp[0],trail.maximum[0]-trail.hp[0] if trail else 0]
		check(sim.battle.shots.is_empty() and losses==[row[5],row[6]] and gun.xp==row[5]+row[6] and tower.hp[0]==tower.maximum[0],"crossing damage and XP %s"%line)

func test_campaign_orders():
	var sim:=Sim.new(31)
	sim.units.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	var ai=sim.enemy_ai
	var raider:=sim.spawn(14,2,Vector2(503,480),"Spreadfire")
	var flagship:=sim.spawn(6,0,Vector2(1463,480),"Flagship")
	var base:=sim.spawn(70,0,Vector2(1512,431),"Base")
	# Both anchors have x=1440. In centre coordinates the flagship is closer.
	check(ai.nearest_objective(sim,raider)==base,"equal anchor distance favours base over flagship")
	base.pos.x+=1
	check(ai.nearest_objective(sim,raider)==flagship,"one pixel breaks infrastructure tie")
	base.pos.x-=1
	var escort:=sim.spawn(33,0,Vector2(599,480),"Explorer")
	raider.campaign_tag=3
	sim.battle.targets[raider]=escort
	sim.battle.pursuit[raider]=escort
	ai.direct(sim,raider,{})
	check(sim.battle.targets[raider]==escort and sim.battle.pursuit[raider]==base,"raid redirects pursuit without interrupting gun target")
	sim.battle.targets.erase(raider)
	sim.battle.order_rng.seed=24
	sim.battle.guide_pursuit(raider)
	sim.battle.targets[raider]=escort
	escort.pos=Vector2(2000,480)
	raider.readiness=Sim.State.READY
	var course:=raider.nav_goal
	sim.battle.acquire(raider)
	check(not sim.battle.pursuit.has(raider) and course.is_finite() and raider.nav_goal==course,"lost contact preserves last course")
	ai.direct(sim,raider,{})
	check(sim.battle.pursuit.get(raider)==base and not sim.battle.targets.has(raider),"raid resumes after lost contact on order refresh")
	raider.campaign_tag=1
	raider.rally=Vector2i(12,20)
	sim.battle.targets[raider]=escort
	sim.battle.pursuit[raider]=escort
	raider.moving=true
	ai.direct(sim,raider,{})
	check(raider.refresh_order and raider.nav_goal==course,"regroup waits for reserved step")
	raider.moving=false
	ai.direct(sim,raider,{})
	check(not sim.battle.targets.has(raider) and not sim.battle.pursuit.has(raider) and raider.nav_goal==Vector2(311,480),"regroup clears pursuit and restores rally")

func test_station_aim():
	var sim:=Sim.new(21)
	sim.units.clear()
	var ai=sim.enemy_ai
	var station:=sim.spawn(69,3,Vector2(400,400),"StatCon")
	var side:Dictionary=ai.sides[3]
	side.charge=15
	ai.execute(sim,3,{69:station},side,[15,3,0,0,0])
	check(side.pc==1 and side.charge==15 and sim.battle.repairs.is_empty(),"no target skips Controller without spending")
	var anchor:=Vector2(800,860)
	var offsets:={33:Vector2(12,-12),6:Vector2(12,-12),40:Vector2(36,-12),32:Vector2.ZERO,
		53:Vector2(12,-12),56:Vector2(12,-12),62:Vector2(12,-36),69:Vector2(36,-36),70:Vector2(60,-60)}
	for kind in offsets:
		var hull:=sim.spawn(kind,0,anchor,"Target")
		hull.pos+=Vector2(hull.frame.size.x,-hull.frame.size.y)/2
		check(ai.aim_point(hull)==anchor+offsets[kind],"CD station aim %d"%kind)
		sim.units.erase(hull)
	var victim:=sim.spawn(6,0,Vector2(823,837),"Flagship")
	ai.execute(sim,3,{69:station},side,[15,3,0,0,0])
	victim.pos.x+=100
	check(sim.battle.repairs.size()==1 and sim.battle.repairs[0].endpoint==Vector2(812,848) and not sim.battle.repairs[0].target,"Controller keeps launch point after target moves")

func test_campaign_scan():
	var sim:=Sim.new(32)
	sim.units.clear()
	var droid:=sim.spawn(42,2,Vector2(1200,1200),"M-160")
	droid.readiness=Sim.State.READY
	var scrambler:=sim.spawn(10,0,droid.pos+Vector2(droid.stats[10]+100,0),"Scrambler")
	sim.battle.acquire(droid)
	check(not sim.battle.pursuit.has(droid),"Scrambler escapes droid pursuit")
	scrambler.pos=droid.pos+Vector2(48,0)
	check(sim.battle.acquire(droid)==scrambler,"droid still fires on a close Scrambler")
	var carrier:=sim.spawn(40,2,droid.pos,"Carrier")
	var scout:=sim.spawn(33,2,droid.pos,"Explorer")
	var evaser:=sim.spawn(32,0,scrambler.pos,"Evaser")
	check(sim.battle.can_target(carrier,evaser) and not sim.battle.can_target(scout,evaser),"carrier sees Evaser, scout cannot")
	var repair:=sim.spawn(34,3,scrambler.pos,"Tech Repair")
	check(sim.battle.can_target(repair,droid) and not sim.battle.can_target(repair,scrambler),"computers share repair targets")

func test_programs(field:Sim):
	# Fast-forward only waits and recharge. Keep the actual map, factory
	# exits and order dispatch for every reachable instruction.
	for plan in field.data.enemy_plans:
		var owner:=int(plan.owner)
		var side:Dictionary=field.enemy_ai.sides[owner]
		var buildings:Dictionary={}
		for u in field.units:
			if u.owner==owner and u.kind>=58: buildings[u.kind]=u
		var ok:=true
		for i in plan.orders.size():
			var row:Array=plan.orders[i]
			side.charge=15
			if int(row[0])==16: side.delays[i]=1
			field.enemy_ai.execute(field,owner,buildings,side,row)
			if side.pc!=(int(row[2]) if int(row[0])==-1 else i+1): ok=false
		check(ok,"CAMP%d side %d reaches loop"%[field.sector_id,owner])

# First line is the CD occupancy grid checksum (column major).
# Each subsequent line gives the first tick of a newly reserved cell.
const SPREADFIRE_TRACE:="res://tests/camp31_spreadfire.txt"
func spreadfire_steps() -> Dictionary[int,Vector2i]:
	var trace:=FileAccess.get_file_as_string(SPREADFIRE_TRACE).strip_edges().split("\n")
	var steps:Dictionary[int,Vector2i]={}
	for line in trace.slice(1):
		var row:=line.split_floats(" ")
		steps[int(row[0])]=Vector2i(row[1],row[2])
	return steps

func test_isolated_spreadfire():
	var sim:=Sim.new(31,Vector2i(155,37),31)
	var steps:=spreadfire_steps()
	var tiles:=sim.movement.pursuit_grid(Vector2(23,23))
	var mask:=PackedByteArray()
	for x in Sim.GRID.x:
		for y in Sim.GRID.y: mask.append(int(tiles.is_point_solid(Vector2i(x,y))))
	var school:Sim.Unit
	for other in sim.units:
		if other.kind==59: school=other
		if other.kind>=44: continue
		var cell:=Vector2i((other.hull_anchor()/Sim.CELL).floor())
		for x in int(other.frame.size.x/23):
			for y in int(other.frame.size.y/23): mask[(cell.x+x)*Sim.GRID.y+cell.y-y]=1
	var ctx:=HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(mask)
	check(ctx.finish().hex_encode()==FileAccess.open(SPREADFIRE_TRACE,FileAccess.READ).get_line(),"CAMP31 full static grid matches CD before launch")

	# Run the production meter, then freeze reinforcements and combat.
	for tick in 495: sim.enemy_ai.step(sim)
	var u:Sim.Unit=sim.units.back()
	check(u.kind==14 and u.owner==2 and u.refresh_order,"isolated Spreadfire at tick 495")
	var anchor:=steps[495]
	var pixel:=Vector2(anchor)*Sim.CELL
	for tick in range(495,1006):
		sim.time=tick*Sim.STEP_DT
		if tick==496 or tick%300==0: sim.enemy_ai.direct(sim,u,{59:school})
		# Match the CD probe's remainders. Seed 24 gives 0 mod 30.
		# Seed 6580 gives 1 mod 30, then 1 mod 17 and 1 mod 20.
		sim.rng.seed=24 if tick%300==0 else 6580
		if u.academy_target: sim.enemy_ai.advance_to_academy(sim,u)
		sim.movement.move_ship(u)
		if tick%40==5: sim.training.teach(school)
		if steps.has(tick): anchor=steps[tick]
		pixel+=(Vector2(anchor)*Sim.CELL-pixel).sign()
		if sim.cell_at(u.committed_pos)!=anchor or u.pos!=pixel+sim.nav.offset or u.xp!=int(tick==1005):
			check(false,"Spreadfire tick %d expected %s at %s, got %s at %s XP %d"%[tick,anchor,pixel,sim.cell_at(u.committed_pos),u.pos-sim.nav.offset,u.xp])
			return
		if tick==496: check(u.academy_target==school and u.course.is_empty(),"school selected before navigation refresh")
		if tick==600: check(u.academy_goal==Vector2i(127,100),"initial academy anchor")
		if tick==831: check(u.academy_goal==Vector2i(126,99),"perimeter retry after 15 blocked ticks")
	check(true,"Spreadfire matches all 511 CD ticks and first pulse")

# One case per line: extra navigation refresh (0 = none), third exit
# column, then tick/x/y triples for the first Rifleman's reservations.
func test_nomad_exit():
	var cases:=FileAccess.get_file_as_string("res://tests/camp31_rifleman.txt").strip_edges().split("\n")
	check(cases.size()==5,"five CD Rifleman departure schedules")
	var first:=spreadfire_steps()
	for line in cases:
		var row:=line.split_floats(" ")
		var refresh:=int(row[0])
		var exit_cell:=Vector2i(row[1],96)
		var rifle:Dictionary[int,Vector2i]={}
		for i in range(2,row.size(),3):
			rifle[int(row[i])]=Vector2i(row[i+1],row[i+2])
		var paths:=[first,rifle]
		var sim:=Sim.new(31,Vector2i(155,37),31)
		var school:Sim.Unit=sim.units.filter(func(u): return u.kind==59 and u.owner==2)[0]
		var wave:Array[Sim.Unit]=[]
		var cells:Array[Vector2i]=[]
		var pixels:Array[Vector2]=[]
		for tick in range(1,892):
			sim.time=tick*Sim.STEP_DT
			# Select the same events as the CD draws. Seed 1324 refreshes
			# Spreadfire, 3411 chooses the perimeter retry and 4 sends Rifleman.
			sim.rng.seed=1
			if tick==600: sim.rng.seed=1324
			if tick==refresh: sim.rng.seed=4
			sim.enemy_ai.step(sim)
			if tick in [495,693]:
				wave.append(sim.units.back())
				cells.append(Vector2i(138,96))
				pixels.append(Vector2(138,96)*Sim.CELL)
			if tick==891:
				var third:Sim.Unit=sim.units.back()
				check(third.kind==15 and third!=wave[1] and sim.cell_at(third.pos)==exit_cell and not third.bounds.intersects(wave[1].reserved),
					"CD third exit %s before movement, Rifleman refresh %d"%[exit_cell,refresh])
			for i in wave.size():
				var u:=wave[i]
				if tick==831 and i==0: sim.rng.seed=3411
				sim.movement.move_ship(u)
				cells[i]=paths[i].get(tick,cells[i])
				pixels[i]+=(Vector2(cells[i])*Sim.CELL-pixels[i]).sign()
				if sim.cell_at(u.committed_pos)!=cells[i] or u.pos!=pixels[i]+sim.nav.offset:
					check(false,"CAMP31 ship %d diverged at tick %d, refresh %d"%[i,tick,refresh])
					return
			if tick%40==5: sim.training.teach(school)
		check(wave[0].kind==14 and wave[1].kind==15,"both CD trajectories through tick 891, refresh %d"%refresh)

# Keep the five-way target comparison independent of live routing.
func test_nomad_formation():
	var sim:=Sim.new(31,Vector2i(155,37),31)
	var goals:=[]
	for spec in [[14,108,84],[15,110,84],[15,108,86],[14,108,82],[16,106,83]]:
		var u:=sim.spawn(spec[0],2,sim.nav.get_point_position(Vector2i(spec[1],spec[2])),"")
		var target:Sim.Unit=sim.enemy_ai.nearest_objective(sim,u)
		goals.append(Vector2i((target.hull_anchor()/Sim.CELL).floor()))
	var flagship:=Vector2i(155,37)
	var base:=Vector2i(131,36)
	check(goals==[flagship,flagship,flagship,base,base],"CD and Godot split the same formation between flagship and Terran base")

# Full 20 Hz simulation from the east gate. No forced charge or skipped waits.
# CD events record tick, launch index, reserved cell x/y and total credits.
func test_nomad_academy():
	var events:Array[PackedInt32Array]=[]
	for line in FileAccess.get_file_as_string("res://tests/camp31_academy.txt").split("\n",false):
		events.append(PackedInt32Array(Array(line.split(" ")).map(func(value): return int(value))))
	var cursor:=0
	var cells:Dictionary[int,Vector2i]={}
	var pixels:Dictionary[int,Vector2]={}
	var credits:Dictionary[int,int]={}
	var sim:=Sim.new(31,Vector2i(155,37),31)
	var buildings:={}
	for other in sim.units:
		if other.owner==2 and other.kind>=58: buildings[other.kind]=other
	var school:Sim.Unit=buildings[59]
	var wave:Array[Sim.Unit]=[]
	var side:Dictionary=sim.enemy_ai.sides[2]
	var orders:Array=sim.data.enemy_plans[0].orders
	for tick in range(1,3288):
		sim.time=tick*Sim.STEP_DT
		for u in wave:
			if tick%300==0 or u.refresh_order: sim.enemy_ai.direct(sim,u,buildings)
			sim.rng.seed=24 if tick%300==0 else 6580
			if u.academy_target: sim.enemy_ai.advance_to_academy(sim,u)
		if tick in [495,693,891,1089,1287]:
			side.charge=15
			sim.enemy_ai.execute(sim,2,buildings,side,orders[side.pc])
			wave.append(sim.units.back())
		for u in wave:
			# Draw 1 for the perimeter and retry timer, as on CD.
			sim.rng.seed=3411
			sim.movement.move_ship(u)
		if tick%40==5: sim.training.teach(school)
		while cursor<events.size() and events[cursor][0]==tick:
			var row:PackedInt32Array=events[cursor]
			var anchor:=Vector2i(row[2],row[3])
			cells[row[1]]=anchor
			credits[row[1]]=row[4]
			if not pixels.has(row[1]): pixels[row[1]]=Vector2(anchor)*Sim.CELL
			cursor+=1
		for i in wave.size():
			var u:=wave[i]
			pixels[i]+=(Vector2(cells[i])*Sim.CELL-pixels[i]).sign()*u.step_size
			if sim.cell_at(u.committed_pos)!=cells[i] or u.pos!=pixels[i]+sim.nav.offset or (u.level-1)*5+u.xp!=credits[i]:
				check(false,"CAMP31 academy ship %d tick %d expected %s at %s XP %d, got %s at %s XP %d"%[i,tick,cells[i],pixels[i],credits[i],sim.cell_at(u.committed_pos),u.pos-sim.nav.offset,(u.level-1)*5+u.xp])
				return
	check(cursor==events.size() and wave.size()==5,"five ships match CD positions and academy pulses through tick 3287")

# 0x1BF9F takes the first academy in the list, not the last. 0x11A1D
# teaches every hull of the side, whatever its group.
func test_first_academy():
	var sim:=Sim.new(43,Vector2i(3,77),7)
	var schools:=sim.units.filter(func(u): return u.kind==61 and u.owner==2)
	check(schools.size()==2,"sector 43 has two academies")
	var recruit:=sim.spawn(37,2,sim.nav.get_point_position(Vector2i(80,99)),"")
	recruit.campaign_tag=1
	recruit.refresh_order=true
	sim.enemy_ai.step(sim)
	check(recruit.academy_target==schools[0],"recruits go to the first academy")
	# 0x1D5EF overwrites the shared pointer after a search without a contact.
	# The goal set by 0xAE72 stays, so the recruit still arrives.
	recruit.readiness=Sim.State.READY
	for tick in 400:
		if sim.battle.scan_contacts(recruit,null)==null and not recruit.academy_target: break
	check(not recruit.academy_target,"a search without contacts drops the academy")
	var pupil:=sim.spawn(37,2,sim.nav.get_point_position(Vector2i(80,95)),"")
	pupil.campaign_tag=1
	pupil.academy_target=schools[0]
	pupil.computer_pilot=true
	for tick in 400:
		sim.enemy_ai.advance_to_academy(sim,pupil)
		if pupil.nav_goal.is_finite(): break
	pupil.academy_target=null
	for tick in 200: sim.movement.move_ship(pupil)
	check(sim.training.touches(pupil,schools[0]),"the course outlives the pointer")
	var guard:=sim.spawn(37,2,schools[0].pos+Vector2(-48,0),"")
	sim.training.teach(schools[0])
	check(guard.campaign_tag<=0 and guard.xp==1,"a guard without a group studies too")

func test_nomad_wave():
	var sim:=Sim.new(31,Vector2i(155,37),31)
	sim.rng.seed=31
	sim.battle.order_rng.seed=31
	sim.battle.idle_rng.seed=31
	sim.battle.fx.rng.seed=31
	sim.battle.fx.destruction.rng.seed=31
	var side:Dictionary=sim.enemy_ai.sides[2]
	var wave:Array[Sim.Unit]=[]
	var launches:=[]
	var first_pulses:=[0,0,0,0,0]
	var promotions:=[0,0,0,0,0]
	var forced_rally:=false
	var departed:Array[Sim.Unit]=[]
	var rally:=Vector2i(108,84)
	var overlap:=false
	for tick in range(1,4202):
		var pc:int=side.pc
		sim.tick(Sim.STEP_DT)
		if side.pc!=pc and pc<5:
			wave.append(sim.units.back())
			launches.append([tick,wave.back().kind])
			# 0x12D62 slides along the wall while the first berths are taken.
			var berth:=sim.cell_at(wave.back().pos)
			check(berth.y==96 and berth.x in [138,139,140,141],"CAMP31 exit at CD north wall on tick %d"%tick)
		for i in wave.size():
			var u:=wave[i]
			if first_pulses[i]==0 and u.xp>0: first_pulses[i]=tick
			if u.level==4 and promotions[i]==0:
				promotions[i]=tick
				if u.refresh_order: forced_rally=true
			if u.moving:
				for other in sim.units:
					if other!=u and other.kind<44 and u.reserved.intersects(other.reserved): overlap=true
		if tick in [697,698,721,722]:
			var column:=138 if tick<698 else (137 if tick<722 else 136)
			check(sim.cell_at(wave[1].committed_pos)==Vector2i(column,96),"solo Rifleman exit at %d"%tick)
		if tick==3287:
			check(first_pulses==[845,1005,1508,3008,1656],"seed 31 first academy pulses")
			check(promotions==[1792,1926,2485,0,0] and not forced_rally,"promotion waits for the next AI order refresh")
			check(wave.map(func(u): return sim.cell_at(u.pos))==[Vector2i(108,84),Vector2i(110,84),Vector2i(108,82),Vector2i(127,102),Vector2i(125,100)],"seed 31 positions before the raid")
			check(launches==[[495,14],[693,15],[891,15],[1089,14],[1287,16]],"CAMP31 full wave follows CD production ticks")
			check(side.pc==6 and wave.size()==5 and wave.all(func(u): return u.campaign_tag==1 and u.rally==rally),"all five share the rally order")
		if tick==3288:
			check(side.pc==7 and wave.all(func(u): return u.campaign_tag==3),"raid after 2000 ticks includes ships still at school")
		if tick==3289:
			check(wave.all(func(u): return not u.academy_target or u.refresh_order),"raid order replaces the school for all five")
		# CD 0x1D5DA often drops a distant raid before the refresh. The ship
		# then stays at the rally until a later order, see raid_departure.
		if tick>3289:
			for u in wave:
				if u in departed or not u.moving or sim.cell_at(u.course[-1])!=Vector2i(155,37): continue
				departed.append(u)
				if departed.size()==1: check(Campaign.hull(u).pos==u.course[0],"sector snapshot retains the committed cell in transit")
	check(not sim.finished and wave.size()==5 and wave.filter(func(u): return sim.cell_at(u.pos).y<80).size()>=3,"most of the wave advances north")
	check(not overlap,"CAMP31 raiders reserve distinct cells")

func test_enemy_ai():
	var sim:=Sim.new(31)
	sim.rng.seed=31
	var side:Dictionary=sim.enemy_ai.sides[2]
	var stock:=sim.stock.duplicate()
	for i in 494: sim.enemy_ai.step(sim)
	check(side.charge==14 and side.pc==0,"Nomad base charges once per 33 ticks")
	sim.step_mission()
	var first:Sim.Unit=sim.units.back()
	check(side.pc==1 and first.kind==14 and first.owner==2 and first.campaign_tag==1 and first.rally==Vector2i(108,84),"CAMP31 builds Spreadfire at full charge")
	check(side.charge<15 and sim.stock==stock,"enemy pays independently")
	sim.enemy_ai.step(sim)
	check(first.computer_pilot and first.academy_target and first.academy_target.kind==59,"new ship selects school")
	for i in 4:
		side.charge=15
		sim.enemy_ai.step(sim)
	var wave:=sim.units.filter(func(u): return u.campaign_tag==1)
	check(wave.map(func(u): return u.kind)==[14,15,15,14,16],"CAMP31 first five ships")
	sim.enemy_ai.step(sim)
	var c:=Campaign.new()
	c.checkpoint={"sector":31,"seed":31,"entry":Vector2i(-1,-1),"completed":[],"fields":{31:Campaign.field_state(sim)},"player":{}}
	var restored:=c.restore()
	var progress:Dictionary=restored.enemy_ai.sides[2]
	check(progress==side and progress.pc==5 and progress.delays[5]==1999,"restore active delay and production")
	for i in 1999: restored.enemy_ai.step(restored)
	check(progress.pc==6 and side.delays[5]==1999,"delay completes without changing saved field")
	restored.enemy_ai.step(restored)
	var raiders:=restored.units.filter(func(u): return u.campaign_tag==3)
	check(raiders.size()==5 and raiders[0].rally==Vector2i(108,84),"only the new group receives attack order")
	restored.enemy_ai.step(restored)
	check(raiders[0].nav_goal.is_finite() and raiders[0].nav_goal.distance_to(restored.mother.pos)<raiders[0].pos.distance_to(restored.mother.pos),"group moves toward player")
	check(restored.units.back().kind==21 and restored.units.back().campaign_tag==1,"next group starts at the Droid Builder")
	var split:=Sim.new(21)
	split.units=split.units.filter(func(u): return u.kind!=71)
	split.enemy_ai.step(split)
	check(split.enemy_ai.sides[2].pc==1 and split.enemy_ai.sides[3].delays[0]==29999,"lost base skips order while second computer waits")
	split.enemy_ai.sides[3].pc=1
	split.enemy_ai.sides[3].charge=15
	split.enemy_ai.step(split)
	check(split.battle.repairs.size()==1 and split.battle.repairs[0].source.kind==67 and split.enemy_ai.sides[3].charge<15,"independent torpedo order")
	check(Sim.new(32).enemy_ai.sides.is_empty(),"no reinforcements from unreachable CAMP32 data")

func test_defence():
	var sim:=Sim.new(37)
	sim.units.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	sim.rng.seed=1234
	var flagship:=sim.spawn(6,2,Vector2(503,480),"")
	var scout:=sim.spawn(33,0,Vector2(803,480),"")
	flagship.readiness=Sim.State.READY
	defend(sim)
	check(sim.units.size()==2,"no defence at 300 pixels")
	scout.pos.x-=1
	sim.enemy_ai.build_tower(sim,flagship,Vector2i(20,20),0)
	check(flagship.towers_built==0 and flagship.readiness==10,"occupied site costs no defence charge")
	for i in 6:
		for attempt in 30:
			defend(sim)
			if sim.units.size()>2: break
		if sim.units.size()!=3:
			check(false,"flagship builds tower %d"%(i+1))
			return
		var tower:=sim.units.back() as Sim.Unit
		check(tower.kind in [50,51,52,53] and tower.owner==2 and flagship.readiness==-250 and flagship.towers_built==i+1,"defensive tower %d"%(i+1))
		sim.units.erase(tower)
		sim.movement.rebuild_paths()
		for tick in 259: sim.settle_units()
		defend(sim)
		check(sim.units.size()==2 and flagship.readiness==9,"defence waits 260 ticks")
		sim.settle_units()
	var home:=flagship.pos
	flagship.pos.x+=120
	sim.battle.respond(flagship)
	check(flagship.nav_goal==home,"hit flagship returns home")
	flagship.full=PackedInt32Array([97,98,99,100])
	flagship.maximum=PackedInt32Array([90,80,70,60])
	var record:=Campaign.hull(flagship)
	var copy:=sim.spawn(6,2,Vector2(300,300),"")
	Campaign.apply_hull(sim,copy,record)
	check(copy.full==flagship.full and copy.lost(3)==40,"sector record keeps the undamaged systems")
	record.erase("full")
	record.full_shield=95
	Campaign.apply_hull(sim,copy,record)
	check(copy.full==PackedInt32Array([95,80,70,60]),"record of the first shield bar version")
	record.erase("full_shield")
	Campaign.apply_hull(sim,copy,record)
	check(copy.full==copy.maximum,"old record starts from the current maximum")
	sim.units.erase(copy)
	flagship.maximum=flagship.full.duplicate()
	var state:=Campaign.hull(flagship)
	sim.units.erase(flagship)
	flagship=Campaign.restore_unit(sim,state)
	for tick in 30: defend(sim)
	check(flagship.home_pending and flagship.home==home and flagship.towers_built==6 and sim.units.size()==2,"lost towers still count after sector restore")
	sim.units.clear()
	var guard:=sim.spawn(33,2,Vector2(503,480),"",[],3)
	guard.pos.x+=120
	guard.readiness=9
	sim.battle.check_retreat(guard)
	check(guard.course.is_empty(),"rank III holds position")
	guard.level=4
	sim.battle.check_retreat(guard)
	check(guard.nav_goal==guard.home,"rank IV retreats on recharge")
	for tick in 100: sim.step_units()
	check(guard.pos==guard.home,"guard reaches home")
	guard.pos.x+=120
	guard.readiness=8
	sim.battle.check_retreat(guard)
	check(guard.course.is_empty(),"no duplicate return during recharge")
	guard.readiness=10
	sim.battle.check_retreat(guard)
	check(not guard.retreat_issued,"ready guard can retreat again")
	var base:=sim.spawn(70,2,guard.pos+Vector2.RIGHT*120,"")
	var reach:float=guard.stats[10]+sim.battle.radius(scout)+400
	scout.pos=guard.pos+Vector2.RIGHT*reach
	sim.units.append(scout)
	sim.battle.respond(base)
	sim.battle.acquire(guard)
	check(not sim.battle.pursuit.has(guard) and not guard.rescan,"base hit gives no remote pursuit order")
	scout.pos.x-=1
	sim.battle.acquire(guard)
	check(sim.battle.pursuit.get(guard)==scout,"guard finds intruder inside its own pursuit radius")

func test_enemy_harvest():
	# CAMP48 has no production script. Its lone enemy flagship must still fly.
	var sim:=Sim.new(48,Vector2i(-1,-1),48)
	var flagship:Sim.Unit
	for u in sim.units:
		if u.kind==6 and u.owner==3: flagship=u
	sim.time=5000.0/Sim.STEP_HZ
	sim.enemy_ai.seek_resource(sim,flagship,0)
	check(not flagship.nav_goal.is_finite(),"no long flight at tick 5000")
	sim.time=5001.0/Sim.STEP_HZ
	sim.enemy_ai.seek_resource(sim,flagship,1)
	check(not flagship.nav_goal.is_finite(),"idle flagship waits for the random draw")
	sim.enemy_ai.seek_resource(sim,flagship,200)
	check(flagship.nav_goal.is_finite(),"CAMP48 computer sets course for a deposit")
	var count:=sim.resources.size()
	var before:=sim.stock.duplicate()
	for tick in 1800:
		sim.step_units()
		harvest(sim,flagship)
		if sim.resources.size()<count and flagship.shuttles.is_empty(): break
	check(flagship.pos!=flagship.home and sim.resources.size()<count and flagship.shuttles.is_empty(),"CAMP48 flies out and brings back cargo")
	check(sim.stock==before and sim.shuttles.is_empty() and sim.bay_frame==0,"enemy delivery leaves player and HUD alone")

	# CAMP58 starts with loose material inside the first enemy's launch radius.
	sim=Sim.new(58,Vector2i(-1,-1),58)
	for u in sim.units:
		if u.kind==6 and u.owner==2: flagship=u
	flagship.readiness=10
	for tick in 8: harvest(sim)
	check(flagship.shuttles.size()==1 and flagship.readiness==-149,"CAMP58 launches locally on frame seven")
	for tick in 150:
		harvest(sim)
		if not flagship.shuttles.is_empty() and flagship.shuttles[0].cargo: break
	var field:=Campaign.field_state(sim)
	check(field.resources.size()==sim.resources.size()+1,"sector snapshot preserves enemy cargo in flight")
	for tick in 150: harvest(sim)
	check(flagship.shuttles.is_empty() and Campaign.field_state(sim).resources.size()==field.resources.size()-1,"delivered enemy cargo stays off the map")

	# Match the home and pickup coordinates in the CD probe. The first
	# pickup is closer to the current ship but both are equally far from home.
	sim.units.assign([sim.mother,flagship])
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	flagship.home=Vector2(263,240)
	flagship.pos=Vector2(383,264)
	sim.time=5001.0/Sim.STEP_HZ
	sim.mining.add_deposit(Vector2(394,254),106,2,0)
	sim.mining.add_deposit(Vector2(154,204),106,3,0)
	sim.enemy_ai.seek_resource(sim,flagship,0)
	check(flagship.nav_goal==Vector2(143,192),"equal home distances favour the last pickup")

	# Both bays can dispatch, but the first craft to arrive takes the item.
	sim.resources.clear()
	sim.mother.pos=Vector2(527,264)
	sim.mining.add_deposit(Vector2(419,264),106,2,0)
	for u in sim.units:
		u.readiness=10
		u.bay_frame=7
		sim.mining.try_launch(u)
	check(sim.shuttles.size()==1 and flagship.shuttles.size()==1,"both sides can launch toward one deposit")
	before=sim.stock.duplicate()
	for tick in 150: harvest(sim)
	check(sim.stock==before and sim.resources.is_empty() and sim.shuttles.is_empty() and flagship.shuttles.is_empty(),"enemy wins the short flight without a duplicate pickup")

func test_slots():
	var base:=OS.get_temp_dir().path_join("scr-slots-%d.save"%OS.get_process_id())
	for i in Campaign.SLOT_COUNT:
		var profile:=Campaign.new(i,base)
		profile.begin("Пилот %d"%i)
		if i==0:
			check(profile.path==base,"slot one keeps existing path")
			profile.checkpoint.erase("commander")
		profile.checkpoint.player.stock[103]=10+i
		profile.save()
	for i in Campaign.SLOT_COUNT:
		var loaded:=Campaign.new(i,base)
		loaded.read()
		check(loaded.commander==("Пилот %d"%i if i else "Командир") and loaded.restore().stock[103]==10+i,"slot %d reloads independently"%i)
		check(loaded.erase() and not FileAccess.file_exists(loaded.path),"erase only slot %d"%i)

func test_return_during_combat():
	var path:=OS.get_temp_dir().path_join("scr-flight-%d.save"%OS.get_process_id())
	var game:=Campaign.new(0,path)
	var hq:=game.begin()
	hq.jump_to=31
	var sim:=game.jump(hq)
	sim.rng.seed=31
	sim.mineral_rng.seed=31
	for tick in 496: sim.enemy_ai.step(sim)
	var gun:Sim.Unit=sim.units.back()
	var enemy_state:Dictionary=sim.enemy_ai.sides.duplicate(true)
	sim.resources.clear()
	var point:=sim.mother.pos+Vector2(-84,0)
	sim.mining.add_deposit(point,103,3,0)
	sim.mother.readiness=10
	for tick in 160:
		harvest(sim)
		if not sim.shuttles.is_empty() and sim.shuttles[0].cargo: break
	# Move the loaded shuttle across a cell boundary before leaving.
	var craft:=sim.shuttles[0]
	craft.pos=Vector2(22*24+14,31*24-9)-craft.cargo_offset
	var stock:=sim.stock.duplicate()
	gun.readiness=10
	sim.battle.fire_driver(gun,sim.mother)
	check(gun.kind==14 and not sim.battle.shots.is_empty() and sim.resources.is_empty() and not sim.shuttles.is_empty() and sim.shuttles[0].cargo!=null,"CAMP31 jump during attack and cargo return")
	sim.jump_to=32
	hq=game.jump(sim)
	check(hq.stock==stock and hq.shuttles.is_empty(),"no early credit or shuttle transfer")
	check(game.checkpoint.fields[31].resources==[[22,31,103]],"CD cargo marker at shuttle, not mine")
	var disk:=Campaign.new(0,path)
	disk.read()
	hq=disk.restore()
	hq.jump_to=31
	var back:=disk.jump(hq)
	var raider:Sim.Unit=back.units.back()
	check(back.enemy_ai.sides==enemy_state and raider.pos==gun.pos,"disk round trip keeps AI program and position")
	check(raider.readiness==0 and gun.readiness==6 and raider.stats[8]==gun.stats[8] and back.mother.readiness==0,"CD resets charge and keeps cooldown stat")
	check(back.battle.shots.is_empty() and back.shuttles.is_empty() and back.stock==stock,"return clears transient projectiles and shuttles")
	var sample:Vector2=back.resources.keys()[0]
	var item:=back.resources[sample]
	check(back.resources.size()==1 and Rect2(22*24+5,31*24+7,12,12).has_point(sample) and item.code==103 and item.quantity in [1,2,3],"cargo rolls a crystal size in the saved cell")
	var replay:=disk.restore()
	check(replay.resources.has(sample) and replay.resources[sample].quantity==item.quantity,"same checkpoint gives same pickup")
	back.mother.pos=Vector2(25*24+23,32*24)
	for tick in 14: harvest(back)
	check(back.shuttles.is_empty() and back.mother.bay_frame==8,"return bay before launch")
	harvest(back)
	check(back.shuttles.size()==1 and back.shuttles[0].sample==sample,"return shuttle launches on tick 15")
	for tick in 320: harvest(back)
	stock[103]+=item.quantity
	check(back.stock==stock and Campaign.field_state(back).resources.is_empty(),"recovered cargo credited exactly once")

	# Isolate the restored Spreadfire and the same stationary enemy as on CD.
	raider.pos=back.nav.get_point_position(Vector2i(35,50))
	var foe:=back.spawn(53,0,back.nav.get_point_position(Vector2i(35,45)),"")
	foe.readiness=-100
	back.units.assign([raider,foe])
	back.battle=preload("res://scripts/combat.gd").new(back)
	for tick in range(1,13):
		back.step_units()
		back.rng.seed=24 if tick==11 else 1
		back.battle.update()
		check(back.battle.targets.get(raider)==(foe if tick>=11 else null) and back.battle.shots.size()==int(tick==12),"return Spreadfire scan 11, fire 12, tick %d"%tick)
	disk.checkpoint.fields[31].resources=[[point,103,3,0]]
	var legacy:=disk.restore()
	check(legacy.resources.size()==1 and legacy.resources[point].quantity==3,"legacy four-field pickup")
	legacy.resources.clear()
	legacy.mining.add_deposit(Vector2(24,24),102,1,0)
	legacy.mining.add_deposit(Vector2(25,25),106,2,0)
	legacy.mining.add_deposit(Vector2(120,120),106,3,0)
	check(legacy.mining.sector_markers()==[[0,1,101],[4,5,106]],"one marker per cell and distinct solinite sizes")
	disk.erase()

func _init():
	test_gate_art()
	test_droid_lock()
	test_slots()
	test_return_during_combat()
	test_enemy_harvest()
	test_defence()
	test_campaign_specialists()
	test_computer_repair()
	test_raid_contacts()
	test_capture_orders()
	test_moving_capture()
	test_capture_fire()
	test_raid_pair()
	test_raid_battle(true)
	test_raid_battle(false)
	test_crossing_fire()
	test_campaign_orders()
	test_station_aim()
	test_campaign_scan()
	test_enemy_ai()
	test_isolated_spreadfire()
	test_nomad_exit()
	test_nomad_formation()
	test_nomad_academy()
	test_first_academy()
	test_nomad_wave()
	test_campaign_losses()
	test_solinite()
	test_upgrades()
	test_rewards()
	var c:=Campaign.new()
	c.path=OS.get_temp_dir().path_join("scr-jump-%d.save"%OS.get_process_id())
	var sim:=c.begin()
	check(not c.write_failed and c.current==32 and sim.cell_at(sim.mother.pos)==Vector2i(8,95),"begin at HQ")
	check(sim.mother.owner==0 and sim.stock[106]==10 and sim.stock[103]==1,"solo starting inventory")
	var charts:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))
	var programs:=0
	for id in charts:
		var field:=Sim.new(int(id))
		# CD solo loader omits the second player's entire contingent.
		var ships:=0
		var stations:=0
		var objectives:=0
		for u in field.units:
			if u.owner==0:
				if u.kind<50: ships+=1
				else: stations+=1
			if u.objective: objectives+=1
		check(not field.units.any(func(u): return u.owner==1) and field.units.filter(func(u): return u.owner==0 and u.kind==6).size()==1,"solo flagship "+id)
		var rosters:={31:[4,3,2],32:[22,4,2],42:[1,5,1]}
		if int(id) in rosters:
			check([ships,stations,objectives]==rosters[int(id)] and not field.goal_reached(),"solo ships, stations and hostile objectives "+id)
		programs+=field.enemy_ai.sides.size()
		test_sector_art(field)
		field.tick(1.0)
		check(field.mother.alive and field.mother.owner==0,"live flagship "+id)
		if int(id) in [21,38]:
			check(not field.lock_open and field.completed.is_empty(),"locked entrance "+id)
		if int(id)==38:
			field.mother.pos=field.nav.get_point_position(Vector2i(126,117))
			field.check_gates()
		if int(id)==21:
			field.spawn(21,0,field.nav.get_point_position(Vector2i(2,102)),"Bomb Droid")
			field.check_gates()
		for dest in charts[id].exits:
			check(int(dest) in field.gates.values(),"route "+id+" to "+dest)
		for gate in field.gates:
			field.mother.pos=field.nav.get_point_position(gate)
			field.jump_to=0
			field.check_gates()
			check(field.jump_to==field.gates[gate] and not field.nav.is_point_solid(gate),"gate %s %s"%[id,gate])
		test_programs(field)
	check(programs==34,"34 active computer scripts")
	var scout:=sim.explorers[0]
	var before:=scout.pos
	scout.pos=sim.nav.get_point_position(Vector2i(0,37))
	sim.check_gates()
	check(sim.jump_to==0,"scout cannot trigger jump")
	scout.pos=before
	var reachable:=false
	for exit_cell in sim.gates:
		if sim.commands.order(sim.nav.get_point_position(exit_cell)):
			reachable=true
			break
	check(reachable,"a gate is accessible from spawn")
	sim.commands.halt()
	var flags:=sim.units.filter(func(u): return u.objective)
	check(flags.size()==2 and sim.completed.is_empty(),"mega base has two mission components")
	var lethal:=PackedInt32Array([10000,0,0,0,0,0,0,0])
	sim.resolve_effect(flags[0],lethal,0); sim.settle_units()
	sim.check_gates()
	check(sim.completed.is_empty(),"partial destruction does not complete HQ")
	sim.resolve_effect(flags[1],lethal,0); sim.settle_units()
	sim.check_gates()
	check(sim.completed==[32],"HQ completed without killing Switcher")
	var enemy:=sim.spawn(53,2,Vector2(200,100),"Base")
	enemy.readiness=10
	sim.battle.launch(enemy,sim.mother)
	check(sim.battle.shots.size()==1,"reduced enemy missile salvo")
	sim.units.erase(enemy)
	sim.battle.shots.clear()
	sim.stock[103]=9
	sim.mother.hp[1]=65
	sim.terran.learn()
	var original:=sim.units.size()
	var gate:=Vector2i(0,37)
	sim.mother.pos=sim.nav.get_point_position(gate+Vector2i(3,0))
	check(sim.commands.order(sim.nav.get_point_position(gate)),"order through west gate")
	sim.tick(5)
	check(sim.jump_to==31,"movement triggers jump")
	if sim.jump_to:
		sim.selected.assign([sim.explorers[0],sim.mother])
		sim.commands.save_group(3)
		var next:=c.jump(sim)
		check(not next.commands.recall_group(3),"new sector has independent groups")
		check(next.cell_at(next.mother.pos)==Vector2i(155,37),"arrival retains row")
		check(next.stock[103]==sim.stock[103] and next.mother.hp[1]==sim.mother.hp[1] and next.terran.waves==sim.terran.waves,"carry player state")
		next.stock[103]=0
		next.mother.hp[0]=0
		var loaded:=Campaign.new()
		loaded.path=c.path
		loaded.read()
		next=loaded.restore()
		check(next.completed==[32],"completed sectors persist")
		check(next.campaign_stats[2]==2,"destroyed stations persist after loading")
		next.construction.produce(33,0,Vector2(100,100),"Explorer")
		next.construction.produce(53,0,Vector2(190,100),"Base")
		check(next.campaign_stats[3]==1 and next.campaign_stats[4]==1,"new ships and stations counted")
		next=loaded.restore()
		check(next.campaign_stats[3]==0 and next.campaign_stats[4]==0,"restart restores counters")
		check(next.mother.alive and next.stock[103]==sim.stock[103] and loaded.current==31,"restore after loss")
		next.mother.pos=next.nav.get_point_position(Vector2i(158,37))
		next.check_gates()
		var back:=loaded.jump(next)
		check(back.commands.recall_group(3) and back.selected==[back.explorers[0],back.mother],"restore sector group after disk reload and return")
		loaded.checkpoint.fields[32].erase("groups")
		check(not loaded.restore().commands.recall_group(3),"older saves start with empty groups")
		check(back.units.size()==original and back.discoveries.size()>=sim.discoveries.size(),"return to explored HQ")
		check(back.cell_at(back.mother.pos)==Vector2i(3,37) and loaded.checkpoint.visited==[32,31],"no duplicate visit")
	DirAccess.remove_absolute(c.path)
	print("Campaign test failures: ",failures)
	quit(failures)

func test_upgrades():
	var game:=Campaign.new()
	# Exercise migration of the existing save format, including a checkpoint
	# produced before campaign bonuses were implemented.
	game.checkpoint={"sector":32,"seed":1,"entry":Vector2i(-1,-1),"fields":{},
		"completed":[10,13,30,37,48,53,66,67,77],"player":{}}
	var sim:=game.restore()
	var u:=sim.mother
	check(u.step_size==3 and u.stats[10]==480 and u.stats[28]==16 and u.sight_radius==16,"flagship speed, range and vision")
	var period:=sim.construction.charge_period()
	sim.completed.erase(77)
	check(sim.construction.charge_period()==period+6,"six ticks saved per production segment")
	u.hp=PackedInt32Array([85,65,57,0])
	u.maximum=PackedInt32Array([90,74,68,85])
	u.readiness=-100
	sim.tick(Sim.STEP_DT)
	check(u.hp==PackedInt32Array([85,66,58,1]) and u.maximum==PackedInt32Array([90,75,69,86]),"repair current and permanent subsystem damage only")
	check(u.readiness==-98,"extra mining readiness")
	for i in 120: sim.regenerate()
	check(u.hp==PackedInt32Array([85,100,100,100]) and u.readiness==10,"regeneration capped")
	sim.units.assign([u])
	sim.resources.clear()
	sim.battle.shots.clear()
	var target:=sim.spawn(53,2,u.pos+Vector2(220,0),"Target")
	harvest(sim)
	var shots:Array=sim.battle.shots
	check(u.can_attack and shots.size()==2 and shots.all(func(s): return s.source==u and s.target==target and s.model==37),"two guided flagship missiles")
	harvest(sim)
	check(sim.battle.shots.size()==2 and u.readiness<0,"shared recharge prevents repeated fire")
	for i in 70: sim.battle.fly(); sim.battle.land()
	check(target.hp[0]<target.maximum[0] and u.xp==0,"flagship missiles damage target without earning XP")
	game.checkpoint.player=Campaign.player_state(sim)
	var again:=game.restore()
	check(again.mother.armed_flagship and again.mother.stats==u.stats and again.mother.readiness==0,"upgrades survive restore without stacking")
	for pair in [[21,33],[38,36]]:
		game.checkpoint.sector=pair[0]
		var gate:=game.restore()
		check(gate.data.hints[0].text!=gate.briefing.goal,"hidden lock solution %s"%pair[0])
		game.checkpoint.completed.append(pair[1])
		gate=game.restore()
		check(gate.data.hints[0].text==gate.briefing.goal,"sector clue %s"%pair[1])

func test_rewards():
	var sim:=Sim.new(32)
	var p:=Vector2(200,100)
	var existing:=sim.construction.produce(33,0,p,"Explorer")
	for race in 4:
		sim.completed.append([24,42,22,43][race])
		for index in [0,7,9,10]:
			var kind:int=race*11+index
			var recruit:=sim.construction.produce(kind,0,p,"Recruit")
			check(recruit.level==4 and recruit.stats==PackedInt32Array(sim.ship_stats[kind][3]) and recruit.hp==recruit.maximum,"recruit IV %d"%kind)
		check(sim.construction.produce(11*race,2,p,"Enemy").level==1 and sim.construction.produce(70+race,0,p,"Base").level==1,"recruit restrictions %d"%race)
		sim.completed.append([45,41,25,44][race])
		for kind in [race*11,50+race]:
			for owner in [0,2]:
				sim.resources.clear()
				sim.mining.drop_salvage(sim.spawn(kind,owner,p,"Wreck"))
				var totals:={}
				for deposit in sim.resources.values(): totals[deposit.code]=deposit.quantity
				var code:int=[104,102,105,103][race]
				check(totals[106]==2 and totals[code]==(1 if owner==0 else 3),"salvage %d owner %d"%[kind,owner])
	check(existing.level==1,"existing fleet stays at its original level")
	var launcher:=sim.spawn(13,0,p,"Launcher")
	var cargo:=sim.spawn(21,0,p+Vector2(48,0),"Droid")
	var far:=Vector2(1500,1100)
	sim.terrain_solid.clear()
	sim.units.assign([launcher,cargo])
	check(sim.commands.launcher_order(launcher,cargo.pos,cargo) and not sim.commands.launcher_order(launcher,far,null),"launcher has normal range")
	sim.completed.append(20)
	check(sim.commands.launcher_order(launcher,far,null) and cargo.pos.distance_to(far)<20,"unlimited launch")
	check(not sim.commands.launcher_order(launcher,cargo.pos,cargo),"cannot remotely load droid")
	sim.completed.append_array([12,23,31,32,34,35,58,68])
	for kind in [50,51,52,53]:
		for owner in [0,3]:
			var shooter:=sim.spawn(kind,owner,p,"Station")
			var victim:=sim.spawn(33,3-owner,p+Vector2(100,0),"Target")
			shooter.readiness=10
			sim.battle.shots.clear()
			if kind in [50,53]: sim.battle.launch(shooter,victim)
			else: sim.battle.fire_driver(shooter,victim)
			var count:int=[3,2,4,3][kind-50] if owner==0 else 1
			check(sim.battle.shots.size()==count,"campaign salvo %d owner %d"%[kind,owner])
			if kind==51: check(shooter.readiness==(9 if owner==0 else 0),"Mass Driver recharge %d"%owner)

func test_narvek_countdown():
	var lethal:=PackedInt32Array([10000,0,0,0,0,0,0,0])
	var sim:=Sim.new(57)
	for u in sim.units.duplicate():
		if u.objective: sim.resolve_effect(u,lethal,0); sim.settle_units()
	sim.mother.pos=sim.nav.get_point_position(sim.gates.find_key(58))
	sim.check_gates()
	check(sim.jump_to==58 and sim.victory_ticks==1 and not sim.campaign_won,"Narvek east gate during countdown")
	var game:=Campaign.new()
	game.path=OS.get_temp_dir().path_join("scr-narvek-%d.save"%OS.get_process_id())
	game.begin()
	game.checkpoint.sector=57
	var east:=game.jump(sim)
	east.check_gates()
	check(east.sector_id==58 and east.victory_ticks==1 and not east.campaign_won,"Narvek countdown pauses outside 57")
	east.jump_to=57
	sim=game.jump(east)
	sim.check_gates()
	check(sim.goal_reached() and sim.victory_ticks==2,"Narvek countdown resumes on return")
	game.erase()

	# Compare the two possible outcomes at the start, middle and end.
	for elapsed in [0,1,50,51,100,101]:
		sim=Sim.new(57)
		for u in sim.units.duplicate():
			if u.objective: sim.resolve_effect(u,lethal,0); sim.settle_units()
		for i in elapsed: sim.check_gates()
		sim.resolve_effect(sim.mother,lethal,2); sim.settle_units()
		sim.tick((floori((103-elapsed)/2.0)-1)*Sim.STEP_DT)
		check(sim.finale_pending and not sim.campaign_won,"Narvek loss pending %d"%elapsed)
		sim.tick(Sim.STEP_DT)
		check(not sim.finale_pending and sim.finished and sim.campaign_won==(elapsed%2==0),"Narvek loss outcome %d"%elapsed)

func test_campaign_losses():
	test_narvek_countdown()
	var switcher:=Sim.new(31).spawn(35,2,Vector2.ZERO,"Switcher")
	var normal_title:=switcher.title
	for tag in [-1,-2,-3,-4]:
		switcher.campaign_tag=tag
		var title:=preload("res://scripts/hud/selection_card.gd").display_title(switcher)
		check(title==("ALIEN SHIP" if tag in [-2,-3] else normal_title),"CD selection title tag %d"%tag)
	var disable:=PackedInt32Array([0,0,0,0,0,0,200,0])
	var lethal:=PackedInt32Array([200,0,0,0,0,0,0,0])
	for number in [13,23,30,31,32,34,35,53,57]:
		var sim:=Sim.new(number)
		var total:=sim.resources.size()
		var modules:=sim.units.filter(func(u): return u.objective)
		var valid:=true
		var fx=sim.battle.fx.destruction
		for i in modules.size():
			var u:Sim.Unit=modules[i]
			sim.resolve_effect(u,disable if i%2==0 else lethal,0); sim.settle_units()
			valid=valid and not u.alive and u.owner==3 and u not in sim.units
			valid=valid and fx.blasts.size()==4 and fx.fragments.size()==12
			valid=valid and sim.resources.size()==total and sim.goal_reached()==(i==modules.size()-1)
			sim.check_gates()
			valid=valid and (number in sim.completed)==sim.goal_reached()
			var ticks:int=fx.remaining_ticks()
			for tick in ticks-1: fx.advance()
			valid=valid and fx.active()
			fx.advance()
			valid=valid and not fx.active()
		check(valid,"separate module blasts, no drops, final objective %d"%number)
		if number==57:
			check(sim.victory_ticks==1 and sim.reward_at<0 and sim.units.any(func(u): return u.owner==3 and u.kind==35),"Narvek falls with surviving Switchers")
			for i in 100: sim.check_gates()
			check(not sim.campaign_won,"solo finale waits through check 101")
			sim.tick(1.0)
			var stop:=sim.time
			sim.tick(1.0)
			check(sim.campaign_won and sim.finished and sim.victory_ticks==102 and sim.time==stop,"one campaign victory at check 102")

	var field:=Sim.new(42)
	var prototype:=field.units.filter(func(u): return u.objective).front() as Sim.Unit
	var count:=field.resources.size()
	var controller:=field.spawn(69,0,prototype.pos+Vector2(-180,80),"Controller")
	prototype.hp[3]=3
	field.battle.launch_station_charge(controller,prototype.pos)
	for i in 100: field.battle.fly_repairs(); field.battle.land()
	check(prototype.alive and prototype.owner==0 and prototype.hp[3]==prototype.maximum[3] and field.goal_reached(),"capture Mass Driver prototype")
	check(field.resources.size()==count and not field.battle.fx.destruction.active() and field.campaign_stats[2]==0,"capture creates no wreck")
	field.resources.clear()
	field.commands.destroy(prototype); field.settle_units()
	var loot:={}
	for item in field.resources.values(): loot[item.code]=item.quantity
	check(loot=={106:2,102:1},"tag -4 retains ordinary Nomad salvage after capture")
	for kind in [7,18,29,40,50,51,52,53,54,55,57]:
		var unit:=field.spawn(kind,2,Vector2(360,360),"")
		field.resolve_effect(unit,disable,0); field.settle_units()
		var capture:bool=kind in [50,51,52,53,54]
		check(unit.alive==capture and (unit.owner==0)==capture,"Control rule %d"%kind)

	for number in [32,48]:
		var game:=Campaign.new()
		var model:=Sim.new(number)
		var state:=Campaign.field_state(model)
		game.checkpoint={"sector":number,"entry":Vector2i(-1,-1),"seed":0,"fields":{number:state},
			"completed":[],"player":{}}
		for legacy in [false,true]:
			if legacy:
				for unit in state.units: unit.erase("campaign_tag")
			var restored:=game.restore()
			var initial:=restored.resources.size()
			var special:=restored.units.filter(func(u): return u.alien)
			var expected:=3 if number==32 else 38
			check(special.size()==expected,"restore tags %d legacy %s"%[number,legacy])
			for unit in special:
				restored.resolve_effect(unit,disable,0); restored.settle_units()
			check(restored.goal_reached() and restored.resources.size()==initial,"restored aliens resist capture and give no drops")

	for tech in [0,15]:
		var minefield:=Sim.new(66)
		var mine:=minefield.units.filter(func(u): return u.kind==21 and u.objective).front() as Sim.Unit
		var other:=minefield.spawn(33,0,mine.pos+Vector2(24,0),"")
		minefield.units.assign([minefield.mother,mine,other])
		mine.hp[2]=tech
		var hp:=other.hp[0]
		var before:=minefield.resources.size()
		minefield.resolve_effect(mine,lethal,0); minefield.settle_units()
		minefield.battle.fly(); minefield.battle.land()
		check((other.hp[0]<hp)==(tech>0) and minefield.resources.size()==before,"alien Bomb Droid secondary blast Tech %d"%tech)
