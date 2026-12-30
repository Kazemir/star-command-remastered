extends RefCounted

const Kind=preload("kind.gd")
const Sim=preload("mission.gd")
const Shots=preload("combat/shots.gd")
const Shot=Shots.Shot
const Fighter=Shots.Fighter
const Effects=preload("combat/effects.gd")
const Hangar=preload("combat/hangar.gd")
const Fx=preload("fx.gd")
const PURSUERS:=[Kind.XPLR,Kind.REFLEX_WEAPON,Kind.TECH_DISRUPTOR,Kind.EMP_LAUNCHER,Kind.PENETRATOR,
	Kind.DISRUPTOR_CARRIER,Kind.COMDROID,Kind.SCRAMBLER,Kind.SCOUT,Kind.SPREADFIRE,Kind.RIFLEMAN,Kind.NOM_CARRIER,
	Kind.BATTLEMECH,Kind.BOMB_DROID,Kind.TRI_SCOUT,Kind.HARASSER,Kind.CLOAKER,Kind.OBLITERATOR,Kind.DEVASTATOR,
	Kind.OBLITERATI,Kind.OCULOID,Kind.EVASER,Kind.EXPLORER,Kind.NUKER,Kind.ROC4,Kind.INFILTRATOR,
	Kind.INFIL_CARRIER,Kind.M160,Kind.SPECIAL_OPS]
# Effects by their CD number, see fx.gd.
const FIXED:={Kind.REFLEX_WEAPON:2,Kind.TECH_DISRUPTOR:3,Kind.EMP_LAUNCHER:4,Kind.PENETRATOR:5,Kind.SCRAMBLER:8,
	Kind.SPREADFIRE:16,Kind.RIFLEMAN:17,Kind.BOMB_DROID:20,Kind.HARASSER:25,Kind.CLOAKER:26,Kind.OBLITERATOR:27,
	Kind.DEVASTATOR:28,Kind.EVASER:31,Kind.NUKER:38,Kind.INFILTRATOR:40,Kind.SPECIAL_OPS:44,
	Kind.MASS_DRIVER:21,Kind.OBLITEROID:32,Kind.FOLDSPACER:11}
const GUIDED:={Kind.XPLR:0,Kind.COMDROID:7,Kind.SCOUT:13,Kind.BATTLEMECH:19,Kind.TRI_SCOUT:23,Kind.OCULOID:30,
	Kind.EXPLORER:35,Kind.ROC4:39,Kind.M160:43,Kind.TECHPOST:9,Kind.MISSILE_BASE:45}
const REPAIR_SOUND:={Kind.SHIELD_DOC:1,Kind.ENGINE_REPAIR:14,Kind.RE_MASTER:24,Kind.TECH_REPAIR:36}
# Homing rounds that leave along the hull without waiting for it to turn
# (0xDEE7, 0xEAA2, 0xF911, 0x104E8).
const UNALIGNED:=[Kind.COMDROID,Kind.BATTLEMECH,Kind.OCULOID,Kind.M160]
# 0x16833 maps missile IDs to MISC.HRM effects, independently of the shooter.
const IMPACT:={0:10,1:0,2:1,3:2,4:27,5:3,6:10,7:7,8:8,9:8,10:10,11:13,12:14,13:15,14:16,15:26,16:10,17:20,18:28,19:21,20:22,21:4,22:5,23:6,
	24:10,25:11,26:12,27:17,28:18,29:19,30:23,31:24,32:25,34:2,35:8,36:16,37:21,38:42,
	114:84,115:85,116:86,117:87}

static var missile_stats:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/missile_stats.json"))
var repairs:Array[Shot]=[]
var model_ref:WeakRef
var sim:Sim:
	get: return model_ref.get_ref()
# Idle turns should not perturb the seeded combat rolls.
var idle_rng:=RandomNumberGenerator.new()
var order_rng:=RandomNumberGenerator.new()
var shots:Array[Shot]=[]
var fx:=Effects.new()
var hangar:Hangar
var targets:Dictionary={}
# Separate pointers in DOS: current firing target and destination (+4).
var pursuit:Dictionary={}
var contacts:=0

func _init(model:Sim):
	model_ref=weakref(model)
	hangar=Hangar.new(self)

# CD 0x12114, indexed by hull category.
static func radius(v:Sim.Unit) -> int:
	if v.frame.size.x==23: return 9
	if v.kind in Sim.PADS and v.kind!=Kind.OMNI_FIGHTER: return 37
	if v.frame.size.x==144: return 60
	if v.frame.size.x==92: return 45
	if v.frame.size.y==92: return 33
	return 21

static func scan_distance(u:Sim.Unit,v:Sim.Unit) -> float:
	# 0x1216C/0x121B8 use (+12,-42) from the bottom left for class 6.
	var center:=v.pos+Vector2(-11,4) if v.frame.size==Vector2(46,92) else v.pos
	var diff:=(u.pos-center).abs()
	return maxf(diff.x,diff.y)

func in_range(u:Sim.Unit,v:Sim.Unit) -> bool:
	return can_target(u,v) and scan_distance(u,v)<u.stats[10]+radius(v)

# CD 0xFD15 reuses the Switcher slot for an armed campaign ship.
func armed_switcher(u:Sim.Unit) -> bool:
	return sim.sector_id!=0 and u.owner==3 and u.kind==Kind.SWITCHER

func can_pursue(u:Sim.Unit) -> bool:
	return u.kind in PURSUERS or armed_switcher(u)

func can_auto_pursue(u:Sim.Unit) -> bool:
	return u.owner!=0 and can_pursue(u) and u.step_size>0

