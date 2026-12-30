extends RefCounted

# CD 0x1AAA0. Each computer has its own program counter and production
# meter. Only the counters are mutable, so saves need no copies of CAMP.
const Kind=preload("kind.gd")
const Sim=preload("res://scripts/mission.gd")
const Fx=preload("fx.gd")
# CD 0x7F26, in registration order. Equal distances keep the earlier slot.
const OBJECTIVES:=[Kind.COMPUTRON_BASE,Kind.NOMAD_BASE,Kind.TRIUM_BASE,Kind.TERRAN_BASE,Kind.DROID_FACTORY,
	Kind.DROID_BUILDER,Kind.DROIDIUM,Kind.DROID_HQ,Kind.FOLDSPACER,Kind.TORPEDO_BASE,Kind.REPAIR_MATRIX,
	Kind.STATCON,Kind.MOTHERSHIP]
var sides:Dictionary={}

func _init(plans:Array):
	for plan in plans:
		sides[int(plan.owner)]={"pc":0,"charge":int(plan.charge),"ticks":0,"delays":{}}

func step(sim:Sim):
	for plan in sim.data.enemy_plans:
		var owner:=int(plan.owner)
		var side:Dictionary=sides[owner]
		var buildings:Dictionary={}
		for u in sim.units:
			# 0x1BF9F finds the first academy, other sites keep the latest one.
			if u.owner==owner and u.alive and u.kind>=Kind.SCHOOL and not (u.kind in Kind.SCHOOLS and buildings.has(u.kind)):
				buildings[u.kind]=u
		if side.charge<Sim.CAPACITY:
			var period:=37
			for kind in range(Kind.BASE,Kind.BASE+Kind.RACES):
				if buildings.has(kind): period-=4
			side.ticks+=1
			if side.ticks>=period:
				side.ticks=0
				side.charge+=1
		for u in sim.units:
			if u.owner!=owner or u.campaign_tag<=0 or not u.alive or u.step_size<=0: continue
			if u.refresh_order or sim.rng.randi()%300==0:
				direct(sim,u,buildings)
			if u.academy_target: advance_to_academy(sim,u)
		execute(sim,owner,buildings,side,plan.orders[side.pc])

# 0xD958..0xDAB7. The CD clock wraps from 60001 to 10 (0x21E24).
func seek_resource(sim:Sim,flagship:Sim.Unit,draw:int):
	if draw%200!=0: return
	var tick:=roundi(sim.time*Sim.STEP_HZ)
	if tick>60001: tick=10+(tick-10)%59992
	if tick<=5000 or tick>=55000: return
	var nearest:=Vector2.INF
	var best:=10000.0
	for point:Vector2 in sim.resources:
		# A pickup is stored by its centre in Godot, by its lower left on CD.
		var pickup:=point+Vector2(-11,11)
		var delta:=(pickup-flagship.home).abs()
		var distance:=maxf(delta.x,delta.y)
		if distance>0 and distance<=best:
			best=distance
			nearest=pickup
	if nearest==Vector2.INF: return
	var cell:=Vector2i((nearest-sim.nav.offset)/Sim.CELL)
	flagship.computer_pilot=true
	sim.movement.pursue(flagship,Vector2(cell)*Sim.CELL+sim.nav.offset)

# CD 0xDAB7: a ready computer flagship tries one site by the first
# player hull in range. The six successful builds are a lifetime limit.
func defend(sim:Sim,flagship:Sim.Unit):
	# 0xD958 compares the navigation goal with the ship's own cell.
	if not flagship.moving and flagship.destination==flagship.pos:
		seek_resource(sim,flagship,sim.rng.randi())
	if flagship.readiness<Sim.State.READY or flagship.towers_built>=6: return
	var origin:=anchor(flagship)
	for v in sim.units:
		if v.owner!=0 or not v.alive or v.kind==Kind.PACK: continue
		var delta:=(anchor(v)-origin).abs()
		var distance:=maxf(delta.x,delta.y)
		if distance==0 or distance>=300: continue
		var cell:=Vector2i((anchor(v)/Sim.CELL).floor())
		cell+=Vector2i(sim.rng.randi()%5,sim.rng.randi()%5)
		build_tower(sim,flagship,cell,sim.rng.randi()%4)
		break

