extends RefCounted

const Sim=preload("mission.gd")
const EXPLORER:=33
const PURSUERS:=[0,2,3,4,5,7,9,10,11,14,15,18,20,21,22,24,25,26,27,29,31,32,EXPLORER,36,37,38,40,42,43]
const BASE:=53
const DRIVER:=51
const LASER:=16
const SPARKS:=preload("res://assets/textures/sparks.png")
const LASER_COLORS:=[Color("33ffff"),Color("ff0066")] # palette 111 and 222
const LASER_ORIGIN:=Vector2(0,-19)
const CARRIERS:=preload("res://assets/textures/carriers.png")
const OMNI:=56
const FIXED:={2:42,3:43,4:44,5:27,10:29,14:3,15:18,21:21,24:51,25:52,26:53,27:54,
	32:23,36:32,38:34,43:38,DRIVER:17,52:24,66:46}
const GUIDED:={0:63,9:28,11:47,20:20,22:49,31:22,EXPLORER:11,37:33,42:37,50:45,BASE:12}
const INTERCEPT_SOUND:=19
const ALIEN_GUN_SOUND:=52 # fx-026, CD 0xF1C2
const HANGAR_SOUND:=26
const FIGHTER_SOUND:={7:39,18:20,29:40,40:35,56:25}
const FIGHTER_INTERVAL:={7:15,18:3,29:10,40:10,56:10}
# 0x16833 maps missile IDs to MISC.HRM effects, independently of the shooter.
const IMPACT:={0:10,1:0,2:1,3:2,4:27,5:3,6:10,7:7,8:8,9:8,10:10,11:13,12:14,13:15,14:16,15:26,16:10,17:20,18:28,19:21,20:22,21:4,22:5,23:6,
	24:10,25:11,26:12,27:17,28:18,29:19,30:23,31:24,32:25,34:2,35:8,36:16,37:21,38:42,
	114:84,115:85,116:86,117:87}
const HIT_SOUND:=13
const LOSS_SOUND:=16 # fx-115
const SMALL_LOSS_SOUND:=61 # fx-114
const LARGE_LOSS_SOUND:=62 # fx-116

class Shot extends Sim.Guided:
	# CD +0x80 is fixed at launch for interception. Impact uses +4.
	var launch_owner:=-1
	var source:Sim.Unit:
		set(value):
			source=value
			if value: launch_owner=value.owner
	var target:Sim.Unit
	var endpoint:Vector2
	var flight_pos:Vector2
	var remaining:=0
	var extra_radius:=5
	var turn_period:=4
	var fixed:=false
	var durability:=10
	var model:int
	var ticks:=0

	# 0x1DE12 increments animated strips before drawing. Model 28 holds
	# its expanded shape by repeating the final three frames.
	func sprite() -> Rect2:
		var frame:=mini(primary,16-primary)
		match model:
			1,7,11,17,22,31: frame=ticks%3
			4,29,34: frame=ticks%16
			12: frame=primary
			15,28: frame=ticks if ticks<16 else 13+(ticks-13)%3
		if model>=114: return Rect2(frame*46,39*23+(model-114)*46,46,46)
		return Rect2(frame*23,model*23,23,23)

	func mirrored() -> bool:
		return primary>8 and model not in [1,4,7,11,12,15,17,22,28,29,31,34]

class Fighter extends Shot:
	var row:=0
	var pad:Sim.Pad
	var draw_pos:Vector2
	var draw_heading:int
	var ammo:int
	var cooldown:=0

class Beam:
	var start:Vector2
	var shot:Shot
	var color:Color

	func endpoint() -> Vector2:
		return shot.draw_pos if shot is Fighter else shot.pos

class Spark:
	var pos:Vector2
	var velocity:Vector2
	var ticks:int
	var frame:=0
	var variant:int

class Transit:
	const ATLAS:=preload("res://assets/textures/transfers.png")
	enum Strip { TELEPORTAL, SWITCHER, FOLD, DROID }
	var first:Rect2
	var second:Rect2
	var strip:Strip
	var launcher:Sim.Unit
	var frame:=1

	func _init(a:Rect2,b:Rect2,kind:Strip):
		strip=kind
		# DOS stores the lower-left anchor, even for differently sized hulls.
		var size:Vector2=Vector2.ONE*[46,46,92,23][kind]
		first=Rect2(Vector2(a.position.x,a.end.y-size.y),size)
		second=Rect2(Vector2(b.position.x,b.end.y-size.y),size)

	func draw(canvas:CanvasItem):
		var src:=Rect2(Vector2(frame*first.size.x,[0,46,92,184][strip]),first.size)
		canvas.draw_texture_rect_region(ATLAS,first,src)
		if launcher: second.position=launcher.bounds.position+Vector2(12,7)
		canvas.draw_texture_rect_region(ATLAS,second,src)