func can_target(u:Sim.Unit,v:Sim.Unit) -> bool:
	# BASIC has two computer factions and a usable neutral exit portal.
	if u.kind in Sim.REPAIRS and sim.sector_id and u.owner>1:
		return v.alive and v!=u and v.owner>1
	if u.kind in Sim.REPAIRS or (u.kind==Kind.SWITCHER and not armed_switcher(u)): return v.alive and v!=u and u.owner==v.owner
	if v.kind==Kind.TARGET and u.owner==v.owner: return v.alive and u.mobile and not u.is_flagship
	if v.kind==Kind.PACK: return v.alive and u.kind in Kind.SCOUTS
	if sim.sector_id:
		# CD 0x1CC68 and 0x1D213 compare ship classes in campaign mode.
		var droid:=u.is_droid
		if v.kind==Kind.EVASER and u.is_ship and not droid and u.kind not in Sim.PADS: return false
		if v.kind==Kind.SCRAMBLER and u.is_turret: return false
	else:
		if v.kind==Kind.EVASER and u.is_ship: return false
		if v.kind==Kind.SCRAMBLER and (u.is_building or u.frame.size.x==23): return false
	return v.alive and (sim.sector_id!=0 or v.kind!=Kind.TELEPORTAL or v.owner==0) and (u.owner==0)!=(v.owner==0)

func hostile(u:Sim.Unit,v:Sim.Unit) -> bool:
	return v!=null and v in sim.units and can_target(u,v)

# A fresh automatic lock has no planned cell yet. An explicit order
# already knows its destination. Neither operation changes the gun lock.
func set_pursuit(u:Sim.Unit,v:Sim.Unit,goal:=Sim.NO_CELL):
	pursuit[u]=v
	u.goal_cell=goal

func clear_pursuit(u:Sim.Unit):
	pursuit.erase(u)
	u.goal_cell=Sim.NO_CELL

func clear_targets(u:Sim.Unit):
	targets.erase(u)
	clear_pursuit(u)

func forget(u:Sim.Unit):
	u.close_attack=false
	u.pending_aim=false
	u.attack_delay=0
	# CD +0x215/+0x219 belong to the weapon, independent of orders.
	if not u.alive:
		u.heat=0
		u.cooling=false
	clear_targets(u)
	u.rescan=false

# CD 0x18220: a Shift move ends the pursuit but keeps the gun on its target.
func disengage(u:Sim.Unit):
	u.close_attack=false
	clear_pursuit(u)

# CD 0x1575D clears both references before the next weapon pass.
# A stale target would bypass the one-in-ten search gate at 0xCE86.
func remove_target(v:Sim.Unit):
	# Death (0x15800) clears both links. Capture (0x16354) only clears tracking.
	for pool in [shots,repairs]:
		for s:Shot in pool:
			if s.target==v: s.target=null
			if not v.alive and s.source==v: s.source=null
	for f in hangar.fighters:
		if f.target==v: f.target=null
	for u in targets.keys():
		if targets[u]==v:
			targets.erase(u)
			u.pending_aim=false
	for u in pursuit.keys():
		if pursuit[u]!=v: continue
		clear_pursuit(u)
		u.close_attack=false
		u.stop_after_step()

func focus(u:Sim.Unit,v:Sim.Unit,close_attack:=false):
	forget(u)
	u.close_attack=close_attack
	# CD 0x174B3 sets 2..16 ticks per attacker.
	if not close_attack and not in_range(u,v):
		u.attack_delay=2+order_rng.randi()%15
	set_pursuit(u,v,sim.cell_at(v.pos))
	u.rescan=true

# 0xCBF0 tests the lower-left anchors before forcing an immediate scan.
# A regular scan can still acquire the target by centre distance (0x1C1FA).
func preferred_in_range(u:Sim.Unit,v:Sim.Unit) -> bool:
	if not in_range(u,v): return false
	if not v.is_building or v.frame.size==Sim.SHIP: return true
	var delta:=(u.hull_anchor()-v.hull_anchor()).abs()
	return maxf(delta.x,delta.y)<u.stats[10]+radius(v)

func take_rescan(u:Sim.Unit) -> bool:
	var requested:=u.rescan
	u.rescan=false
	return requested

func acquire(u:Sim.Unit) -> Sim.Unit:
	var preferred:Sim.Unit=pursuit.get(u)
	if u.owner==0 and hostile(u,preferred) and preferred_in_range(u,preferred):
		targets[u]=preferred
		return preferred
	var current:Sim.Unit=targets.get(u)
	if hostile(u,current) and in_range(u,current):
		# 0x1C28C restores pursuit of a valid gun target even during reload.
		if can_auto_pursue(u) and preferred!=current:
			set_pursuit(u,current)
		return current
	targets.erase(u)
	if u.owner!=0 and u.readiness<Sim.State.READY: return null
	return scan_contacts(u,preferred)

