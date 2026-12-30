extends RefCounted

# CD 0x942B, relative to the upper left of the hull.
const Kind=preload("kind.gd")
const HEAD_OFFSETS:={Kind.XPLR:Vector2(0,2),Kind.SHIELD_DOC:Vector2.ZERO,Kind.REFLEX_WEAPON:Vector2(0,4),Kind.TECH_DISRUPTOR:Vector2.ZERO,
	Kind.EMP_LAUNCHER:Vector2.ZERO,Kind.PENETRATOR:Vector2(0,5),Kind.DROID_LAUNCHER:Vector2.ZERO,Kind.SPREADFIRE:Vector2.ZERO,Kind.RIFLEMAN:Vector2.ZERO,
	Kind.POINT_LASER:Vector2.ZERO,Kind.FOLDSPACER:Vector2(24,0)}
const STATION_FRAMES:={Kind.TELEPORTAL:8,Kind.BOMB:3,Kind.OMNI_FIGHTER:3,Kind.TARGET:3}
# Pad coordinates from the DOS lower-left anchor, converted to sprite centres.
const PADS:={
	Kind.DISRUPTOR_CARRIER:[Vector2(7,-22),Vector2(34,-8),Vector2(63,-22)],
	Kind.NOM_CARRIER:[Vector2(7,-19),Vector2(35,-6),Vector2(65,-18)],
	Kind.OBLITERATI:[Vector2(9,-23),Vector2(35,-8),Vector2(66,-22)],
	Kind.INFIL_CARRIER:[Vector2(10,-24),Vector2(35,-10),Vector2(65,-24)],
	Kind.OMNI_FIGHTER:[Vector2(0,-20)]
}
class Pad:
	var offset:Vector2
	var frame:=0
	var deck_frame:=-1
	var ticks:=0
	var away:=false
	var last:int
	func _init(anchor:Vector2,omni:bool):
		offset=anchor if omni else anchor-Vector2(34.5,-11.5)
		last=7 if omni else 15

const CELL := 24
const NO_CELL := Vector2i(-1,-1)
const GRID := Vector2i(160,120)
const WORLD := Vector2(GRID) * CELL
const FINISH := Vector2(17.5,105.5) * CELL
const SHIP := Vector2(46,46)
const PASS := Vector2(49*CELL+23,29*CELL)
const BLOCKADE := Vector2(60*CELL+23,79*CELL)
const NAMES := {
	Kind.MOTHERSHIP:"Материнский корабль", Kind.EXPLORER:"Разведчик", Kind.TERRAN_BASE:"База землян", Kind.ACADEMY:"Академия",
	Kind.MISSILE_BASE:"Ракетная база", Kind.TELEPORTAL:"Телепорт", Kind.PROGRAMMING:"Университет"
}
const State=preload("ship_state.gd")
const REPAIRS:={Kind.SHIELD_DOC:State.System.SHIELD,Kind.ENGINE_REPAIR:State.System.ENGINE,
	Kind.RE_MASTER:State.System.CONTROL,Kind.TECH_REPAIR:State.System.TECH}
# CD 1.0, 0x315EA: normal speed waits for a 50 ms loop.
const STEP_HZ:=20.0
const STEP_DT:=1.0/STEP_HZ
enum Wave { GREEN, SHIELD, ENGINE, TECH, CONTROL, LEVEL }