class Flash:
	# Rows follow the projectile strips in tools/prepare_basic.py.
	const SMALL:=39*23+4*46
	const WAKE:=SMALL+26*23+46+2*72
	const LARGE:=WAKE+17*23
	var pos:Vector2
	var frame:=1
	var last:=4
	var row:int
	var size:=23

	func _init(effect:int,point:Vector2):
		pos=point
		if effect>=84:
			size=92
			row=LARGE+(effect-84)*size
		elif effect>=42:
			row=WAKE+(effect-42)*size
			if effect>42: last=5
		elif effect>=27:
			size=72
			row=SMALL+26*23+46+(effect-27)*size
			last=5
		elif effect==26:
			size=46
			row=SMALL+26*23
		else:
			row=SMALL+effect*size
			if effect==8: last=1
			if effect in [10,11,12]: last=2

	func sprite() -> Rect2:
		return Rect2(frame*size,row,size,size)

static var missile_stats:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/missile_stats.json"))
var repairs:Array[Shot]=[]
var model_ref:WeakRef
var sim:Sim:
	get: return model_ref.get_ref()
# Idle turns should not perturb the seeded combat rolls.
var idle_rng:=RandomNumberGenerator.new()
var order_rng:=RandomNumberGenerator.new()
var heat:Dictionary={}
var cooling:Dictionary={}
var shots:Array[Shot]=[]
var fighters:Array[Fighter]=[]
var visible_fighters:Array[Fighter]=[]
var effects_rng:=RandomNumberGenerator.new()
var beams:Array[Beam]=[]
var sparks:Array[Spark]=[]
var flashes:Array[Flash]=[]
var transits:Array[Transit]=[]
var destruction:=preload("destruction.gd").new()
var targets:Dictionary={}
# Separate pointers in DOS: current firing target and destination (+4).
var pursuit:Dictionary={}
var goal_cells:Dictionary={}
var rescan:Dictionary={}
var contacts:=0

func _init(model:Sim):
	model_ref=weakref(model)

# CD 0x12114, indexed by hull category.
static func radius(v:Sim.Unit) -> int:
	if v.frame.size.x==23: return 9
	if v.kind in Sim.PADS and v.kind!=OMNI: return 37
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
	return sim.sector_id!=0 and u.owner==3 and u.kind==35

func can_pursue(u:Sim.Unit) -> bool:
	return u.kind in PURSUERS or armed_switcher(u)

func can_auto_pursue(u:Sim.Unit) -> bool:
	return u.owner!=0 and can_pursue(u) and u.step_size>0

func can_target(u:Sim.Unit,v:Sim.Unit) -> bool:
	# BASIC has two computer factions and a usable neutral exit portal.
	if u.kind in Sim.REPAIRS and sim.sector_id and u.owner>1:
		return v.alive and v!=u and v.owner>1
	if u.kind in Sim.REPAIRS or (u.kind==35 and not armed_switcher(u)): return v.alive and v!=u and u.owner==v.owner
	if v.kind==57 and u.owner==v.owner: return v.alive and u.mobile and not u.is_flagship
	if v.kind==Sim.PACK: return v.alive and u.kind in Sim.SCOUTS
	if sim.sector_id and u.owner>1:
		# CD 0x1D213 compares ship classes in campaign mode.
		var droid:=u.kind<44 and u.kind%11 in [9,10]
		if v.kind==32 and u.kind<44 and not droid and u.kind not in Sim.PADS: return false
		if v.kind==10 and u.kind in [50,51,52,53]: return false
	else:
		if v.kind==32 and u.kind<44: return false
		if v.kind==10 and (u.kind>=50 or u.frame.size.x==23): return false
	return v.alive and (sim.sector_id!=0 or v.kind!=54 or v.owner==0) and (u.owner==0)!=(v.owner==0)

func hostile(u:Sim.Unit,v:Sim.Unit) -> bool:
	return v!=null and v in sim.units and can_target(u,v)

# A fresh automatic lock has no planned cell yet. An explicit order
# already knows its destination. Neither operation changes the gun lock.
func set_pursuit(u:Sim.Unit,v:Sim.Unit,goal:=Vector2i(-1,-1)):
	pursuit[u]=v
	if goal==Vector2i(-1,-1): goal_cells.erase(u)
	else: goal_cells[u]=goal

func clear_pursuit(u:Sim.Unit):
	pursuit.erase(u)
	goal_cells.erase(u)

func clear_targets(u:Sim.Unit):
	targets.erase(u)
	clear_pursuit(u)

func forget(u:Sim.Unit):
	u.close_attack=false
	u.pending_aim=false
	u.attack_delay=0
	# CD +0x215/+0x219 belong to the weapon, independent of orders.
	if not u.alive:
		heat.erase(u)
		cooling.erase(u)
	clear_targets(u)
	rescan.erase(u)

# CD 0x1575D clears both references before the next weapon pass.
# A stale target would bypass the one-in-ten search gate at 0xCE86.
func remove_target(v:Sim.Unit):
	# Death (0x15800) clears both links. Capture (0x16354) only clears tracking.
	for pool in [shots,repairs]:
		for s:Shot in pool:
			if s.target==v: s.target=null
			if not v.alive and s.source==v: s.source=null
	for f in fighters:
		if f.target==v: f.target=null
	for u in targets.keys():
		if targets[u]==v:
			targets.erase(u)
			u.pending_aim=false
	for u in pursuit.keys():
		if pursuit[u]!=v: continue
		clear_pursuit(u)
		u.close_attack=false
		u.attack_delay=0
		u.stop_after_step()