# One pass in registration order. A contact outside weapon range may
# become a movement target, but only an in-range target reaches the gun.
func scan_contacts(u:Sim.Unit,preferred:Sim.Unit) -> Sim.Unit:
	var may_chase:=can_auto_pursue(u)
	var best:Sim.Unit
	var chase:Sim.Unit
	var distance:=INF
	# Explicit targets were handled above. Repair and unarmed Switchers
	# can choose allies, ordinary weapons only scan the opposing side.
	var offensive:=u.kind not in Sim.REPAIRS and (u.kind!=Kind.SWITCHER or armed_switcher(u))
	var player:=u.owner==0
	for v in sim.units:
		if offensive and player==(v.owner==0): continue
		# CD 0x1CADD: solinite needs an explicit target, never a scan.
		if v.kind==Kind.PACK or (v.kind==Kind.TARGET and v.owner==u.owner) or not can_target(u,v): continue
		var d:=scan_distance(u,v)
		if d<u.stats[10]+radius(v):
			# Player scan keeps the last match. Computer ties keep the first.
			if u.owner==0 or not best or v.hp[0]<best.hp[0]: best=v
		elif may_chase:
			# 0x1D2D9 skips pursuit, but the shorter scan at 0x1D572 still fires.
			if sim.sector_id and v.kind==Kind.SCRAMBLER and u.is_droid: continue
			if d<u.stats[10]+radius(v)+400 and d<distance:
				distance=d
				chase=v
	if best: targets[u]=best
	if may_chase:
		# CD keeps the academy in the same pointer, the search overwrites it.
		if sim.sector_id: u.academy_target=null
		var next:=best if best else chase
		if next!=preferred:
			if next: set_pursuit(u,next)
			else:
				clear_pursuit(u)
				# 0x1D5DA clears the pointer. The ship keeps its current course.
				if not sim.sector_id:
					u.stop_after_step()
	return best

# +4 can reference a friendly captor independently of the weapon lock.
# Solinite and Target are explicit attack orders even on the same side.
func follows_captor(u:Sim.Unit,v:Sim.Unit) -> bool:
	return v!=null and u.owner==v.owner and v.kind not in [Kind.PACK,Kind.TARGET]

func refresh_capture(u:Sim.Unit):
	var v:Sim.Unit=pursuit.get(u)
	if not follows_captor(u,v): return
	# CD 0xAE6D checks this before movement and the automatic weapon scan.
	# The destination is the lower-left tile, including for a 4x4 StatCon.
	var anchor:=v.committed_pos+Vector2(-1,1)*(v.frame.size-Sim.SHIP)/2
	var cell:=sim.cell_at(anchor)
	var goal:Vector2i=u.goal_cell if u.goal_cell!=Sim.NO_CELL else sim.cell_at(u.committed_pos)
	var delta:Vector2i=(cell-goal).abs()
	if maxi(delta.x,delta.y)>=2 and order_rng.randi()%30==0:
		u.goal_cell=cell
		sim.movement.head_for(u,sim.movement.anchor_point(u,v),u.attack_delay)

# 0xB0BE: a ship starts no new step while its gun target is the one it follows.
# Armed ships already stop on the lock, so only repair ships need the check.
func holds(u:Sim.Unit) -> bool:
	return u.kind in Sim.REPAIRS and not u.moving and targets.has(u) and pursuit.get(u)==targets[u]

func follow(u:Sim.Unit):
	var v:Sim.Unit=pursuit.get(u)
	if not v or follows_captor(u,v) or (not can_pursue(u) and not u.armed_flagship): return
	if not hostile(u,v):
		# The scan this tick may already have selected another enemy.
		var replacement:Sim.Unit=targets.get(u)
		forget(u)
		if hostile(u,replacement): targets[u]=replacement
		u.stop_after_step()
		return
	if auto_guided(u): return
	if acquired(u,v) and not u.close_attack and in_range(u,v) and u.kind!=Kind.BOMB_DROID:
		u.attack_delay=0
		# Complete the reserved cell, then turn without drifting toward the target.
		u.keep_reserved_step()
		u.goal_cell=Sim.NO_CELL
		return

# CD 0x17785 sets +0x221 to zero for order 10. Only order 1
# stops on acquiring the preferred target (0xB026).
func acquired(u:Sim.Unit,v:Sim.Unit) -> bool:
	return u.owner!=0 or not v.is_building or v.frame.size==Sim.SHIP or targets.get(u)==v

# Repair ships, Droid Launcher and Point Laser join a raid without a gun.
func on_errand(u:Sim.Unit) -> bool:
	return u.owner!=0 and u.is_ship and not u.is_flagship and not can_pursue(u)

func auto_guided(u:Sim.Unit) -> bool:
	return u.owner!=0 and (can_pursue(u) or u.armed_flagship)

# CD 0xAE58 updates a computer's pursuit in the movement pass, before the
# step and before any weapon can drop the target.
func guide_pursuit(u:Sim.Unit):
	var v:Sim.Unit=pursuit.get(u)
	if not v: return
	if on_errand(u) and v.alive and v.owner!=u.owner:
		# No gun target can stop these ships. They fly on until the hull blocks them.
		chase(u,v,Vector2i((v.hull_anchor()/Sim.CELL).floor()))
		return
	if not hostile(u,v): return
	if u.owner==0:
		# 0xAEE3 never refreshes a player's approach to a class 6 station.
		if v.frame.size!=Vector2(46,92) and (u.close_attack or not (acquired(u,v) and in_range(u,v) and u.kind!=Kind.BOMB_DROID)):
			chase(u,v,Vector2i((v.hull_anchor()/Sim.CELL).floor()))
		return
	if not auto_guided(u): return
	# 0xAFAE stops on a gun lock, not on range: a ship flies on until its
	# search succeeds. Bomb Droid and Reflex Weapon close in regardless (0xAFBC).
	if targets.has(u) and u.kind not in [Kind.REFLEX_WEAPON,Kind.BOMB_DROID]:
		# Complete the reserved cell, then turn without drifting toward the target.
		u.keep_reserved_step()
		u.goal_cell=Sim.NO_CELL
		return
	chase(u,v,Vector2i((v.hull_anchor()/Sim.CELL).floor()))