class Unit extends "res://scripts/ship_state.gd":
	var pos: Vector2
	var title: String
	var course := PackedVector2Array()
	var waiting := 0
	var previous_cell:=Vector2.INF
	var turned:=false
	var pending_aim:=false
	var convoy := false
	var close_attack:=false
	var attack_delay:=0
	# Weapon state. Links to other units stay in Combat: two ships that
	# target each other would otherwise never be freed.
	var heat:=0
	var cooling:=false
	var rescan:=false
	var goal_cell:=NO_CELL
	# A computer ship follows the bends of the CD route one at a time.
	# INF means no navigation goal.
	var nav_goal:=Vector2.INF
	var bends:Array[Vector2]=[]
	# Movement.pilot plans the route on the ship's own turn.
	var uncharted:=false
	var moving := false
	# CD 0xBBDF..0xBC9D commits the destination before 0xACB3
	# interpolates the sprite. A new order starts at that same cell.
	var committed_pos:Vector2:
		get: return course[0] if moving and not course.is_empty() else pos
	var reserved: Rect2:
		get: return Rect2(committed_pos-frame.size/2,frame.size)

	# The route appears only once the order delay has run out.
	var under_way:bool:
		get: return nav_goal.is_finite() or not course.is_empty()

	# Where the ship is heading, even if the planned route stops short.
	var destination:Vector2:
		get:
			if nav_goal.is_finite(): return nav_goal
			return pos if course.is_empty() else course[-1]

	func hull_anchor() -> Vector2:
		return pos+Vector2(-frame.size.x,frame.size.y)/2

	func aim_anchor() -> Vector2:
		var offset:=((frame.size/23).round()-Vector2.ONE)*12
		return hull_anchor()+Vector2(offset.x,-offset.y)

	# 0xB6B1 counts failed steps both en route and while awaiting a school path.
	enum Wait { BLOCKED, RETRY, EXPIRED }

	func record_wait() -> Wait:
		waiting+=1
		if waiting>=100:
			waiting=0
			return Wait.EXPIRED
		return Wait.RETRY if waiting in [15,80] else Wait.BLOCKED

	# A combat pause preserves the wait counter. Cancellation resets it.
	func forget_goal():
		nav_goal=Vector2.INF
		uncharted=false
		bends.clear()

	func keep_reserved_step():
		forget_goal()
		course.resize(1 if moving and not course.is_empty() else 0)

	func stop_after_step():
		keep_reserved_step()
		if course.is_empty(): moving=false
		waiting=0
	# CD +0x84: sixteen sectors, clockwise from north. Saves store the angle.
	var facing:=0
	var heading:float:
		get: return facing*PI/8
		set(value): facing=posmod(roundi(value*8/PI),16)
	var idle_goal:=-1
	var head_dir:=0
	var head_goal:=0
	var has_head:bool:
		get: return kind in HEAD_OFFSETS
	var sight_cell:=Vector2i(-1,-1)
	var sight_radius:=-1
	var payload:Unit
	var pads:Array[Pad]=[]
	var hull_frame:=0
	var hull_goal:=0
	var next_hull_frame:=0
	var station_frame:=0
	var is_turret:bool:
		get: return kind in Kind.TURRETS

	func turn_to(goal:int):
		# 0xBCC3: clockwise on an exact half-turn, including sector wrap.
		if turned: return
		var diff:=posmod(goal-facing,16)
		if diff!=0: facing=posmod(facing+(1 if diff<=8 else -1),16)
		turned=diff!=0

	# CD +0x94..+0xA8. Animations overlap, but an active slot cannot restart.
	var wave_start:=PackedInt32Array([-8,-8,-8,-8,-8,-8])

	func wave_frame(channel:int,now:float) -> int:
		var age:=roundi(now*STEP_HZ)-wave_start[channel]
		return age if age>=0 and age<8 else -1

	func start_wave(channel:int,now:float):
		if kind==Kind.PACK or kind>=Kind.SCHOOL: return
		if wave_frame(channel,now)<0: wave_start[channel]=roundi(now*STEP_HZ)

	func wave_bounds() -> Rect2:
		if frame.size.x==92: return Rect2(bounds.position+Vector2(24,0),SHIP)
		return bounds

	var objective:=false
	var sector_row:=-1
	var home:=Vector2.ZERO
	var retreat_issued:=false
	var home_pending:=false
	var towers_built:=0
	var credited:=false
	var bay_frame:=0
	var bay_goal:=0
	var shuttles:Array[Shuttle]=[]
	var rally:=Vector2i.ZERO
	var refresh_order:=false
	var academy_target:Unit
	var academy_goal:=Vector2i(-1,-1)
	var computer_pilot:=false
	var navigating: bool:
		get: return mobile or (computer_pilot and alive)
	var mobile: bool:
		get: return alive and owner==0 and is_ship
	# CD 0x1A6B5: Cloaker remains visible on the battlefield.
	var on_minimap:bool:
		get: return kind!=Kind.PACK and (kind!=Kind.CLOAKER or owner==0)
	var can_attack:bool:
		get: return mobile and (not is_flagship or armed_flagship) and kind not in REPAIRS and kind not in [Kind.DROID_LAUNCHER,Kind.POINT_LASER,Kind.SWITCHER]
	var speed: float:
		get: return step_size * STEP_HZ / divisor(System.ENGINE)
	var frame: Rect2
	var bounds: Rect2:
		get: return Rect2(pos-frame.size*0.5,frame.size)
	# Where rounds are sent, on the whole pixel grid of the CD. The centre of
	# a 23 pixel hull lies between pixels, and a round half a pixel off can
	# circle its point for ever. Rounds are drawn 11 pixels off their corner.
	var aim: Vector2:
		get: return aim_anchor()+Vector2(11,-11)