func build_tower(sim:Sim,flagship:Sim.Unit,cell:Vector2i,race:int):
	var point:=sim.nav.get_point_position(cell) if sim.nav.is_in_boundsv(cell) else Vector2.INF
	if point==Vector2.INF or sim.nav.is_point_solid(cell): return
	if sim.occupied(Rect2(point-Sim.SHIP/2,Sim.SHIP)): return
	var tower:=sim.construction.produce(Kind.TURRET+race,flagship.owner,point,Sim.Research.PANEL[Kind.SCHOOL+race][9])
	sim.movement.update_routes(tower)
	flagship.towers_built+=1
	flagship.readiness=-250
	# 0xDBE4 spends the shared meter without an affordability check.
	if sides.has(flagship.owner): spend(sim,sides[flagship.owner],race*16+9)

func execute(sim:Sim,owner:int,buildings:Dictionary,side:Dictionary,row:Array):
	var op:=int(row[0])
	var race:=int(row[1])
	var x:=int(row[2])
	var y:=int(row[3])
	var group:=int(row[4])
	match op:
		-1:
			side.pc=x
			return
		16:
			var left:=int(side.delays.get(side.pc,x))-1
			side.delays[side.pc]=left if left!=0 else y
			if left!=0: return
		17,18:
			for u in sim.units:
				if u.owner!=owner or u.campaign_tag!=(x if op==17 else race): continue
				u.campaign_tag=y if op==17 else group
				if op==18: u.rally=Vector2i(x,y)
				u.refresh_order=true
		15:
			var station:Sim.Unit=buildings.get(Kind.STATION+race)
			if station:
				if side.charge<Sim.CAPACITY: return
				var target:=station_target(sim,station)
				if target:
					sim.battle.launch_station_charge(station,aim_point(target))
					sim.sound.emit(Fx.ABILITY[race],Vector2.INF)
					spend(sim,side,race*16+op)
		1,2,3,4,5,6,7,12,13:
			var factory:Sim.Unit=buildings.get((Kind.FACTORY if op>=12 else Kind.BASE)+race)
			if factory:
				var id:=race*16+op
				var kind:=Sim.Research.kind_for(id)
				var sprite:Array=sim.data.sprites[str(kind)]
				var point:=sim.construction.factory_exit(factory,Vector2(sprite[1],sprite[2]))
				# CD tests the exit before affordability. Missing/blocked
				# factories lose this command, a charging one retries.
				if point!=Vector2.INF:
					if side.charge<Sim.CAPACITY: return
					var ship:=sim.construction.produce(kind,owner,point,Sim.Research.PANEL[Kind.SCHOOL+race][op])
					ship.campaign_tag=group
					ship.rally=Vector2i(x,y)
					ship.refresh_order=true
					spend(sim,side,id)
		_:
			assert(false,"Unknown CAMP command %d"%op)
	side.pc+=1

func spend(sim:Sim,side:Dictionary,id:int):
	# CD 0x16B26 replenishes the computer's five materials each tick.
	side.charge=maxi(0,side.charge-int(sim.data.costs[id][5]))

# DOS measures strategic distances from the lower-left hull anchor.
static func anchor(u:Sim.Unit) -> Vector2:
	return u.hull_anchor()

static func aim_point(u:Sim.Unit) -> Vector2:
	# 0x1BDF5, 0x1220C and 0x12254. The 46px round's own anchor
	# correction cancels when converting it back to a Godot centre.
	return u.aim_anchor()