func focus(u:Sim.Unit,v:Sim.Unit,close_attack:=false):
	forget(u)
	u.close_attack=close_attack
	# CD 0x174B3 sets 2..16 ticks per attacker. The 15th failed
	# step forces a replan even if the original timer has not expired.
	if not close_attack and not in_range(u,v):
		u.attack_delay=mini(15,2+order_rng.randi()%15)
	set_pursuit(u,v,sim.cell_at(v.pos))
	rescan[u]=true

# 0xCBF0 tests the lower-left anchors before forcing an immediate scan.
# A regular scan can still acquire the target by centre distance (0x1C1FA).
func preferred_in_range(u:Sim.Unit,v:Sim.Unit) -> bool:
	if not in_range(u,v): return false
	if v.kind<50 or v.frame.size==Sim.SHIP: return true
	var delta:=(u.hull_anchor()-v.hull_anchor()).abs()
	return maxf(delta.x,delta.y)<u.stats[10]+radius(v)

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
	var offensive:=u.kind not in Sim.REPAIRS and (u.kind!=35 or armed_switcher(u))
	var player:=u.owner==0
	for v in sim.units:
		if offensive and player==(v.owner==0): continue
		# CD 0x1CADD: solinite needs an explicit target, never a scan.
		if v.kind==Sim.PACK or (v.kind==57 and v.owner==u.owner) or not can_target(u,v): continue
		var d:=scan_distance(u,v)
		if d<u.stats[10]+radius(v):
			# Player scan keeps the last match. Computer ties keep the first.
			if u.owner==0 or not best or v.hp[0]<best.hp[0]: best=v
		elif may_chase:
			# 0x1D2D9 skips pursuit, but the shorter scan at 0x1D572 still fires.
			if sim.sector_id and v.kind==10 and u.kind%11 in [9,10]: continue
			if d<u.stats[10]+radius(v)+400 and d<distance:
				distance=d
				chase=v
	if best: targets[u]=best
	if may_chase:
		var next:=best if best else chase
		if next!=preferred:
			if next: set_pursuit(u,next)
			else:
				clear_pursuit(u)
				# 0x1D5DA clears the pointer, not the last ordered cell.
				if not sim.sector_id:
					u.stop_after_step()
	return best

# +4 can reference a friendly captor independently of the weapon lock.
# Solinite and Target are explicit attack orders even on the same side.
func follows_captor(u:Sim.Unit,v:Sim.Unit) -> bool:
	return v!=null and u.owner==v.owner and v.kind not in [Sim.PACK,57]

func refresh_capture(u:Sim.Unit):
	var v:Sim.Unit=pursuit.get(u)
	if not follows_captor(u,v): return
	# 0xB05F counts down during the reserved step, even after capture.
	if u.owner==0 and u.repath_delay>0: u.repath_delay-=1
	# CD 0xAE6D checks this before movement and the automatic weapon scan.
	# The destination is the lower-left tile, including for a 4x4 StatCon.
	var anchor:=v.committed_pos+Vector2(-1,1)*(v.frame.size-Sim.SHIP)/2
	var cell:=sim.cell_at(anchor)
	var goal:Vector2i=goal_cells.get(u,sim.cell_at(u.committed_pos))
	var delta:Vector2i=(cell-goal).abs()
	if maxi(delta.x,delta.y)>=2 and order_rng.randi()%30==0:
		goal_cells[u]=cell
		u.waiting=0
		sim.movement.pursue(u,anchor,v)
		if u.owner==0: u.attack_delay=u.repath_delay
	elif u.course.is_empty() and goal!=sim.cell_at(u.pos):
		# A partial route stops at the hull. CD still counts blocked
		# steps toward the occupied destination (e.g. StatCon).
		if sim.movement.blocked_step(u)==Sim.Unit.Wait.EXPIRED: goal_cells.erase(u)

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
	# CD 0x17785 sets +0x221 to zero for order 10. Only order 1
	# stops on acquiring the preferred target (0xB026).
	var acquired:bool=u.owner!=0 or v.kind<50 or v.frame.size==Sim.SHIP or targets.get(u)==v
	if acquired and not u.close_attack and in_range(u,v) and u.kind!=21:
		u.attack_delay=0
		# Complete the reserved cell, then turn without drifting toward the target.
		u.keep_reserved_step()
		goal_cells.erase(u)
		return
	var cell:=sim.cell_at(v.pos)
	if goal_cells.has(u):
		var delta:Vector2i=(cell-goal_cells[u]).abs()
		if u.close_attack:
			# Keep firing at rest. Refresh only after a two-cell displacement.
			if u.moving or maxi(delta.x,delta.y)<2 or sim.rng.randi()%30!=0: return
		elif not u.course.is_empty() and (max(delta.x,delta.y)<2 or sim.rng.randi()%30!=0): return
	if u.owner!=0 and u.kind not in [0,EXPLORER]:
		if u.moving or u.repath_delay>0: return
		if u.course.is_empty() and goal_cells.has(u) and sim.rng.randi()%30!=0: return
		sim.movement.pursue(u,v.pos)
		goal_cells[u]=cell
	elif sim.movement.attack_route([u],v,u.close_attack): goal_cells[u]=cell

func send_home(u:Sim.Unit):
	clear_targets(u)
	u.computer_pilot=true
	u.home_pending=u.moving
	if u.moving:
		u.keep_reserved_step()
		return
	u.course.clear()
	if not u.pos.is_equal_approx(u.home): sim.movement.pursue(u,u.home)