signal pulse(pos:Vector2, color:Color)
signal notice(msg:String)
# A field effect names its place. Interface effects pass Vector2.INF.
signal sound(fx:int,at:Vector2)
signal voice(fx:int)

var nav:AStarGrid2D:
	get: return paths.nav
var terrain_solid := {}
var explored:=PackedByteArray()
# Append only, at most GRID.x * GRID.y entries. Lets each view catch up
# after a pause without scanning the entire map every frame.
var discoveries:=PackedInt32Array()
var fog_enabled:=true
const FOG_EDGES:=[0,4,5,6,2,4,7,6,3,9,3,9,8,9,8,9]

const Paths=preload("simulation/paths.gd")
const Movement=preload("simulation/movement.gd")
const Formation=preload("simulation/formation.gd")
const Construction=preload("simulation/construction.gd")
const Commands=preload("simulation/commands.gd")
const Training=preload("simulation/training.gd")
const Mining=preload("simulation/mining.gd")

var paths:=Paths.new(self)
var movement:=Movement.new(self,paths)
var formation:=Formation.new(self,paths)
var construction:=Construction.new(self)
var commands:=Commands.new(self)
var training:=Training.new(self)
var mining:=Mining.new(self)

const Combat=preload("combat.gd")
const EnemyAI=preload("enemy_ai.gd")
var battle:Combat
var enemy_ai:EnemyAI
var data: Dictionary
var units: Array[Unit] = []
var selected: Array[Unit] = []
const GROUP_COUNT:=4
var control_groups:Array[Array]=[[],[],[],[]]
var explorers: Array[Unit] = []
var mother: Unit
var finished:bool:
	get: return campaign_won or (mother!=null and not mother.alive)
var academy: Unit
# Retain the size and animation clock of a pickup while it is in transit.
class Deposit:
	var code:int
	var quantity:int
	var period:int
	var phase:int
	var fragment:bool:
		get: return code==106 and quantity==3 # CD effect 117

var resources:Dictionary[Vector2,Deposit]={}
var mineral_rng:=RandomNumberGenerator.new()
var time := 0.0
const Research = preload("research.gd")
const Fx=preload("fx.gd")
const SCHOOL_CAP := State.SCHOOL_CAP
var ship_stats:Array
var step_fraction:=0.0
var rng:=RandomNumberGenerator.new()
var research := {}
var terran:Research:
	get: return research[Research.TERRAN]
var computron:Research:
	get: return research[Research.COMPUTRON]
var schools:Array[Unit]=[]
var packs := 0
# COSTSTAT and BASIC use Solinite, gas, asteroids, plasma, crystals.
const MATERIALS:=[106,104,102,105,103]
const CAPACITY:=15
static func is_facility(kind:int) -> bool:
	return kind>=Kind.SCHOOL and kind!=Kind.FOLDSPACER

static func is_unit_order(id:int) -> bool:
	return id>=0 and id<64 and Kind.is_ship(Research.kind_for(id))

var stock:Dictionary={}
var production:=0
var charge_ticks:=0
var last_built:Unit
var crystals: int:
	get: return stock[103]