# CD 0xAE6D runs on every tick, between cells too. One draw in thirty takes
# the target's cell as the new goal and restarts the blocked step counter.
# 0xB07A leaves planning until the reserved step has finished.
func chase(u:Sim.Unit,v:Sim.Unit,cell:Vector2i):
	var goal:=u.goal_cell
	if goal==Sim.NO_CELL: goal=sim.movement.goal_tile(u)
	var delta:=(cell-goal).abs()
	if order_rng.randi()%30==0 and maxi(delta.x,delta.y)>=2:
		u.goal_cell=cell
		# The goal outlives the contact: 0x1D5DA clears the target only.
		sim.movement.head_for(u,sim.movement.anchor_point(u,v),u.attack_delay)

func send_home(u:Sim.Unit):
	clear_targets(u)
	u.computer_pilot=true
	u.home_pending=u.moving
	if u.moving:
		u.keep_reserved_step()
		return
	u.stop_after_step()
	if not u.pos.is_equal_approx(u.home): sim.movement.pursue(u,u.home)

# CD 0xCDB2: one return order per recharge from rank IV onward.
func check_retreat(u:Sim.Unit):
	if u.home_pending and not u.moving: send_home(u)
	if u.readiness==Sim.State.READY:
		u.retreat_issued=false
	elif not u.retreat_issued and u.level>=4 and u.kind not in [Kind.REFLEX_WEAPON,Kind.MOTHERSHIP,Kind.SPREADFIRE,Kind.BOMB_DROID]:
		u.retreat_issued=true
		send_home(u)

func respond(u:Sim.Unit):
	# 0x160AE sends the flagship itself back, without calling neighbours.
	if sim.sector_id and u.owner>1 and u.kind==Kind.MOTHERSHIP and u.alive:
		send_home(u)
		return
	# 0x16102: request a fresh scan without resetting a burst or hangar.
	if u.owner==0 or not can_pursue(u) or not u.alive or u.step_size<=0: return
	if targets.erase(u):
		u.keep_reserved_step()
	clear_pursuit(u)
	u.rescan=true
	u.attack_delay=10

# CD 0xD23D checks range and side only. An Evaser cannot be aimed at, but
# the Reflex Weapon still hits it while firing at something else.
func swept(u:Sim.Unit,v:Sim.Unit) -> bool:
	if not v.alive or v.kind==Kind.PACK or (u.owner==0)==(v.owner==0): return false
	if not sim.sector_id and v.kind==Kind.TELEPORTAL and v.owner!=0: return false # exit portal of BASIC
	return scan_distance(u,v)<u.stats[10]+radius(v)

# Droids fire from their corner, larger hulls from the centre.
func muzzle(u:Sim.Unit) -> Vector2:
	return u.aim if u.frame.size.x==23 else u.pos

func fixed_count(u:Sim.Unit) -> int:
	# CD 0x10A81 adds one Mass Driver round. The Obliteroid always
	# fires the last round, skipping the first pair or adding a fourth.
	if u.kind==Kind.MASS_DRIVER and u.owner==0 and 68 in sim.completed: return 2
	if u.kind==Kind.OBLITEROID:
		if u.owner>1 and 23 in sim.completed: return 1
		if u.owner==0 and 12 in sim.completed: return 4
	return u.volley_size

# CD 0x108FD: mode 0, fixed destination and burst pauses.
func fire_driver(u:Sim.Unit,v:Sim.Unit):
	if u.cooling or not u.spend_charge(): return
	var origin:=muzzle(u)
	if u.kind==Kind.FOLDSPACER: origin+=Vector2(-12,-24)
	elif u.frame.size.x!=23: origin.y-=8
	# 0xD165 singles out Target before the hostile sweep.
	if u.kind==Kind.REFLEX_WEAPON and v.kind!=Kind.TARGET:
		for target in sim.units:
			if swept(u,target):
				fixed_shot(u,target,origin,u.stats[6])
	else:
		for i in fixed_count(u):
			fixed_shot(u,v,origin,u.stats[6],i)
	if u.kind==Kind.MASS_DRIVER and u.owner>1 and 31 in sim.completed: u.readiness=0
	if u.kind in [Kind.MASS_DRIVER,Kind.SPREADFIRE]:
		u.heat+=5
		if u.heat>50: u.cooling=true
	sim.sound.emit(Fx.ALIEN_GUN if armed_switcher(u) else FIXED[u.kind],u.pos)

func aim_point(u:Sim.Unit,v:Sim.Unit) -> Vector2:
	if u.kind==Kind.FOLDSPACER: return v.aim
	# Fighter dispatch uses +0x184 for both axes, including curved shots.
	var width:=u.stats[5] if u.kind in Sim.PADS else u.stats[4]
	var dy:=int(sim.rng.randi()%u.stats[5])-(u.stats[5]>>1)
	var dx:=int(sim.rng.randi()%width)-(width>>1)
	return v.aim+Vector2(dx,dy)