# CD 0xCDB2: one return order per recharge from rank IV onward.
func check_retreat(u:Sim.Unit):
	if u.home_pending and not u.moving: send_home(u)
	if u.readiness==Sim.State.READY:
		u.retreat_issued=false
	elif not u.retreat_issued and u.level>=4 and u.kind not in [2,6,14,21]:
		u.retreat_issued=true
		send_home(u)

func respond(u:Sim.Unit):
	# 0x160AE sends the flagship itself back, without calling neighbours.
	if sim.sector_id and u.owner>1 and u.kind==6 and u.alive:
		send_home(u)
		return
	# 0x16102: request a fresh scan without resetting a burst or hangar.
	if u.owner==0 or not can_pursue(u) or not u.alive or u.step_size<=0: return
	if targets.erase(u):
		u.keep_reserved_step()
	clear_pursuit(u)
	rescan[u]=true
	u.repath_delay=10

func fixed_count(u:Sim.Unit) -> int:
	# CD 0x10A81 adds one Mass Driver round. The Obliteroid always
	# fires the last round, skipping the first pair or adding a fourth.
	if u.kind==DRIVER and u.owner==0 and 68 in sim.completed: return 2
	if u.kind==52:
		if u.owner>1 and 23 in sim.completed: return 1
		if u.owner==0 and 12 in sim.completed: return 4
	return u.volley_size

# CD 0x108FD: mode 0, fixed destination and burst pauses.
func fire_driver(u:Sim.Unit,v:Sim.Unit):
	if cooling.has(u) or not u.spend_charge(): return
	var origin:=u.pos
	if u.kind==66: origin+=Vector2(-12,-24)
	elif u.frame.size.x!=23: origin.y-=8
	# 0xD165 singles out Target before the hostile sweep.
	if u.kind==2 and v.kind!=57:
		for target in sim.units:
			if target.owner!=u.owner and target.kind!=Sim.PACK and in_range(u,target):
				fixed_shot(u,target,origin,u.stats[6])
	else:
		for i in fixed_count(u):
			fixed_shot(u,v,origin,u.stats[6],i)
	if u.kind==DRIVER and u.owner>1 and 31 in sim.completed: u.readiness=0
	if u.kind in [DRIVER,14]:
		heat[u]=heat.get(u,0)+5
		if heat[u]>50: cooling[u]=true
	sim.sound.emit(ALIEN_GUN_SOUND if armed_switcher(u) else FIXED[u.kind])

func aim_point(u:Sim.Unit,v:Sim.Unit) -> Vector2:
	if u.kind==66: return v.pos
	# Fighter dispatch uses +0x184 for both axes, including curved shots.
	var width:=u.stats[5] if u.kind in Sim.PADS else u.stats[4]
	var dy:=int(sim.rng.randi()%u.stats[5])-(u.stats[5]>>1)
	var dx:=int(sim.rng.randi()%width)-(width>>1)
	return v.pos+Vector2(dx,dy)

func fixed_shot(u:Sim.Unit,v:Sim.Unit,origin:Vector2,speed:int,index:=0):
	var s:=Shot.new()
	s.source=u
	s.target=v
	s.fixed=true
	s.model=u.stats[11]
	s.speed=speed
	s.pos=origin
	s.endpoint=aim_point(u,v)
	if u.kind in [26,27,52]:
		var y:=int(sim.rng.randi()%25)-12
		s.pos+=Vector2(int(sim.rng.randi()%25)-12,y)
	match u.kind:
		4,36: s.extra_radius=45
		27: s.extra_radius=35 if index==0 and u.level>=4 else 40
		66: s.extra_radius=30
	var delta:=s.endpoint-s.pos
	var distance:=maxf(absf(delta.x),absf(delta.y))
	s.primary=sector(delta)
	s.direction=delta/maxf(distance,1.0)
	s.remaining=floori(distance/s.speed)
	# CD 0x1EBA4 moves the displayed round, leaving the float accumulator
	# at the muzzle until 0x1EAC4 advances it on the next tick.
	s.flight_pos=s.pos
	if u.kind not in Sim.PADS:
		var double_step:=(u.kind in [26,27,52] and fixed_count(u)>=3 and index==1) or (u.kind==26 and u.volley_size==2 and index==0)
		s.pos+=step_vector(s.primary)*s.speed*(2 if double_step else 1)
	if u.kind==DRIVER: u.heading=sector(delta)*PI/8
	# CD 0xE578 / 0xE6C4: the Nomad head takes the actual shot direction.
	if u.kind in [14,15]:
		u.head_dir=sector(delta)
		u.head_goal=u.head_dir
	shots.append(s)

# 0xE84F chooses the beam colour once per simulation tick. The impact
# fragments (0x1F1CF) are visual only and cannot be intercepted themselves.
func laser_effect(u:Sim.Unit,shot:Shot):
	var beam:=Beam.new()
	beam.start=u.pos+LASER_ORIGIN
	beam.shot=shot
	beam.color=LASER_COLORS[effects_rng.randi()%2]
	beams.append(beam)