const BAY_LAUNCH:=7
const BAY_FULL:=15
var bay_frame:int:
	get: return mother.bay_frame
	set(value): mother.bay_frame=value
var bay_goal:int:
	get: return mother.bay_goal
	set(value): mother.bay_goal=value

class Guided:
	var pos:Vector2
	var direction:Vector2
	var primary:int
	var secondary:int
	var speed:int
	var locked:=false

class Shuttle extends Guided:
	var sample:Vector2
	var cargo:Deposit
	var cargo_offset:Vector2

var shuttles:Array[Shuttle]:
	get: return mother.shuttles

var sector_id:=0
var gates:Dictionary={}
var lock_open:=false
var jump_to:=0
var completed:Array=[]
var reward_at:=-1.0
const END_CHECKS:=102
var victory_ticks:=0
var finale_pending:bool:
	get: return sector_id==57 and victory_ticks<END_CHECKS and (57 in completed or goal_reached())
var campaign_won:=false
# INTCAMP4: hostile flagships, ships, stations destroyed, then ships and stations built.
var campaign_stats:=PackedInt32Array([0,0,0,0,0])
var briefing:Dictionary={}
# Race order is Computron, Nomad, Triumverite, Terran.
const RECRUIT_SECTORS:=[24,42,22,43]
const SALVAGE_SECTORS:=[45,41,25,44]
const REGEN_SECTORS:={30:State.System.ENGINE,53:State.System.TECH,13:State.System.CONTROL}

# CD 0x2CA3C..0x2CCFC. Apply absolute upgrades on unlock and after loading
# old checkpoints. The periodic repair also restores permanent damage.
func apply_upgrades():
	if 37 in completed: mother.stats[9]=3
	if 67 in completed: mother.stats[28]=16
	if 66 in completed: mother.stats[10]=480
	if 48 in completed:
		mother.armed_flagship=true
		mother.stats[11]=37
		for i in 4: mother.stats[12+i]=[4,5,3,2][i]
	if sector_id in completed:
		data.hints[0]={"title":"Сектор %d выполнен"%sector_id,"text":briefing.reward}
	elif (sector_id==21 and 33 not in completed) or (sector_id==38 and 36 not in completed):
		# CD 0x39239 and 0x3926D reveal the solution only after finding the clue.
		data.hints[0].text="Открой гиперзамок. Найди подсказку в секторе %d."%(33 if sector_id==21 else 36)
	update_exploration()

func regenerate():
	for id in REGEN_SECTORS:
		if id not in completed: continue
		var system:int=REGEN_SECTORS[id]
		mother.maximum[system]=mini(100,mother.maximum[system]+1)
		mother.full[system]=maxi(mother.full[system],mother.maximum[system])
		mother.hp[system]=mini(mother.maximum[system],mother.hp[system]+1)
	if 10 in completed: mother.readiness=mini(State.READY,mother.readiness+1)

# CD 0x7A69..0x7D8C: production only. Preplaced hulls keep their CAMP stats.
func recruit_level(kind:int) -> int:
	if Kind.is_ship(kind) and kind not in Kind.FLAGSHIPS and RECRUIT_SECTORS[Kind.race(kind)] in completed: return 4
	return 1