func fixed_shot(u:Sim.Unit,v:Sim.Unit,origin:Vector2,speed:int,index:=0):
	var s:=Shot.new()
	s.source=u
	s.target=v
	s.fixed=true
	s.model=u.stats[11]
	s.speed=speed
	s.pos=origin
	s.endpoint=aim_point(u,v)
	if u.kind in [Kind.OBLITERATOR,Kind.DEVASTATOR,Kind.OBLITEROID]:
		var y:=int(sim.rng.randi()%25)-12
		s.pos+=Vector2(int(sim.rng.randi()%25)-12,y)
	match u.kind:
		Kind.EMP_LAUNCHER,Kind.NUKER: s.extra_radius=45
		Kind.DEVASTATOR: s.extra_radius=35 if index==0 and u.level>=4 else 40
		Kind.FOLDSPACER: s.extra_radius=30
	var delta:=s.endpoint-s.pos
	var distance:=maxf(absf(delta.x),absf(delta.y))
	s.primary=sector(delta)
	s.direction=delta/maxf(distance,1.0)
	s.remaining=floori(distance/s.speed)
	# CD 0x1EBA4 moves the displayed round, leaving the float accumulator
	# at the muzzle until 0x1EAC4 advances it on the next tick.
	s.flight_pos=s.pos
	if u.kind not in Sim.PADS:
		var double_step:=(u.kind in [Kind.OBLITERATOR,Kind.DEVASTATOR,Kind.OBLITEROID] and fixed_count(u)>=3 and index==1) or (u.kind==Kind.OBLITERATOR and u.volley_size==2 and index==0)
		s.pos+=step_vector(s.primary)*s.speed*(2 if double_step else 1)
	if u.kind==Kind.MASS_DRIVER: u.facing=sector(delta)
	# CD 0xE578 / 0xE6C4: the Nomad head takes the actual shot direction.
	if u.kind in [Kind.SPREADFIRE,Kind.RIFLEMAN]:
		u.head_dir=sector(delta)
		u.head_goal=u.head_dir
	shots.append(s)

# CD 0xEA14. A fighter and the ammunition it fires have separate IDs.
static func interceptable(model:int) -> bool:
	return (model>=0 and model<=13) or (model>=16 and model<=22) \
		or model in [24,25,27,28,30,31,34,35,36,37] \
		or (model>=43 and model<=58) or (model>=114 and model<=117)

# CD 0xE6E8. Each tick affects only the first eligible object in launch
# order. A round that has just been destroyed or a fighter on its way back
# still draws fire, and each hit costs a full charge.
func intercept(u:Sim.Unit):
	if u.readiness<Sim.State.READY: return
	var first:Shot
	for pool in [shots,hangar.fighters,repairs]:
		for s:Shot in pool:
			if first and first.serial<s.serial: continue
			if not s.source or not s.source.alive or (u.owner==0)==(s.launch_owner==0): continue
			if s is Fighter:
				if s.source.kind==Kind.OMNI_FIGHTER: continue
			elif not interceptable(s.model): continue
			# 0xE722 measures between the lower-left corners of both sprites.
			var corner:=11.5 if s is Fighter else 12.0
			var d:=(s.pos-u.pos+Vector2(corner,-corner)).abs()
			if maxf(d.x,d.y)<u.stats[10]: first=s
	if not first: return
	fx.laser(u.pos,first)
	if sim.rng.randi()%6==0: sim.sound.emit(Fx.INTERCEPT,u.pos)
	first.durability-=2+int(u.level>=4)+int(u.level>=7)
	if first.durability>0: return
	# 0xE935: the round explodes on this tick's impact pass.
	if first is Fighter: first.ammo=0
	else: first.arrived=true
	u.spend_charge()
	if u.gain_credit():
		u.start_wave(Sim.Wave.LEVEL,sim.time)
		if u.owner==0: sim.sound.emit(Fx.LEVEL,u.pos)

# CD 0xDD48: no hull alignment required. Both projectiles leave the
# flagship with model 37 and the same +/- quarter-turn as a Missile Base.
func fire_flagship(u:Sim.Unit):
	var target:=acquire(u)
	if not target: return
	u.readiness=u.stats[8]
	guided_volley(u,target)

func launch(u:Sim.Unit,v:Sim.Unit):
	if not u.spend_charge(): return
	guided_volley(u,v)

func guided_volley(u:Sim.Unit,v:Sim.Unit):
	var count:=u.volley_size
	# CD 0x10760 and 0x10FE5: skip one enemy shot or add a central allied shot.
	if u.kind in [Kind.TECHPOST,Kind.MISSILE_BASE]:
		if u.owner>1 and (34 if u.kind==Kind.TECHPOST else 32) in sim.completed: count=1
		if u.owner==0 and (35 if u.kind==Kind.TECHPOST else 58) in sim.completed: count=3
	for i in count:
		var s:=Shot.new()
		s.source=u
		s.target=v
		# Only these models get a destination before the first tracking pass.
		if u.stats[11] in [24,27,30,34,37]: s.endpoint=v.aim
		s.speed=3 if u.kind==Kind.XPLR else u.stats[6]
		s.model=u.stats[11]
		s.primary=u.facing if u.kind in UNALIGNED else sector(v.pos-u.pos)
		var offset:=4
		# CD 0x1020E: ROC4 gains missiles at levels IV, VI and VII.
		if u.kind==Kind.ROC4:
			s.turn_period=5
			offset=[4,2,-2][i] if i<count-1 else -4
		elif u.kind in [Kind.MOTHERSHIP,Kind.TECHPOST,Kind.MISSILE_BASE]:
			offset=[4,0,-4][i] if count==3 else (-4 if i==count-1 else 4)
		elif count==2 and u.kind!=Kind.SCOUT:
			offset=-4 if i==0 else 4
		s.secondary=posmod(s.primary+offset,16)
		s.direction=step_vector(s.primary)
		s.pos=muzzle(u)
		if u.kind in [Kind.MOTHERSHIP,Kind.ROC4,Kind.TECHPOST,Kind.MISSILE_BASE]: s.pos.y-=8
		if u.kind!=Kind.EXPLORER or i==count-1: s.pos+=s.direction*s.speed
		shots.append(s)
	sim.sound.emit(GUIDED[Kind.MISSILE_BASE if u.armed_flagship else u.kind],u.pos)