func scatter_sparks(point:Vector2,channel:=Sim.Wave.SHIELD):
	# Spark strips are red, orange, purple, blue, green.
	var bank:=4 if channel==Sim.Wave.GREEN else channel-Sim.Wave.SHIELD
	for i in 12:
		var spark:=Spark.new()
		spark.pos=point
		var delta:=Vector2(effects_rng.randi_range(-35,34),effects_rng.randi_range(-35,34))
		var speed:=effects_rng.randi_range(4,6)
		var distance:=maxf(absf(delta.x),absf(delta.y))
		spark.ticks=floori(distance/speed)
		spark.velocity=delta*speed/maxf(distance,1.0)
		spark.variant=bank*3+effects_rng.randi()%3
		sparks.append(spark)

func advance_lasers():
	beams.clear()
	for i in range(sparks.size()-1,-1,-1):
		var spark:=sparks[i]
		if spark.ticks==0:
			sparks.remove_at(i)
			continue
		spark.ticks-=1
		spark.pos+=spark.velocity
		spark.frame=(spark.frame+1)%4

# CD 0xEA14. A fighter and the ammunition it fires have separate IDs.
static func interceptable(model:int) -> bool:
	return (model>=0 and model<=13) or (model>=16 and model<=22) \
		or model in [24,25,27,28,30,31,34,35,36,37] \
		or (model>=43 and model<=58) or (model>=114 and model<=117)

# CD 0xE6E8. Each tick affects only the first eligible object.
func intercept(u:Sim.Unit):
	if u.readiness<Sim.State.READY: return
	for pool in [shots,fighters,repairs]:
		for s:Shot in pool:
			if not s.source or not s.source.alive or (u.owner==0)==(s.launch_owner==0) or s.durability<=0: continue
			if s is Fighter:
				if s.source.kind==OMNI or s.ammo==0: continue
			elif not interceptable(s.model): continue
			var d:=(s.pos-u.pos).abs()
			if maxf(d.x,d.y)>=u.stats[10]: continue
			laser_effect(u,s)
			if sim.rng.randi()%6==0: sim.sound.emit(INTERCEPT_SOUND)
			s.durability-=2+int(u.level>=4)+int(u.level>=7)
			if s.durability<=0:
				if s is Fighter: s.ammo=0
				u.spend_charge()
				if u.gain_credit():
					u.start_wave(Sim.Wave.LEVEL,sim.time)
					sim.sound.emit(Sim.LEVEL_SOUND)
			return

# 0x1FD6B / 0x1FA32: docked craft prepare in parallel. On a target lock
# the landing animation runs backwards. Orders do not reset pad timers.
func sortie(u:Sim.Unit,v:Sim.Unit):
	var omni:=u.kind==OMNI
	for pad in u.pads:
		if pad.away:
			pad.deck_frame=-1
			continue
		# 0x1FD76 / 0x1FA29 check target and pad timer only.
		if not v or pad.ticks<u.stats[8]:
			pad.ticks=mini(u.stats[8],pad.ticks+1)
			pad.frame=mini(pad.last,pad.frame+1)
		else:
			pad.frame-=1
		# The launch tick still blits frame zero (0x1F728). A landing
		# starts a new strip on the next pass, advancing to frame one.
		pad.deck_frame=pad.frame
		if pad.frame>0: continue
		pad.away=true
		var f:=Fighter.new()
		f.source=u
		f.pad=pad
		f.target=v
		f.pos=u.pos+pad.offset
		f.speed=2
		f.primary=4
		f.secondary=4 if omni else 13
		f.ammo=10 if omni else 5
		f.row=sim.data.wings[str(u.kind)][u.owner][2]
		fighters.append(f)
		if not omni: u.readiness=-150
		sim.sound.emit(HANGAR_SOUND)

# 0x1E10C dispatches by fighter model. The two guided variants fire
# from the craft but credit the parent ship like the fixed shots.
func fighter_volley(f:Fighter):
	var kind:=f.source.kind
	if kind in [7,40]:
		for offset in ([4,-4] if kind==7 else [4]):
			var s:=Shot.new()
			s.source=f.source
			# The CD supplies a point and a null tracking target.
			s.endpoint=aim_point(f.source,f.target)
			s.pos=f.pos
			s.speed=3
			s.primary=f.primary
			s.secondary=posmod(f.primary+offset,16)
			s.direction=step_vector(s.primary)
			s.model=f.source.stats[11]
			shots.append(s)
	else:
		fixed_shot(f.source,f.target,f.pos,12)
	f.ammo-=1
	f.cooldown=FIGHTER_INTERVAL[kind]
	sim.sound.emit(FIGHTER_SOUND[kind])