func _init(number:=0,entry:=Vector2i(-1,-1),seed_value:=0):
	sector_id=number
	if sector_id: mineral_rng.seed=seed_value
	for kind in Research.PANEL: research[kind]=Research.new(kind)
	for branch:Research in research.values():
		branch.next_slots=research[branch.next_university].slots
	ship_stats=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/ship_stats.json"))
	data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/basic.json"))
	if sector_id:
		data.merge(JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/camp%d.json"%sector_id)),true)
		briefing=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))[str(sector_id)]
		enemy_ai=EnemyAI.new(data.enemy_plans)
		find_gates()
	for i in MATERIALS.size(): stock[MATERIALS[i]]=int(data.initial[i])
	production=int(data.initial[5])
	explored.resize(GRID.x*GRID.y)
	paths.setup_grid()
	mining.seed_deposits()
	for o in data.objects:
		var kind:=int(o.type)
		var u := spawn(kind, int(o.owner), Vector2(o.x,o.y)*CELL, model_name(kind) if sector_id else o.name, o.raw)
		# DOS anchors the left edge at the column and the bottom at row*24+23.
		u.pos += Vector2(u.frame.size.x*0.5,23-u.frame.size.y*0.5)
		u.home=u.pos
		# CD 0x3912F: flagged hostiles except the third faction's Switchers.
		u.objective=sector_id!=0 and u.campaign_tag<-1 and u.owner>1 and not (kind==Kind.SWITCHER and u.owner==3)
		if u.kind==Kind.MOTHERSHIP and u.owner==0:
			mother=u
			if entry.x>=0: mother.pos=Vector2(entry)*CELL+nav.offset
		if u.kind == Kind.ACADEMY: academy = u
		if u.kind in Kind.SCOUTS and u.owner==0: explorers.append(u)
	paths.rebuild()
	update_exploration()
	selected.assign([mother])
	battle=Combat.new(self)

static func model_name(kind:int) -> String:
	for order_id in 64:
		if Research.kind_for(order_id)==kind:
			return Research.PANEL[Kind.SCHOOL+floori(order_id/16.0)][order_id%16]
	return NAMES.get(kind,"Корабль")

func find_gates():
	for x in GRID.x:
		if int(data.terrain[0][x])==6235: gates[Vector2i(x+1,1)]=sector_id-10
		if int(data.terrain[-1][x])==6240: gates[Vector2i(x+1,119)]=sector_id+10
	for y in GRID.y:
		if int(data.terrain[y][0])==6230: gates[Vector2i(0,y+2)]=sector_id-1
		if int(data.terrain[y][-1])==6225: gates[Vector2i(158,y+2)]=sector_id+1

func unlock():
	lock_open=true
	if sector_id==21: gates[Vector2i(0,102)]=20
	if sector_id==38: gates[Vector2i(126,119)]=48

func goal_reached() -> bool:
	if sector_id in [21,38]: return lock_open
	return not units.any(func(u): return u.objective and u.owner>1 and u.alive)

const FLAGSHIP_LOCK:=Vector2i(126,117)
const DROID_LOCK:=Vector2i(2,102)

func exact_arrival(u:Unit,cell:Vector2i) -> bool:
	if not sector_id: return false
	if u==mother: return gate_at(cell)!=0 or (sector_id==38 and cell==FLAGSHIP_LOCK)
	return sector_id==21 and u.kind==Kind.BOMB_DROID and cell==DROID_LOCK

func check_gates():
	var cell:=cell_at(mother.pos)
	if not lock_open and sector_id in [21,38]:
		if sector_id==38 and cell==FLAGSHIP_LOCK: unlock()
		if sector_id==21:
			for u in units:
				if u.kind==Kind.BOMB_DROID and u.owner==0 and cell_at(u.pos)==DROID_LOCK:
					unlock()
					# CD 0xEC35: the lock takes the droid with it.
					u.hp[State.System.SHIELD]=-100
					remove_unit(u)
					break
	if sector_id not in completed and goal_reached():
		completed.append(sector_id)
		apply_upgrades()
		# The modal report stops the mixer and freezes all visual effects.
		if sector_id!=57:
			reward_at=time+battle.fx.destruction.remaining_ticks()*STEP_DT

	# CD 0x16ED1 precedes 0x16FC9. Loss and victory share 0xFA4C.
	# Whichever check reaches 102 first ends the solo campaign.
	if sector_id==57 and 57 in completed:
		if not mother.alive:
			victory_ticks+=1
			if victory_ticks>=END_CHECKS: return
		victory_ticks+=1
		campaign_won=victory_ticks>=END_CHECKS
		if campaign_won or not mother.alive: return

	var dest:=gate_at(cell)
	if dest: jump_to=dest

func gate_at(cell:Vector2i) -> int:
	for gate:Vector2i in gates:
		var delta:=cell-gate
		var vertical:=absi(int(gates[gate])-sector_id)==10
		var along:=delta.x if vertical else delta.y
		var across:=delta.y if vertical else delta.x
		if across==0 and along>=-1 and along<=2:
			return gates[gate]
	return 0