# 0x15982 and 0x15C27: resolve the whole impact area on arrival.
# A straight shot can miss its intended target and hit another hull.
# A docking craft goes through the impact pass without a harmful model.
const DOCKING:=-2
func resolve_area(origin:Vector2,extra:int,source:Sim.Unit,model:=-1):
	var victims:=sim.units.duplicate()
	if model in IMPACT: fx.flashes.append(Effects.Flash.new(IMPACT[model],origin))
	# CD 0x15C27 accepts exact aim before applying the large round offset.
	var center:=origin
	if model==15: center+=Vector2(12,-12)
	elif model==114: center+=Vector2(23,-23)
	for v:Sim.Unit in victims:
		if not v.alive or (not sim.sector_id and v.kind==Kind.TELEPORTAL and v.owner!=0): continue
		var distance:=(center-v.aim).abs()
		if origin!=v.aim and maxf(distance.x,distance.y)>=extra+radius(v): continue
		# 0x15CC5 credits the shooter for any hull in reach, its own included.
		# Only then does the model decide whether the impact does anything.
		if model==DOCKING or (v==source and v.kind!=Kind.BOMB): sim.credit(source)
		else: apply_area_hit(v,source,origin,model)

func apply_area_hit(v:Sim.Unit,source:Sim.Unit,origin:Vector2,model:int):
	var previous:=v.owner
	var locked:=targets.has(v)
	if not source:
		# CD 0x15EF5 falls back to the projectile model without a shooter.
		var stats:=PackedInt32Array(missile_stats[model])
		sim.resolve_effect(v,Sim.State.roll_pairs(stats,0,sim.rng),-1,origin)
	elif source.kind==Kind.BOMB:
		sim.resolve_effect(v,Sim.State.roll_pairs(source.stats,12,sim.rng),source.owner,origin)
	else:
		sim.contact(source,v,PackedInt32Array(),origin)
		if model in [1,7,11,17,116]: return
	if v.alive:
		if v.owner!=previous: respond_after_capture(v,previous,locked)
		elif source or v.kind==Kind.MOTHERSHIP: respond(v)
		sim.sound.emit(Fx.HITS[sim.rng.randi_range(0,2)],v.pos)
	contacts+=1

# CD 0x16134 runs before 0x16289. The original AI owner cancels a
# locked approach but keeps the new captor link and one pending scan.
func respond_after_capture(v:Sim.Unit,previous:int,locked:bool):
	if previous<=1 or not can_pursue(v) or v.step_size<=0: return
	v.rescan=true
	v.attack_delay=10
	if locked:
		v.stop_after_step()
		v.goal_cell=sim.cell_at(v.committed_pos)

# 0x14458: effect 115 has no living source and uses MISSSTAT.
func droid_blast(u:Sim.Unit):
	explode(u.pos,45,null)

# CD creates a projectile at rest. It lands on the next impact pass.
func explode(point:Vector2,extra:int,source:Sim.Unit):
	var s:=Shot.new()
	s.source=source
	s.fixed=true
	s.model=115
	s.extra_radius=extra
	s.pos=point
	s.endpoint=point
	s.flight_pos=point
	shots.append(s)

func detonate(u:Sim.Unit) -> bool:
	if u.kind!=Kind.BOMB or u not in sim.units or not u.alive or sim.finished: return false
	# 0x18079: command detonation also damages the station itself.
	explode(u.pos,40,u)
	return true

func request_repair(u:Sim.Unit,v:Sim.Unit) -> bool:
	if not in_range(u,v):
		sim.notice.emit("Подведи ремонтный корабль ближе")
		return false
	var system:int=Sim.REPAIRS[u.kind]
	if v.hp[system]>=v.maximum[system]:
		sim.notice.emit("Подсистема исправна")
		return false
	targets[u]=v
	return true

# 0x1C50B selects the last damaged ally unless the preferred one is found.
func auto_repair(u:Sim.Unit):
	var system:int=Sim.REPAIRS[u.kind]
	var ally:Sim.Unit=targets.get(u)
	if not ally or not in_range(u,ally) or ally.hp[system]>=ally.maximum[system]:
		# 0x1C2D4: a charging computer skips the search and keeps the old lock.
		if u.owner!=0 and u.readiness!=Sim.State.READY:
			if not ally: idle_turn(u)
			return
		targets.erase(u)
		if u.readiness==Sim.State.READY:
			for v in sim.units:
				if v.kind!=Kind.PACK and v.hp[system]<v.maximum[system] and in_range(u,v):
					targets[u]=v
					if v==pursuit.get(u): break
		if not targets.has(u): idle_turn(u)
		return
	# 0x1C28C: a computer ship follows its patient until the next order.
	if u.owner!=0 and u.step_size>0:
		# Ships outside the attack groups get no other order to start moving.
		u.computer_pilot=true
		if pursuit.get(u)!=ally: set_pursuit(u,ally,u.goal_cell)
	# 0xFC5B..0xFD10 aims from the lower-left hull anchor, waits for
	# alignment and sets speed 3 independently of the SHIPSTAT speed.
	var goal:=sector(ally.pos-u.pos+Vector2(12,-12))
	# 0xD082 uses Shield DOC's turret. 0xE250 sets the Engine Repair
	# hull goal but fires from +0x8C without waiting for alignment.
	if u.kind==Kind.SHIELD_DOC:
		turn_head(u,goal)
		if u.head_dir!=goal: return
	else:
		if u.course.is_empty(): u.turn_to(goal)
		if u.kind==Kind.ENGINE_REPAIR: goal=u.head_dir
		elif u.facing!=goal: return
	if not u.spend_charge(): return
	var s:=Shot.new()
	s.source=u
	s.model=u.stats[11]
	s.target=ally
	s.speed=3 if u.kind in [Kind.ENGINE_REPAIR,Kind.TECH_REPAIR] else u.stats[6]
	s.turn_period=2 if u.kind==Kind.ENGINE_REPAIR else 3
	s.primary=goal
	s.secondary=goal
	s.pos=u.pos+Vector2(0,-8)+step_vector(goal)*s.speed
	repairs.append(s)
	sim.sound.emit(REPAIR_SOUND[u.kind],u.pos)