func fly_fighters():
	var active:Array[Fighter]=[]
	visible_fighters.clear()
	for f in fighters:
		if not f.source.alive or f.source not in sim.units: continue
		# 0x2F5E1 draws the fighter before 0x2F65A moves or docks it.
		f.draw_pos=f.pos
		f.draw_heading=f.primary
		visible_fighters.append(f)
		if not hostile(f.source,f.target): f.ammo=0
		var omni:=f.source.kind==OMNI
		var returning:=f.ammo==0
		var destination:=f.source.pos+f.pad.offset if returning else f.target.pos
		var delta:Vector2=(destination-f.pos).abs()
		var distance:=maxf(delta.x,delta.y)
		# 0x1E199: track the moving pad and brake inside 30 pixels.
		if returning and distance>0 and distance<6:
			f.pad.away=false
			f.pad.ticks=0
			f.pad.frame=0
			continue
		var goal:=sector(destination-f.pos)
		var primary_period:=4 if omni else 6
		var secondary_period:=11 if omni else 14
		if returning:
			primary_period=3
			secondary_period=3
			if distance>0 and distance<30:
				f.speed=1
				f.primary=goal
				secondary_period=1
		f.primary=steer(f.primary,goal,primary_period)
		f.secondary=steer(f.secondary,f.primary,secondary_period)
		f.direction=step_vector(f.primary)
		f.pos+=(f.direction+step_vector(f.secondary))*f.speed
		delta=(f.pos-destination).abs()
		if not returning and delta!=Vector2.ZERO and maxf(delta.x,delta.y)<100 and f.primary==goal and f.cooldown==0:
			fighter_volley(f)
		# 0x1E3AF decrements even on the firing tick.
		f.cooldown=maxi(0,f.cooldown-1)
		active.append(f)
	fighters=active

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
	if u.kind in [50,BASE]:
		if u.owner>1 and (34 if u.kind==50 else 32) in sim.completed: count=1
		if u.owner==0 and (35 if u.kind==50 else 58) in sim.completed: count=3
	for i in count:
		var s:=Shot.new()
		s.source=u
		s.target=v
		# Only these models get a destination before the first tracking pass.
		if u.stats[11] in [24,27,30,34,37]: s.endpoint=v.pos
		s.speed=3 if u.kind==0 else u.stats[6]
		s.model=u.stats[11]
		s.primary=sector(v.pos-u.pos)
		var offset:=4
		# CD 0x1020E: ROC4 gains missiles at levels IV, VI and VII.
		if u.kind==37:
			s.turn_period=5
			offset=[4,2,-2][i] if i<count-1 else -4
		elif u.kind in [6,50,BASE]:
			offset=[4,0,-4][i] if count==3 else (-4 if i==count-1 else 4)
		elif count==2 and u.kind!=11:
			offset=-4 if i==0 else 4
		s.secondary=posmod(s.primary+offset,16)
		s.direction=step_vector(s.primary)
		s.pos=u.pos
		if u.kind in [6,37,50,BASE]: s.pos.y-=8
		if u.kind!=EXPLORER or i==count-1: s.pos+=s.direction*s.speed
		shots.append(s)
	sim.sound.emit(GUIDED[BASE if u.armed_flagship else u.kind])

# 0x15982 and 0x15C27: resolve the whole impact area on arrival.
# A straight shot can miss its intended target and hit another hull.
func resolve_area(origin:Vector2,extra:int,source:Sim.Unit,model:=-1):
	var victims:=sim.units.duplicate()
	if model in IMPACT: flashes.append(Flash.new(IMPACT[model],origin))
	if source and source.kind==55:
		# The station must still exist when resolving damage to neighbours.
		victims.erase(source)
		victims.append(source)
	# CD 0x15C27 accepts exact aim before applying the large round offset.
	var center:=origin
	if model==15: center+=Vector2(12,-12)
	elif model==114: center+=Vector2(23,-23)
	for v:Sim.Unit in victims:
		if not v.alive or (not sim.sector_id and v.kind==54 and v.owner!=0) or (v==source and v.kind!=55): continue
		var distance:=(center-v.pos).abs()
		if origin!=v.pos and maxf(distance.x,distance.y)>=extra+radius(v): continue
		apply_area_hit(v,source,origin,model)

func apply_area_hit(v:Sim.Unit,source:Sim.Unit,origin:Vector2,model:int):
	var previous:=v.owner
	var locked:=targets.has(v)
	if not source:
		# CD 0x15EF5 falls back to the projectile model without a shooter.
		var stats:=PackedInt32Array(missile_stats[model])
		sim.resolve_effect(v,Sim.State.roll_pairs(stats,0,sim.rng),-1,origin)
	elif source.kind==55:
		sim.resolve_effect(v,Sim.State.roll_pairs(source.stats,12,sim.rng),source.owner,origin)
	else:
		sim.contact(source,v,PackedInt32Array(),origin)
		if model in [1,7,11,17,116]: return
	if v.alive:
		if v.owner!=previous: respond_after_capture(v,previous,locked)
		elif source or v.kind==6: respond(v)
		sim.sound.emit(HIT_SOUND+sim.rng.randi_range(0,2))
	contacts+=1

# CD 0x16134 runs before 0x16289. The original AI owner cancels a
# locked approach but keeps the new captor link and one pending scan.
func respond_after_capture(v:Sim.Unit,previous:int,locked:bool):
	if previous<=1 or not can_pursue(v) or v.step_size<=0: return
	rescan[v]=true
	v.repath_delay=10
	if locked:
		v.stop_after_step()
		goal_cells[v]=sim.cell_at(v.committed_pos)

func droid_blast(point:Vector2):
	# 0x14458: effect 115 has no living source and uses MISSSTAT.
	resolve_area(point,45,null,115)