func cell_at(p:Vector2) -> Vector2i:
	return Vector2i(((p-nav.offset)/CELL).round())

func spawn(kind:int, owner:int, pos:Vector2, label:String, record:Array=[],rank:=1) -> Unit:
	var u := Unit.new()
	u.pos = pos
	u.home=pos
	# 0x28E41 stores the zero-based rank alongside the custom CAMP stats.
	if sector_id and not record.is_empty(): rank=int(record[37])+1
	u.configure(kind,owner,ship_stats[kind],record,rank)
	u.title = NAMES.get(kind,label.replace("_"," "))
	var sprite:Array = data.sprites[str(kind)]
	u.frame = Rect2(0,sprite[0],sprite[1],sprite[2])
	if sector_id and not record.is_empty(): u.campaign_tag=int(record[38])
	if owner==3 and data.has("sector_sprites"):
		u.sector_row=int(data.sector_sprites.get(str(kind),-1))
	if kind==Kind.PACK: u.hull_frame=mineral_rng.randi_range(0,15) # CD 0x289D3
	if kind in PADS:
		for anchor in PADS[kind]: u.pads.append(Pad.new(anchor,kind==Kind.OMNI_FIGHTER))
	units.append(u)
	if owner==0 and kind in research: schools.append(u)
	return u

func owned(kind:int) -> Unit:
	for u in units:
		if u.owner==0 and u.kind==kind and u.alive: return u
	return null
func occupied(area:Rect2,ignore:Array=[]) -> bool:
	if not Rect2(Vector2.ZERO,WORLD).encloses(area): return true
	var first:=Vector2i((area.position/CELL).floor())
	var last:=Vector2i(((area.end-Vector2.ONE*.01)/CELL).floor())
	for x in range(first.x,last.x+1):
		for y in range(first.y,last.y+1):
			if Vector2i(x,y) in terrain_solid: return true
	for u in units:
		if u not in ignore and area.intersects(u.reserved): return true
	return false

func is_explored(cell:Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO,GRID).has_point(cell) and explored[cell.y*GRID.x+cell.x]!=0

# CD 0x55D7 uses only the four orthogonal neighbours. Outside the
# field there is no neighbour, so no artificial border is added.
func fog_tile(cell:Vector2i) -> int:
	if not is_explored(cell): return 1
	var mask:=0
	var i:=cell.y*GRID.x+cell.x
	if cell.y>0 and not explored[i-GRID.x]: mask|=1
	if cell.x<GRID.x-1 and not explored[i+1]: mask|=2
	if cell.y<GRID.y-1 and not explored[i+GRID.x]: mask|=4
	if cell.x>0 and not explored[i-1]: mask|=8
	return FOG_EDGES[mask]

func known_unit(u:Unit) -> bool:
	if not fog_enabled or u.owner==0: return true
	var first:=Vector2i((u.bounds.position/CELL).floor()).max(Vector2i.ZERO)
	var last:=Vector2i((u.bounds.end/CELL).ceil()).min(GRID)
	for y in range(first.y,last.y):
		for x in range(first.x,last.x):
			if explored[y*GRID.x+x]: return true
	return false

# 0x18698..0x18B46. Mark a circle in tile coordinates, centred on
# the footprint. A cell stays explored after the scout has left.
func update_exploration():
	for u in units:
		if u.owner!=0 or not u.alive or u.kind==Kind.PACK: continue
		var cell:=Vector2i((u.pos/CELL).floor() if u.frame.size.x==23 else (u.pos/CELL).round())
		var radius:=u.stats[28]
		if u.sight_cell==cell and u.sight_radius==radius: continue
		u.sight_cell=cell
		u.sight_radius=radius
		var center:=Vector2(cell)-Vector2.ONE*0.5
		# Class 3 uses the same (+0.5,-0.5) from the lower-left
		# anchor as a two-cell hull (0x187F3).
		if u.frame.size.x==23: center=Vector2(cell)+Vector2(0.5,-0.5)
		for y in range(maxi(0,cell.y-radius-1),mini(GRID.y,cell.y+radius+2)):
			for x in range(maxi(0,cell.x-radius-1),mini(GRID.x,cell.x+radius+2)):
				if center.distance_squared_to(Vector2(x,y))<=radius*radius:
					var index:=y*GRID.x+x
					if explored[index]: continue
					explored[index]=1
					discoveries.append(index)
	if not selected.is_empty() and not known_unit(selected[0]): selected.clear()