# Three station orders use the same launch at 0x17FC8. A 46px projectile
# starts at (+46,-70) relative to the 92px station's lower-left corner.
func launch_station_charge(station:Sim.Unit,point:Vector2):
	var s:=Shot.new()
	s.source=station
	s.extra_radius=50
	s.model=station.stats[11]
	s.pos=station.pos+Vector2(23,-47)
	s.endpoint=point.round()
	s.speed=3
	s.turn_period=3
	repairs.append(s)

func fly_repairs():
	for s:Shot in repairs.duplicate():
		if s.target and s.target not in sim.units:
			repairs.erase(s)
			continue
		s.ticks+=1
		s.arrived=guide(s) or s.arrived

# CD 0x14551 dispatches by class, even when loot is suppressed.
func loss_feedback(v:Sim.Unit):
	# The campaign loss screen plays FX-114 as its first sample.
	if v.kind==Kind.PACK or (sim.sector_id and v==sim.mother): return
	if v.is_flagship or v.frame.size.x==23:
		sim.sound.emit(Fx.SMALL_LOSS,v.pos)
	elif v.kind>=Kind.STATION or v.kind in Kind.CARRIERS:
		sim.sound.emit(Fx.LARGE_LOSS,v.pos)
	else:
		sim.sound.emit(Fx.LOSS,v.pos)

# CD 0xBCC3..0xBD99: a turn consumes the tick, even on arrival.
func idle_turn(u:Sim.Unit):
	# Classes 0, 3 and 4 turn the body independently from the head.
	if u.has_head: turn_head(u)
	if not u.is_turret and (not u.is_ship or u.is_flagship or not u.pads.is_empty()): return
	if u.moving or u.turned or not u.course.is_empty():
		u.idle_goal=-1
		return
	if u.idle_goal>=0 and u.facing!=u.idle_goal:
		u.turn_to(u.idle_goal)
	elif idle_rng.randi()%100==0:
		u.idle_goal=idle_rng.randi()%16

# CD 0xBD99: the head has its own direction and goal, independent of the hull.
func turn_head(u:Sim.Unit,goal:=-1):
	if goal>=0: u.head_goal=goal
	var diff:=posmod(u.head_goal-u.head_dir,16)
	if diff!=0:
		u.head_dir=posmod(u.head_dir+(1 if diff<=8 else -1),16)
	elif goal<0 and idle_rng.randi()%100==0:
		u.head_goal=idle_rng.randi()%16

func update():
	fx.advance()
	for u in sim.units:
		if not u.alive: continue
		if sim.sector_id and u.owner>1 and u.is_ship and u.step_size>0:
			check_retreat(u)
		if u.kind==Kind.MOTHERSHIP and (u==sim.mother or (sim.sector_id and u.owner>1)):
			if u.armed_flagship: follow(u)
			if u!=sim.mother: sim.enemy_ai.defend(sim,u)
			sim.mining.work(u)
		if u.armed_flagship: continue
		if u.kind in Sim.REPAIRS:
			# 0xCE86: an idle computer searches on one draw in ten.
			if u.owner>1 and sim.sector_id and not targets.has(u) and not take_rescan(u) and sim.rng.randi()%10!=0:
				idle_turn(u)
				continue
			auto_repair(u)
			continue
		if u.kind in sim.research:
			sim.training.work(u)
			continue
		if u.kind==Kind.POINT_LASER:
			idle_turn(u)
			intercept(u)
			continue
		var alien_gun:=armed_switcher(u)
		if u.kind==Kind.SWITCHER and not alien_gun and targets.has(u):
			sim.commands.try_swap(u)
			continue
		if not alien_gun and u.kind not in FIXED and u.kind not in GUIDED and u.pads.is_empty():
			idle_turn(u)
			continue
		update_weapon(u,alien_gun)
	hangar.fly()
	fly()
	sim.settle_units()
	sim.mining.fly()
	land()
	# Both effects must meet the craft or projectile at its rendered position.
	for beam in fx.beams: fx.scatter_sparks(beam.endpoint())

# Keep search and fire adjacent for each unit. A scan can update
# pursuit even on a tick where this weapon cannot fire.
func update_weapon(u:Sim.Unit,alien_gun:bool):
	if u.cooling:
		u.heat-=1
		if u.heat<=0: u.cooling=false
	if can_auto_pursue(u):
		u.computer_pilot=true
	var forced:=take_rescan(u)
	var preferred:Sim.Unit=pursuit.get(u)
	var explicit_target:=u.owner==0 and hostile(u,preferred) and preferred_in_range(u,preferred)
	# 0xFD28 jumps to the search branch on a miss. It fires on a later tick.
	# Explorer 0xFB24 also returns after a fresh scan (0xF903).
	# Campaign Spreadfire and Rifleman also return via 0xF903 on a miss.
	var delayed_aim:=u.kind==Kind.MISSILE_BASE or (u.kind==Kind.EXPLORER and not explicit_target)
	var scan_only:=alien_gun or delayed_aim or (sim.sector_id!=0 and not explicit_target and u.kind in [Kind.SPREADFIRE,Kind.RIFLEMAN])
	var acquiring:=scan_only and (not targets.has(u) or not in_range(u,targets[u]))
	# 0xCED1: a Mass Driver searches on every tick.
	var scan:=alien_gun or u.kind==Kind.MASS_DRIVER or forced or explicit_target or targets.has(u) or sim.rng.randi()%10==0
	var v:Sim.Unit=acquire(u) if scan else null
	follow(u)
	# 0xFB64 and 0x10FAE set the heading after movement. On the first
	# aiming tick only an already aligned weapon can fire.
	var first_aim:=u.pending_aim
	u.pending_aim=acquiring and v!=null and delayed_aim
	if acquiring and v: return
	if not u.pads.is_empty():
		hangar.sortie(u,v)
		return
	if not v:
		idle_turn(u)
		return
	aim_and_fire(u,v,first_aim,alien_gun)