func detonate(u:Sim.Unit) -> bool:
	if u.kind!=55 or u not in sim.units or not u.alive or sim.finished: return false
	# 0x18079: command detonation also damages the station itself.
	resolve_area(u.pos,40,u,115)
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
		targets.erase(u)
		if u.readiness==Sim.State.READY:
			for v in sim.units:
				if v.kind!=Sim.PACK and v.hp[system]<v.maximum[system] and in_range(u,v):
					targets[u]=v
					if v==pursuit.get(u): break
		if not targets.has(u): idle_turn(u)
		return
	# 0xFC5B..0xFD10 aims from the lower-left hull anchor, waits for
	# alignment and sets speed 3 independently of the SHIPSTAT speed.
	var goal:=sector(ally.pos-u.pos+Vector2(12,-12))
	# 0xD082 uses Shield DOC's turret. 0xE250 sets the Engine Repair
	# hull goal but fires from +0x8C without waiting for alignment.
	if u.kind==1:
		turn_head(u,goal)
		if u.head_dir!=goal: return
	else:
		if u.course.is_empty(): u.turn_to(goal)
		if u.kind==12: goal=u.head_dir
		elif posmod(roundi(u.heading*8/PI),16)!=goal: return
	if not u.spend_charge(): return
	var s:=Shot.new()
	s.source=u
	s.model=u.stats[11]
	s.target=ally
	s.speed=3 if u.kind in [12,34] else u.stats[6]
	s.turn_period=2 if u.kind==12 else 3
	s.primary=goal
	s.secondary=goal
	s.pos=u.pos+Vector2(0,-8)+step_vector(goal)*s.speed
	repairs.append(s)
	sim.sound.emit({1:41,12:48,23:50,34:30}[u.kind])

# Three station orders use the same launch at 0x17FC8. A 46px projectile
# starts at (+46,-70) relative to the 92px station's lower-left corner.
func launch_station_charge(station:Sim.Unit,point:Vector2):
	var s:=Shot.new()
	s.source=station
	s.extra_radius=50
	s.model=station.stats[11]
	s.pos=station.pos+Vector2(23,-47)
	s.endpoint=point
	s.speed=3
	s.turn_period=3
	repairs.append(s)

func fly_repairs():
	for s:Shot in repairs.duplicate():
		if s.durability<=0 or (s.target and s.target not in sim.units):
			repairs.erase(s)
			continue
		s.ticks+=1
		if guide(s):
			resolve_area(s.pos,s.extra_radius,s.source,s.model)
			repairs.erase(s)

# CD 0x14551 dispatches by class, even when loot is suppressed.
func loss_feedback(v:Sim.Unit):
	# The campaign loss screen plays FX-114 as its first sample.
	if v.kind==Sim.PACK or (sim.sector_id and v==sim.mother): return
	if v.is_flagship or v.frame.size.x==23:
		sim.sound.emit(SMALL_LOSS_SOUND)
	elif v.kind>=66 or v.kind in [7,18,29,40]:
		sim.sound.emit(LARGE_LOSS_SOUND)
	else:
		sim.sound.emit(LOSS_SOUND)

# CD 0xBCC3..0xBD99: a turn consumes the tick, even on arrival.
func idle_turn(u:Sim.Unit):
	# Classes 0, 3 and 4 turn the body independently from the head.
	if u.has_head: turn_head(u)
	if not u.is_turret and (u.kind>=44 or u.is_flagship or not u.pads.is_empty()): return
	if u.moving or u.turned or not u.course.is_empty():
		u.idle_goal=-1
		return
	if u.idle_goal>=0 and posmod(roundi(u.heading*8/PI),16)!=u.idle_goal:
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

func show_transfer(departure:Rect2,arrival:Rect2):
	transits.append(Transit.new(departure,arrival,Transit.Strip.TELEPORTAL))

func show_fold(departure:Rect2,arrival:Rect2):
	transits.append(Transit.new(departure,arrival,Transit.Strip.FOLD))

func show_droid(launcher:Sim.Unit,droid:Sim.Unit):
	var fx:=Transit.new(droid.bounds,launcher.bounds,Transit.Strip.DROID)
	fx.launcher=launcher
	transits.append(fx)

func show_swap(actor:Rect2,other:Rect2):
	transits.append(Transit.new(actor,other,Transit.Strip.SWITCHER))

func advance_effects():
	for i in range(transits.size()-1,-1,-1):
		transits[i].frame+=1
		var limit:=4 if transits[i].strip==Transit.Strip.FOLD else 9
		if transits[i].frame>limit: transits.remove_at(i)
	destruction.advance()
	advance_lasers()
	for f in flashes:
		f.frame+=1
	flashes=flashes.filter(func(f): return f.frame<=f.last)

func update():
	advance_effects()
	for u in sim.units:
		if not u.alive: continue
		if sim.sector_id and u.owner>1 and u.kind<44 and u.step_size>0:
			check_retreat(u)
		if u.armed_flagship:
			follow(u)
			continue
		if u.kind in Sim.REPAIRS:
			# 0xCE86: an idle computer searches on one draw in ten.
			if u.owner>1 and sim.sector_id and not targets.has(u) and not rescan.erase(u) and sim.rng.randi()%10!=0:
				idle_turn(u)
				continue
			auto_repair(u)
			continue
		if u.kind==LASER:
			idle_turn(u)
			intercept(u)
			continue
		var alien_gun:=armed_switcher(u)
		if not alien_gun and u.kind not in FIXED and u.kind not in GUIDED and u.pads.is_empty():
			idle_turn(u)
			continue
		update_weapon(u,alien_gun)
	fly_fighters()
	fly()
	# Both effects must meet the craft or projectile at its rendered position.
	for beam in beams: scatter_sparks(beam.endpoint())