func find_type(kind:int) -> Unit:
	for u in units:
		if u.kind == kind: return u
	return null

func best_level() -> int:
	var high := 1
	for u in explorers: high = maxi(high,u.level)
	return high

# Called once for each confirmed contact. Tests may supply a resolved effect.
func credit(source:Unit):
	if finished or not source or source not in units or not source.alive: return
	if source.is_flagship and not source.armed_flagship: return
	if source.gain_credit():
		source.start_wave(Wave.LEVEL,time)
		if source.owner==0: sound.emit(Fx.LEVEL,source.pos) # 0x142FF

func contact(source:Unit, victim:Unit, effect:=PackedInt32Array(),point:=Vector2.INF):
	if finished or source not in units or victim not in units: return
	if (source.is_flagship and not source.armed_flagship) or not source.alive or not victim.alive: return
	credit(source)
	if effect.is_empty():
		effect=source.roll_effect(rng)
		# 0x15E7B: all four scout types add 25 to the rolled shield hit.
		if victim.kind==Kind.PACK and source.kind in Kind.SCOUTS: effect[0]+=25
		if source.kind==Kind.NUKER and victim.is_building: effect[0]+=10
		if victim.is_droid:
			if source.kind==Kind.SPECIAL_OPS: effect[0]+=10
			if source.kind==Kind.EMP_LAUNCHER: effect[4]+=10 # CD 0x15E6A
		if source.kind==Kind.DEVASTATOR and victim.owner==source.owner and victim.kind!=Kind.TARGET:
			effect=PackedInt32Array([0,0,0,0,0,0,0,-1]) # CD 0x15EB2
	resolve_effect(victim,effect,source.owner,point,source)

# CD 0x163BF. Any repair takes precedence, including repairs to a limit.
# Ties in current damage favour the earlier subsystem.
static func impact_wave(victim:Unit,effect:PackedInt32Array) -> int:
	var damage:=victim.shield_damage(effect)
	var channel:=Wave.SHIELD
	for i in effect.size():
		if effect[i]<0: return Wave.GREEN
		if i%2==0 and effect[i]>damage:
			damage=effect[i]
			channel=Wave.SHIELD+(i>>1)
	return channel

func resolve_effect(victim:Unit,effect:PackedInt32Array,owner:int,point:=Vector2.INF,source:Unit=null):
	if victim not in units or not victim.alive: return
	var previous:=victim.owner
	var channel:=impact_wave(victim,effect)
	victim.start_wave(channel,time)
	battle.fx.scatter_sparks(victim.pos if point==Vector2.INF else point,channel)
	victim.apply_effect(effect,owner)
	# CD +0x21D keeps the side of the last hit for the loss counters.
	if owner>=0: victim.credited=owner==0 and previous>1
	if victim.owner==previous: return
	detach(victim)
	# 0x162EE changes allegiance in place. The pending step and the old
	# destination survive until a hit response or a new order replaces them.
	if not source: victim.stop_after_step()
	if victim.payload: victim.payload.owner=victim.owner # CD 0x162EE
	if victim.mobile and victim.kind in Kind.SCOUTS: explorers.append(victim)
	# CD 0x1639B assigns the capturing ship or station as the movement target.
	if source and victim.is_ship and victim.step_size>0:
		victim.computer_pilot=victim.owner!=0
		battle.set_pursuit(victim,source,cell_at(victim.destination))

