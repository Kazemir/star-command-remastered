extends "component.gd"

func seed_deposits():
	# BASIC marker 107 spawns a destructible type 44 object (CD 0x2899A).
	sim.data.sprites[str(Sim.PACK)]=[0,46,46]
	for r in sim.data.resources:
		seed_marker(r)

func seed_marker(r:Array):
	var pos:=Vector2(r[0],r[1])*Sim.CELL
	var code:=int(r[2])
	if code==107:
		sim.spawn(Sim.PACK,-1,pos+sim.nav.offset,"Скопление солинита")
		return
	# Both CAMP and saved fields use 0x286A5. Recreate the offset and size.
	var jitter:=Vector2(sim.mineral_rng.randi_range(-6,5),sim.mineral_rng.randi_range(-6,5))
	var point:=pos+Vector2(11,13)+jitter
	if code==101:
		add_deposit(point,106,2,sim.mineral_rng.randi_range(0,15))
		return
	var quantity:=3 if code==106 else sim.mineral_rng.randi_range(1,3)
	add_deposit(point,code,quantity,sim.mineral_rng.randi_range(0,7))

# CD 0x29DF9 divides the lower-left effect anchor by 24, truncating
# toward zero. A later effect replaces the marker in the same cell.
func save_marker(cells:Dictionary,point:Vector2,item:Sim.Deposit):
	var cell:=Vector2i((point+Vector2(-11,11))/Sim.CELL)
	if not Rect2i(Vector2i.ZERO,Sim.GRID).has_point(cell): return
	cells[cell]=101 if item.code==106 and not item.fragment else item.code

func sector_markers() -> Array:
	var cells:={}
	for point in sim.resources:
		save_marker(cells,point,sim.resources[point])
	for u in sim.units:
		for craft in u.shuttles:
			if craft.cargo:
				# 0x1F569 follows the shuttle, including the pickup offset.
				save_marker(cells,craft.pos+craft.cargo_offset,craft.cargo)
	# Intact packs overwrite loose deposits on CD and are saved as units here.
	for u in sim.units:
		if u.kind==Sim.PACK: cells.erase(sim.cell_at(u.pos))
	var keys:=cells.keys()
	keys.sort_custom(func(a,b): return a.y<b.y or (a.y==b.y and a.x<b.x))
	var markers:=[]
	for cell in keys: markers.append([cell.x,cell.y,cells[cell]])
	return markers

func pickup_in_flight(point:Vector2) -> bool:
	for u in sim.units:
		if u.kind!=6: continue
		for craft in u.shuttles:
			if craft.sample==point: return true
	return false

func free_pickup(point:Vector2) -> Vector2:
	while sim.resources.has(point) or pickup_in_flight(point):
		point.x+=1
	return point

func drop_item(point:Vector2,code:int,quantity:int):
	add_deposit(free_pickup(point),code,quantity,0)

func add_deposit(point:Vector2,code:int,quantity:int,phase:int):
	var entry:=Sim.Deposit.new()
	entry.code=code
	entry.quantity=quantity
	entry.period=1 if entry.fragment else sim.mineral_rng.randi_range(1,2)
	# CD 0x1FC9E and 0x1FB82 advance on global ticks divisible by the period.
	entry.phase=phase-floori(roundi(sim.time*Sim.STEP_HZ)/float(entry.period))
	sim.resources[point]=entry

func resource_frame(entry:Sim.Deposit) -> int:
	var tick:=roundi(sim.time*Sim.STEP_HZ)
	var frame:=entry.phase+floori(float(tick)/entry.period)
	return posmod(frame,8 if entry.code in [104,105] else 16)

# CD 0x14551 dispatches by hull class, independently of who destroyed it.
func drop_salvage(u:Sim.Unit):
	# 0x14559, 0x14E61, 0x1525E skip pickups only. Explosions still run.
	if u.alien: return
	if u.is_flagship:
		for code in [106,105,102,103,104]:
			for i in 5:
				var offset:=Vector2(sim.rng.randi_range(-40,39),sim.rng.randi_range(-40,39))
				drop_item(u.pos+offset,code,2 if code==106 else 3)
		return
	if u.kind<44 and u.kind%11 in [8,9,10]: return
	var race:=(u.kind-50)%4 if u.kind>=50 else floori(u.kind/11.0)
	drop_item(u.pos,106,2)
	var spread:=Vector2(sim.rng.randi_range(-12,12),sim.rng.randi_range(-12,12))
	var boosted:bool=u.owner>1 and Sim.SALVAGE_SECTORS[race] in sim.completed
	drop_item(u.pos+spread,Sim.MATERIALS[1+race],3 if boosted else 1)