# The living player flagship is always registered, and the campaign stops
# when it dies. Ordinary ships are therefore never raid objectives.
func nearest_objective(sim:Sim,u:Sim.Unit) -> Sim.Unit:
	var best:Sim.Unit
	var distance:=INF
	var registered:Dictionary={}
	for v in sim.units:
		if v.owner==0 and v.alive and v.kind in OBJECTIVES: registered[v.kind]=v
	var origin:=anchor(u)
	for kind in OBJECTIVES:
		if not registered.has(kind): continue
		var v:Sim.Unit=registered[kind]
		var delta:=(origin-anchor(v)).abs()
		var d:=maxf(delta.x,delta.y)
		if d<distance:
			distance=d
			best=v
	return best

func station_target(sim:Sim,station:Sim.Unit) -> Sim.Unit:
	# 0x1BB8E: sometimes try priority ships before sampling the fleet.
	if sim.rng.randi()%2==0:
		for v in sim.units:
			if v.owner==0 and v.alive and v.kind in [Kind.EVASER,Kind.INFILTRATOR,Kind.INFIL_CARRIER] and sim.rng.randi()%3==0: return v
	for v in sim.units:
		if v.owner==0 and v.alive and sim.rng.randi()%12==0: return v
	return nearest_objective(sim,station)

func direct(sim:Sim,u:Sim.Unit,buildings:Dictionary):
	# Groups 1 and 2 train first. 1 rallies, 2 and 3 raid the player.
	var target:Sim.Unit
	var school:=Kind.SCHOOL+u.race
	if u.campaign_tag in [1,2] and u.can_study(school):
		target=buildings.get(school)
	if not target and u.campaign_tag in [2,3]:
		target=nearest_objective(sim,u)
	# 0x1AAF9 names the target for any ship, armed or not,
	# even mid-step. Other orders keep the reserved cell and retry on
	# arrival instead of losing the 1/300 refresh.
	var raid:=target!=null and target.owner!=u.owner
	u.refresh_order=u.moving and not raid
	if u.refresh_order: return
	u.computer_pilot=true
	var academy:=target if target and target.kind==school and u.frame.size==Sim.SHIP else null
	if u.academy_target!=academy:
		u.academy_target=academy
		u.academy_goal=Vector2i(-1,-1)
		u.waiting=0
	var point:=Vector2(u.rally)*Sim.CELL+Vector2(u.frame.size.x/2,23-u.frame.size.y/2)
	# 0x1AB58 cancels both targets on rally. An attack changes only
	# the pursuit pointer, so a gun can finish engaging a nearby ship.
	if academy:
		sim.battle.clear_pursuit(u)
		return
	if raid:
		# Only the pursuit changes here. The refresh in Combat.chase sets the goal.
		sim.battle.set_pursuit(u,target,u.goal_cell)
		return
	if target:
		point=target.pos
		sim.battle.clear_pursuit(u)
	else:
		sim.battle.clear_targets(u)
	sim.movement.pursue(u,point)

# CD distinguishes selecting an academy (0x1AAA0) from updating the
# navigation goal (0xAE72). Repeating the order does not restart the trip.
func advance_to_academy(sim:Sim,u:Sim.Unit):
	var school:=u.academy_target
	if not school.alive or school.owner!=u.owner:
		u.academy_target=null
		u.refresh_order=true
		return
	if sim.battle.pursuit.has(u): return
	var base:=Vector2i((school.hull_anchor()/Sim.CELL).floor())
	var delta:=(u.academy_goal-base).abs()
	if u.moving and maxi(delta.x,delta.y)<2: return
	if sim.rng.randi()%30==0 and maxi(delta.x,delta.y)>=2:
		u.academy_goal=base
		# 0xAE72 updates the goal even in transit. 0xB07A defers
		# planning until the reserved step has finished. The goal is the
		# ship's own from now on, a search may drop the academy at any time.
		sim.movement.head_for(u,sim.nav.get_point_position(base))
	if u.academy_goal.x<0: return
	var anchor:=sim.cell_at(u.committed_pos)
	if Rect2i(anchor+Vector2i.UP,Vector2i(2,2)).has_point(u.academy_goal):
		u.academy_goal=anchor
		u.stop_after_step()
		return
	if not u.moving and not u.nav_goal.is_finite(): sim.movement.pursue(u,sim.nav.get_point_position(u.academy_goal))