# Shared by capture and removal: nothing may keep an order for the old side.
func detach(victim:Unit):
	battle.forget(victim)
	battle.remove_target(victim)
	if victim.campaign_tag>0: victim.campaign_tag=-1
	victim.retreat_issued=false
	victim.home_pending=false
	victim.computer_pilot=false
	victim.academy_target=null
	victim.waiting=0
	victim.convoy=false
	commands.remove_from_groups(victim)
	selected.erase(victim)
	explorers.erase(victim)
	schools.erase(victim)

# CD 0x143E0: hulls without shields leave, the rest charge by one tick.
# Runs after the flight of projectiles and before their impacts.
func settle_units():
	for u in units.duplicate():
		if u.hp[State.System.SHIELD]<=0: remove_unit(u)
		elif u.kind!=Kind.PACK and u.readiness<State.READY: u.recharge(rng.randi())

func remove_unit(victim:Unit):
	victim.alive=false
	detach(victim)
	victim.forget_goal()
	victim.course.clear()
	victim.moving=false
	if sector_id and victim.credited and victim.kind!=Kind.PACK:
		campaign_stats[0 if victim.is_flagship else (1 if victim.is_ship else 2)]+=1
	battle.fx.destruction.spawn(victim.kind,victim.owner,victim.bounds)
	battle.loss_feedback(victim)
	units.erase(victim)
	if victim.kind==Kind.PACK:
		mining.scatter(victim.pos)
		packs+=1
	else:
		mining.drop_salvage(victim)
	if victim==mother:
		shuttles.clear()
		selected.clear()
		sound.emit(Fx.FLAGSHIP_LOST,victim.pos)
	# Grids hold buildings and solinite only. Ships and captures leave them intact.
	if not victim.is_ship: paths.rebuild()
	if victim.kind==Kind.BOMB_DROID and victim.hp[State.System.TECH]>0: battle.droid_blast(victim)

func step_units():
	movement.begin_step()
	for i in units.size():
		var u:=units[i]
		u.turned=false
		if u.kind==Kind.PACK:
			# 0x8816..0x8847: two increments, then reset (15 goes to 0).
			u.hull_frame+=2
			if u.hull_frame>15: u.hull_frame=0
			continue
		# CD 0x8A17 draws both halves before 0x8A97 advances the hull.
		if not u.pads.is_empty() and u.kind!=Kind.OMNI_FIGHTER:
			u.hull_frame=u.next_hull_frame
			u.next_hull_frame+=signi(u.hull_goal-u.next_hull_frame)
			u.hull_goal=2-u.hull_goal
		# CD 0x8C97: advance once per tick, independent of charge and targeting.
		if u.kind in STATION_FRAMES:
			u.station_frame=(u.station_frame+1)%STATION_FRAMES[u.kind]
		# CD +0x168: the pause after an order or a hit, counted at 0xB05F
		# before planning and during a reserved step too.
		if u.attack_delay>0: u.attack_delay-=1
		if u.navigating:
			if battle and battle.pursuit.has(u):
				battle.refresh_capture(u)
				battle.guide_pursuit(u)
				if battle.holds(u): continue
			movement.move_ship(u,i)
	movement.end_step()

func tick(dt:float):
	if campaign_won or (finished and not finale_pending and not battle.fx.destruction.active()): return
	step_fraction+=dt*STEP_HZ
	var steps:=floori(step_fraction+0.000001)
	step_fraction-=steps
	for i in steps:
		if finished:
			if not battle.fx.destruction.active() and not finale_pending: break
			battle.fx.advance()
			if finale_pending:
				check_gates()
				if campaign_won: break
		else:
			step_mission()
			if jump_to or campaign_won: break

# The CD loop runs exploration (0x186BC), guns (0xCB78), flight (0x1EB17),
# removal and charging, impacts, production (all 0x143E0), the computer
# (0x1AAA0) and movement (0xAE58). A step here starts at the computer.
func step_mission():
	time+=STEP_DT
	if sector_id:
		regenerate()
		enemy_ai.step(self)
	step_units()
	update_exploration()
	if battle:
		battle.update()
		if finished:
			if finale_pending: check_gates()
			return
	construction.charge()
	if sector_id: check_gates()