func scatter(origin:Vector2):
	# 0x1449A..0x1453D creates 15 immediately available type-117 pickups.
	for i in 15:
		var offset:=Vector2(sim.mineral_rng.randi_range(-100,99),sim.mineral_rng.randi_range(-100,99))
		add_deposit(free_pickup(origin+offset),106,3,sim.mineral_rng.randi_range(0,15))

# CD 0x89BF: production and the shuttle share a single target (+0xB4).
# Each simulation tick moves the current frame (+0xAC) one step toward it.
func advance_bay(base:Sim.Unit=null):
	if not base: base=sim.mother
	base.bay_frame+=signi(base.bay_goal-base.bay_frame)
	if base.bay_frame==base.bay_goal: base.bay_goal=0

func mine():
	harvest(sim.mother)
	if sim.sector_id:
		for u in sim.units:
			if u.kind==6 and u.owner>1 and u.alive: harvest(u)

func harvest(base:Sim.Unit):
	advance_bay(base)
	# CD 0xDBF0..0xDEB7 shares one readiness check between shuttle and missiles.
	var armed:=base==sim.mother and sim.mother.armed_flagship and sim.mother.readiness>=Sim.State.READY
	try_launch(base)
	if armed: sim.battle.fire_flagship(sim.mother)
	if base==sim.mother and sim.mother.readiness<Sim.State.READY: sim.mother.recharge(sim.rng.randi())
	var active:Array[Sim.Shuttle]=[]
	for craft in base.shuttles:
		if craft.cargo:
			var distance:=anchor_distance(craft.pos,base)
			if distance>0 and distance<50: base.bay_goal=Sim.BAY_FULL
			if sim.battle.guide_to(craft,base.pos,sim.mineral_rng):
				base.bay_goal=Sim.BAY_FULL
				# CD 0x15C1F credits the size variant on delivery.
				# 0x16B26 replaces the computer's five balances with 50
				# each tick. Delivery never adds production charge.
				if base==sim.mother:
					sim.stock[craft.cargo.code]+=craft.cargo.quantity
					sim.sound.emit(4)
				continue
		elif sim.battle.guide_to(craft,craft.sample,sim.mineral_rng):
			collect_nearby(craft)
			if not craft.cargo: continue
		active.append(craft)
	base.shuttles=active

# CD 0xC953 compares lower-left anchors of 46x46 and 23x23 sprites.
func anchor_distance(point:Vector2,base:Sim.Unit=null) -> float:
	if not base: base=sim.mother
	var delta:=(point-base.pos+Vector2(12,-12)).abs()
	return maxf(delta.x,delta.y)

# CD 0xDBF0..0xDD45 rescans while opening and charges only at frame 7.
func try_launch(base:Sim.Unit=null):
	if not base: base=sim.mother
	if base.readiness<Sim.State.READY: return
	var best:=float(base.stats[10])
	var sample:=Vector2.INF
	for p:Vector2 in sim.resources:
		var distance:=anchor_distance(p,base)
		if distance>=base.stats[10]: continue
		# Each eligible item requests 7. Only a new nearest item clears it.
		base.bay_goal=Sim.BAY_LAUNCH
		if distance<=best:
			if base.bay_frame==Sim.BAY_LAUNCH: base.bay_goal=0
			best=distance
			sample=p
	if sample==Vector2.INF:
		if base.bay_goal==Sim.BAY_LAUNCH: base.bay_goal=0
		return
	if base.bay_frame!=Sim.BAY_LAUNCH or not base.spend_charge(): return
	var shuttle:=Sim.Shuttle.new()
	shuttle.sample=sample
	shuttle.pos=base.pos
	shuttle.speed=1
	shuttle.primary=posmod(roundi(base.heading*8/PI),16)
	shuttle.secondary=(shuttle.primary+4)%16
	base.shuttles.append(shuttle)

# CD 0x15982 searches the list again at the actual point of arrival.
func collect_nearby(shuttle:Sim.Shuttle):
	for point:Vector2 in sim.resources:
		var delta:=(point-shuttle.pos).abs()
		if maxf(delta.x,delta.y)>=20 or delta==Vector2.ZERO: continue
		shuttle.sample=point
		shuttle.cargo=sim.resources[point]
		sim.resources.erase(point)
		shuttle.cargo_offset=point-shuttle.pos
		shuttle.secondary=(shuttle.primary+8)%16
		shuttle.locked=false
		return