func aim_and_fire(u:Sim.Unit,v:Sim.Unit,first_aim:bool,alien_gun:bool):
	u.idle_goal=-1
	if u.kind in [Kind.MASS_DRIVER,Kind.FOLDSPACER]:
		if u.kind==Kind.FOLDSPACER: turn_head(u,sector(v.pos-u.pos))
		fire_driver(u,v)
		return
	var goal:=sector(v.pos-u.pos)
	# Explorer 0xFB24 aims from its lower-left anchor to the target's
	# category-specific offset (0x1220C/0x12254).
	if u.kind==Kind.EXPLORER:
		goal=sector(v.aim_anchor()-u.hull_anchor())
	if u.has_head:
		if u.kind in [Kind.SPREADFIRE,Kind.RIFLEMAN]:
			turn_head(u,u.head_goal)
		else:
			turn_head(u,goal)
			if u.head_dir!=goal: return
	else:
		if u.kind in UNALIGNED: launch(u,v)
		if u.course.is_empty() and not first_aim: u.turn_to(goal)
		if u.facing!=goal or u.kind in UNALIGNED: return
	if alien_gun or u.kind in FIXED: fire_driver(u,v)
	else: launch(u,v)

# CD 0x1EC45 and 0x1EBA4. The diagonal steps deliberately aren't normalized.
static func sector(delta:Vector2) -> int:
	var d:=delta.abs()
	var major:=maxf(d.x,d.y)
	var minor:=minf(d.x,d.y)
	var n:=0 if minor*4<=major else (1 if minor*4<=major*3 else 2)
	if d.x>d.y: n=4-n
	if delta.y>0: n=8-n
	return posmod(-n if delta.x<0 else n,16)

static func step_vector(n:int) -> Vector2:
	const AXIS:=[0,1,2,2,2,2,2,1,0,-1,-2,-2,-2,-2,-2,-1]
	return Vector2(AXIS[n],AXIS[(n+12)%16])

func turn_draw() -> int:
	return sim.rng.randi()

func steer(n:int,goal:int,period:int,source:RandomNumberGenerator=null) -> int:
	if n==goal: return n
	if period>1 and (source.randi() if source else turn_draw())%period!=0: return n
	return posmod(n+(1 if posmod(goal-n,16)<=8 else -1),16)

# Guided mode 1, 0x1E8BD. Both headings contribute to the displacement.
func guide(s:Shot) -> bool:
	# 0x1E8C6 keeps the last sampled point when tracking is lost.
	if s.target: s.endpoint=s.target.aim
	return guide_to(s,s.endpoint,null,s.turn_period)

func guide_to(s:Sim.Guided,destination:Vector2,source:RandomNumberGenerator=null,secondary_period:=4) -> bool:
	var delta:=(destination-s.pos).abs()
	if delta!=Vector2.ZERO and maxf(delta.x,delta.y)<50: s.locked=true
	var goal:=sector(destination-s.pos)
	for i in 2: s.primary=steer(s.primary,goal,1 if s.locked else 3,source)
	s.secondary=steer(s.secondary,s.primary,1 if s.locked else secondary_period,source)
	s.direction=step_vector(s.primary)
	s.pos+=(s.direction+step_vector(s.secondary))*s.speed
	delta=(destination-s.pos).abs()
	return delta!=Vector2.ZERO and maxf(delta.x,delta.y)<10

func fly():
	fly_repairs()
	var active:Array[Shot]=[]
	for s in shots:
		s.ticks+=1
		if not s.fixed and s.target and s.target not in sim.units: continue
		if s.fixed:
			if s.remaining>0:
				s.remaining-=1
				s.flight_pos+=s.direction*s.speed
				# CD 0x1EAC4 keeps fractional progress but publishes integer
				# map pixels for drawing and interception (0x41246).
				s.pos=s.endpoint if s.remaining==0 else s.flight_pos.floor()
				active.append(s)
			else:
				s.pos=s.endpoint
				s.arrived=true
				active.append(s)
			continue
		s.arrived=guide(s) or s.arrived
		# 0x1E061: ROC4 and Missile Base leave a directional puff.
		if not s.arrived and s.model in [19,37] and s.ticks>1 and s.ticks%3==1:
			fx.flashes.append(Effects.Flash.new(43+s.primary,s.pos))
		active.append(s)
	shots=active

# 0x15982 lands only what the flight pass has finished. Hulls lost on the
# previous tick are gone by now, those lost here stay until the next one.
func land():
	var landing:=(shots+repairs).filter(func(s): return s.arrived)
	for f in hangar.landed:
		f.model=DOCKING
		f.pos=Shots.on_grid(f)
		landing.append(f)
	hangar.landed.clear()
	landing.sort_custom(Shot.earlier)
	for s:Shot in landing:
		resolve_area(s.pos,s.extra_radius,s.source,s.model)
		shots.erase(s)
		repairs.erase(s)

func draw_effects(canvas:CanvasItem,texture:Texture2D,origin:Vector2,scale_factor:float):
	fx.draw(canvas,texture,origin,scale_factor,[shots,hangar.visible_fighters,repairs])