# Keep search and fire adjacent for each unit. A scan can update
# pursuit even on a tick where this weapon cannot fire.
func update_weapon(u:Sim.Unit,alien_gun:bool):
	if cooling.has(u):
		heat[u]-=1
		if heat[u]<=0: cooling.erase(u)
	if can_auto_pursue(u):
		u.computer_pilot=true
		if u.repath_delay>0: u.repath_delay-=1
	var forced:=rescan.erase(u)
	var preferred:Sim.Unit=pursuit.get(u)
	var explicit_target:=u.owner==0 and hostile(u,preferred) and preferred_in_range(u,preferred)
	# 0xFD28 jumps to the search branch on a miss. It fires on a later tick.
	# Explorer 0xFB24 also returns after a fresh scan (0xF903).
	# Campaign Spreadfire and Rifleman also return via 0xF903 on a miss.
	var delayed_aim:=u.kind==BASE or (u.kind==EXPLORER and not explicit_target)
	var scan_only:=alien_gun or delayed_aim or (sim.sector_id!=0 and not explicit_target and u.kind in [14,15])
	var acquiring:=scan_only and (not targets.has(u) or not in_range(u,targets[u]))
	var scan:=alien_gun or forced or explicit_target or targets.has(u) or sim.rng.randi()%10==0
	var v:Sim.Unit=acquire(u) if scan else null
	follow(u)
	# 0xFB64 and 0x10FAE set the heading after movement. On the first
	# aiming tick only an already aligned weapon can fire.
	var first_aim:=u.pending_aim
	u.pending_aim=acquiring and v!=null and delayed_aim
	if acquiring and v: return
	if not u.pads.is_empty():
		sortie(u,v)
		return
	if not v:
		idle_turn(u)
		return
	aim_and_fire(u,v,first_aim,alien_gun)

func aim_and_fire(u:Sim.Unit,v:Sim.Unit,first_aim:bool,alien_gun:bool):
	u.idle_goal=-1
	if u.kind in [DRIVER,66]:
		if u.kind==66: turn_head(u,sector(v.pos-u.pos))
		fire_driver(u,v)
		return
	var goal:=sector(v.pos-u.pos)
	# Explorer 0xFB24 aims from its lower-left anchor to the target's
	# category-specific offset (0x1220C/0x12254).
	if u.kind==EXPLORER:
		goal=sector(v.aim_anchor()-u.hull_anchor())
	if u.has_head:
		if u.kind in [14,15]:
			turn_head(u,u.head_goal)
		else:
			turn_head(u,goal)
			if u.head_dir!=goal: return
	else:
		if u.course.is_empty() and not first_aim: u.turn_to(goal)
		if posmod(roundi(u.heading*8/PI),16)!=goal: return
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
	if s.target: s.endpoint=s.target.pos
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
		if s.durability<=0: continue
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
				resolve_area(s.pos,s.extra_radius,s.source,s.model)
			continue
		if guide(s):
			resolve_area(s.pos,5,s.source,s.model)
		else:
			# 0x1E061: ROC4 and Missile Base leave a directional puff.
			if s.model in [19,37] and s.ticks>1 and s.ticks%3==1:
				flashes.append(Flash.new(43+s.primary,s.pos))
			active.append(s)
	shots=active

func draw_effects(canvas:CanvasItem,effects:Texture2D,origin:Vector2,scale_factor:float):
	for pool in [shots,visible_fighters,repairs]:
		for shot:Shot in pool:
			if shot is Fighter:
				var size:=46 if shot.source.kind==OMNI else 23
				var facing:int=shot.draw_heading
				var frame:=mini(facing,16-facing)
				var flip:=Vector2(-1,1) if facing>8 else Vector2.ONE
				canvas.draw_set_transform(origin+shot.draw_pos*scale_factor,0,flip*scale_factor)
				canvas.draw_texture_rect_region(CARRIERS,Rect2(-Vector2.ONE*size/2,Vector2.ONE*size),Rect2(frame*size,shot.row,size,size))
				continue
			var tile:=shot.sprite()
			var flip:=Vector2(-1,1) if shot.mirrored() else Vector2.ONE
			canvas.draw_set_transform(origin+shot.pos*scale_factor,0,flip*scale_factor)
			canvas.draw_texture_rect_region(effects,Rect2(-(tile.size/2).floor(),tile.size),tile)
	canvas.draw_set_transform(origin,0,Vector2.ONE*scale_factor)
	for beam in beams:
		canvas.draw_line(beam.start,beam.endpoint(),beam.color,1.0)
	for spark in sparks:
		canvas.draw_texture_rect_region(SPARKS,Rect2(spark.pos-Vector2(11,11),Vector2(23,23)),
				Rect2(spark.frame*23,spark.variant*23,23,23))
	for transit in transits: transit.draw(canvas)
	destruction.draw(canvas)
	for fx in flashes:
		var tile:=fx.sprite()
		canvas.draw_texture_rect_region(effects,Rect2(fx.pos-(tile.size/2).floor(),tile.size),tile)
