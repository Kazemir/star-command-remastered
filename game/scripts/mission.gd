extends RefCounted

const PACK:=44
# CD 0x942B, relative to the upper left of the hull.
const HEAD_OFFSETS:={0:Vector2(0,2),1:Vector2.ZERO,2:Vector2(0,4),3:Vector2.ZERO,
	4:Vector2.ZERO,5:Vector2(0,5),13:Vector2.ZERO,14:Vector2.ZERO,15:Vector2.ZERO,
	16:Vector2.ZERO,66:Vector2(24,0)}
const STATION_FRAMES:={54:8,55:3,56:3,57:3}
# Pad coordinates from the DOS lower-left anchor, converted to sprite centres.
const PADS:={
	7:[Vector2(7,-22),Vector2(34,-8),Vector2(63,-22)],
	18:[Vector2(7,-19),Vector2(35,-6),Vector2(65,-18)],
	29:[Vector2(9,-23),Vector2(35,-8),Vector2(66,-22)],
	40:[Vector2(10,-24),Vector2(35,-10),Vector2(65,-24)],
	56:[Vector2(0,-20)]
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

const SCOUTS:=[0,11,22,33]
const CELL := 24
const GRID := Vector2i(160,120)
const WORLD := Vector2(GRID) * CELL
const FINISH := Vector2(17.5,105.5) * CELL
const SHIP := Vector2(46,46)
const PASS := Vector2(49*CELL+23,29*CELL)
const BLOCKADE := Vector2(60*CELL+23,79*CELL)
const NAMES := {
	6:"Материнский корабль", 33:"Разведчик", 73:"База землян", 61:"Академия",
	53:"Ракетная база", 54:"Телепорт", 58:"Университет"
}
const State=preload("ship_state.gd")
const REPAIRS:={1:State.System.SHIELD,12:State.System.ENGINE,23:State.System.CONTROL,34:State.System.TECH}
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
	var convoy := false
	var close_attack:=false
	var moving := false
	var reserved: Rect2:
		get:
			if not moving or course.is_empty(): return bounds
			return bounds.merge(Rect2(course[0]-frame.size/2,frame.size))
	var heading := 0.0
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
		get: return kind>=50 and kind<=53

	func turn_to(goal:int):
		# 0xBCC3: clockwise on an exact half-turn, including sector wrap.
		if turned: return
		var current:=posmod(roundi(heading*8/PI),16)
		var diff:=posmod(goal-current,16)
		if diff!=0: current=posmod(current+(1 if diff<=8 else -1),16)
		heading=current*PI/8
		turned=diff!=0

	# CD +0x94..+0xA8. Animations overlap, but an active slot cannot restart.
	var wave_start:=PackedInt32Array([-8,-8,-8,-8,-8,-8])

	func wave_frame(channel:int,now:float) -> int:
		var age:=roundi(now*STEP_HZ)-wave_start[channel]
		return age if age>=0 and age<8 else -1

	func start_wave(channel:int,now:float):
		if kind==PACK or kind>=58: return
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
	var bay_frame:=0
	var bay_goal:=0
	var shuttles:Array[Shuttle]=[]
	var rally:=Vector2i.ZERO
	var refresh_order:=false
	var computer_pilot:=false
	var repath_delay:=0
	var navigating: bool:
		get: return mobile or (computer_pilot and alive)
	var mobile: bool:
		get: return alive and owner==0 and kind<44 and kind%11!=8
	# CD 0x1A6B5: Cloaker remains visible on the battlefield.
	var on_minimap:bool:
		get: return kind!=PACK and (kind!=25 or owner==0)
	var can_attack:bool:
		get: return mobile and (not is_flagship or armed_flagship) and kind not in REPAIRS and kind not in [13,16,35]
	var speed: float:
		get: return step_size * STEP_HZ / divisor(System.ENGINE)
	var frame: Rect2
	var bounds: Rect2:
		get: return Rect2(pos-frame.size*0.5,frame.size)

signal pulse(pos:Vector2, color:Color)
signal notice(msg:String)
signal sound(index:int)
signal voice(fx:int)

var nav := AStarGrid2D.new()
var terrain_solid := {}
var explored:=PackedByteArray()
# Append only, at most GRID.x * GRID.y entries. Lets each view catch up
# after a pause without scanning the entire map every frame.
var discoveries:=PackedInt32Array()
var fog_enabled:=true
const FOG_EDGES:=[0,4,5,6,2,4,7,6,3,9,3,9,8,9,8,9]
var regions := {}
var pursuit_grids:Dictionary={}
const DOORS:=[Vector2i(0,-4),Vector2i(1,-4),Vector2i(2,-4),Vector2i(2,-3),
	Vector2i(2,-2),Vector2i(2,-1),Vector2i(2,0),Vector2i(2,1),
	Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),
	Vector2i(-1,-1),Vector2i(-1,-2),Vector2i(-1,-3),Vector2i(-1,-4)]
# CD 0x12D62 scans clockwise from the middle of the north wall.
# The carrier scan stops after 32 checks, partway along the top edge.
static func base_doors(left:int) -> Array[Vector2i]:
	var doors:Array[Vector2i]=[]
	for x in range(2,6): doors.append(Vector2i(x,-6))
	for y in range(-6,2): doors.append(Vector2i(6,y))
	for x in range(6,left,-1): doors.append(Vector2i(x,2))
	for y in range(2,-6,-1): doors.append(Vector2i(left,y))
	for x in range(left,left+2): doors.append(Vector2i(x,-6))
	if left==-2: doors.append_array([Vector2i(0,-6),Vector2i(1,-6)])
	return doors

static var ship_doors:=base_doors(-2)
static var carrier_doors:=base_doors(-4)
var battle
var enemy_ai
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
const SCHOOL_CAP := State.SCHOOL_CAP
var ship_stats:Array
var step_fraction:=0.0
var rng:=RandomNumberGenerator.new()
const PULSE_INTERVAL := (State.READY + 30)*STEP_DT
# Mixer indices. CD 0x179CC plays FX-060 for units and FX-066 for buildings.
const UNIT_BUILT_SOUND:=56
const STATION_BUILT_SOUND:=57
const ABILITY_SOUNDS:=[STATION_BUILT_SOUND,58,59,60]
const LEARN_SOUND := 5
const LEVEL_SOUND := 6
const TECH_SOUND := {61:7,58:8,59:9,60:10}
var next_training := 0.25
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
	return (kind>=58 and kind<=65) or (kind>=67 and kind<=73)

static func is_unit_order(id:int) -> bool:
	return id>=0 and id<64 and Research.kind_for(id)<44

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
var victory_ticks:=0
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
		mother.hp[system]=mini(mother.maximum[system],mother.hp[system]+1)
	if 10 in completed: mother.readiness=mini(State.READY,mother.readiness+1)

# CD 0x7A69..0x7D8C: production only. Preplaced hulls keep their CAMP stats.
func recruit_level(kind:int) -> int:
	if kind<44 and kind%11!=6 and RECRUIT_SECTORS[floori(kind/11.0)] in completed: return 4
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
		enemy_ai=load("res://scripts/enemy_ai.gd").new(data.enemy_plans)
		find_gates()
	for i in MATERIALS.size(): stock[MATERIALS[i]]=int(data.initial[i])
	production=int(data.initial[5])
	explored.resize(GRID.x*GRID.y)
	nav.region = Rect2i(Vector2i.ZERO, GRID)
	nav.cell_size = Vector2.ONE * CELL
	# A 46x46 ship spans two cells. Keep route endpoints on the same
	# lattice as the DOS spawn positions, including after teleportation.
	nav.offset = Vector2(23,0)
	# CD 0x210FC checks the landing footprint, including on diagonals.
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	for xy in data.blocked: terrain_solid[Vector2i(xy[0],xy[1])] = true
	# BASIC marker 107 spawns a destructible type 44 object (CD 0x2899A).
	data.sprites[str(PACK)]=[0,46,46]
	for r in data.resources:
		var pos:=Vector2(r[0],r[1])*CELL
		if int(r[2])==107:
			spawn(PACK,-1,pos+nav.offset,"Скопление солинита")
		else:
			# CD 0x286A5..0x28784, jitter within the cell and pick a size.
			var jitter:=Vector2(mineral_rng.randi_range(-6,5),mineral_rng.randi_range(-6,5))
			var point:=pos+Vector2(11,13)+jitter
			var code:=int(r[2])
			# CAMP 101 spawns CD effect 112 (0x286E9), worth two solinite on delivery.
			if code==101:
				add_deposit(point,106,2,mineral_rng.randi_range(0,15))
				continue
			var quantity:=3 if code==106 else mineral_rng.randi_range(1,3)
			add_deposit(point,code,quantity,mineral_rng.randi_range(0,7))
	for o in data.objects:
		var kind:=int(o.type)
		var u := spawn(kind, int(o.owner), Vector2(o.x,o.y)*CELL, model_name(kind) if sector_id else o.name, o.raw)
		# DOS anchors the left edge at the column and the bottom at row*24+23.
		u.pos += Vector2(u.frame.size.x*0.5,23-u.frame.size.y*0.5)
		u.home=u.pos
		# CD 0x3912F: flagged hostiles except the third faction's Switchers.
		u.objective=sector_id!=0 and u.campaign_tag<-1 and u.owner>1 and not (kind==35 and u.owner==3)
		if u.kind==6 and u.owner==0:
			mother=u
			if entry.x>=0: mother.pos=Vector2(entry)*CELL+nav.offset
		if u.kind == 61: academy = u
		if u.kind in SCOUTS and u.owner==0: explorers.append(u)
	rebuild_paths()
	update_exploration()
	selected.assign([mother])
	battle=load("res://scripts/combat.gd").new(self)

static func model_name(kind:int) -> String:
	for order_id in 64:
		if Research.kind_for(order_id)==kind:
			return Research.PANEL[58+floori(order_id/16.0)][order_id%16]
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

func check_gates():
	var cell:=cell_at(mother.pos)
	if not lock_open and sector_id in [21,38]:
		if sector_id==38 and cell==Vector2i(126,117): unlock()
		if sector_id==21:
			for u in units:
				if u.kind==21 and u.owner==0 and cell_at(u.pos)==Vector2i(2,102):
					unlock()
					break
	if sector_id not in completed and goal_reached():
		completed.append(sector_id)
		apply_upgrades()
		# The modal report stops the mixer and freezes all visual effects.
		if sector_id!=57:
			reward_at=time+battle.destruction.remaining_ticks()*STEP_DT

	# CD 0x16FC9: sector flag 2 suffices even with both enemy armies alive.
	# In solo mode the check fires when the previous counter exceeds 100.
	if sector_id==57 and 57 in completed:
		victory_ticks+=1
		campaign_won=victory_ticks>101
		return

	for gate:Vector2i in gates:
		var delta:=cell-gate
		var vertical:=absi(int(gates[gate])-sector_id)==10
		var along:=delta.x if vertical else delta.y
		var across:=delta.y if vertical else delta.x
		if across==0 and along>=-1 and along<=2:
			jump_to=gates[gate]
			return

func cell_at(p:Vector2) -> Vector2i:
	return Vector2i(((p-nav.offset)/CELL).round())

func block_rect(rect:Rect2, temporary:Variant=null):
	# Flush edges are legal. The mothership starts against the Terran base.
	var first := cell_at(rect.position)-Vector2i(1,1)
	var last := cell_at(rect.end)+Vector2i(1,1)
	for y in range(first.y,last.y+1):
		for x in range(first.x,last.x+1):
			var c := Vector2i(x,y)
			if nav.is_in_boundsv(c) and not nav.is_point_solid(c) and rect.intersects(Rect2(nav.get_point_position(c)-SHIP/2,SHIP)):
				if temporary!=null: temporary.append(c)
				nav.set_point_solid(c)

func rebuild_paths():
	# An anchor (x,y) uses columns x,x+1 and rows y-1,y. Leave the
	# terrain map unchanged so the minimap still shows the physical rocks.
	nav.fill_solid_region(nav.region,false)
	nav.fill_solid_region(Rect2i(0,0,GRID.x,1))
	nav.fill_solid_region(Rect2i(GRID.x-1,0,1,GRID.y))
	for c:Vector2i in terrain_solid:
		nav.fill_solid_region(Rect2i(c.x-1,c.y,2,2).intersection(nav.region))
	for u in units:
		if u.kind>=50 or u.kind==PACK: block_rect(u.bounds)
	regions.clear()
	pursuit_grids.clear()

# Alternate hulls occupy 1x1, 2x2 or 4x2 cells. Grid IDs are top left cells.
func pursuit_grid(size:Vector2) -> AStarGrid2D:
	if pursuit_grids.has(size): return pursuit_grids[size]
	var span:=Vector2i(size/23)
	var grid:=AStarGrid2D.new()
	grid.region=Rect2i(Vector2i.ZERO,GRID-span+Vector2i.ONE)
	grid.offset=Vector2(size.x/2,(span.y-1)*CELL+23-size.y/2)
	grid.cell_size=nav.cell_size
	grid.diagonal_mode=nav.diagonal_mode
	grid.default_estimate_heuristic=nav.default_estimate_heuristic
	grid.update()
	for c:Vector2i in terrain_solid:
		grid.fill_solid_region(Rect2i(c-span+Vector2i.ONE,span).intersection(grid.region))
	for u in units:
		if u.kind>=50 or u.kind==PACK: mask_hull(grid,size,u.bounds)
	pursuit_grids[size]=grid
	return grid

func mask_hull(grid:AStarGrid2D,size:Vector2,rect:Rect2,marked:Variant=null):
	var lo:=Vector2i(((rect.position-size/2-grid.offset)/CELL).floor())+Vector2i.ONE
	var hi:=Vector2i(((rect.end+size/2-grid.offset)/CELL).ceil())
	for c_y in range(lo.y,hi.y):
		for c_x in range(lo.x,hi.x):
			var c:=Vector2i(c_x,c_y)
			if grid.is_in_boundsv(c) and not grid.is_point_solid(c):
				grid.set_point_solid(c)
				if marked!=null: marked.append(c)

# CD 0x210FC walks diagonally until one axis matches, then straight.
# Use the hull grid's obstacle search only if the direct route fails.
static func grid_route(grid:AStarGrid2D,start:Vector2i,goal:Vector2i,partial:=false) -> PackedVector2Array:
	var path:=PackedVector2Array()
	var cell:=start
	while grid.is_in_boundsv(cell) and not grid.is_point_solid(cell):
		path.append(grid.get_point_position(cell))
		if cell==goal: return path
		cell+=(goal-cell).sign()
	return grid.get_point_path(start,goal,partial)

func pursue(u:Unit,point:Vector2):
	if u.moving: return
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/CELL).round())
	var goal:=Vector2i(((point-grid.offset)/CELL).round()).clamp(Vector2i.ZERO,grid.region.end-Vector2i.ONE)
	var marked:Array[Vector2i]=[]
	for other in units:
		if other==u or other.kind>=44 or other.moving: continue
		# CD 0xB1BE plans through the player's mobile fleet. Physical
		# contact is checked separately when committing each step.
		if u.owner>1 and other.owner==0 and not other.payload and other.mobile: continue
		mask_hull(grid,u.frame.size,other.bounds,marked)
	if grid.is_in_boundsv(start) and not grid.is_point_solid(start):
		u.course=grid_route(grid,start,goal,true)
		if u.course.size()>0 and u.pos.is_equal_approx(u.course[0]): u.course.remove_at(0)
	for cell in marked: grid.set_point_solid(cell,false)

# CD 0x12D62, after the production order has been paid for.
func release_droid(factory:Unit,command:int) -> Unit:
	if factory not in units or factory.kind not in [62,63,64,65] or command not in [12,13]: return null
	var race:=factory.kind-62
	var kind:=Research.kind_for(race*16+command)
	var point:=droid_exit(factory)
	if point==Vector2.INF: return null
	return produce(kind,factory.owner,point,Research.PANEL[58+race][command])

func droid_exit(factory:Unit) -> Vector2:
	return factory_exit(factory,Vector2(23,23))

func factory_exit(factory:Unit,size:Vector2) -> Vector2:
	var grid:=pursuit_grid(size)
	var doors:=DOORS if size.x==23 else (carrier_doors if size.x==92 else ship_doors)
	var anchor:=Vector2i((factory.bounds.position/CELL).floor())
	anchor.y+=roundi(factory.frame.size.y/CELL)-roundi(size.y/23)
	for delta in doors:
		var c:Vector2i=anchor+delta
		if not grid.is_in_boundsv(c) or grid.is_point_solid(c): continue
		var point:=grid.get_point_position(c)
		var hull:=Rect2(point-size/2,size)
		if units.any(func(v): return v.reserved.intersects(hull)): continue
		return point
	return Vector2.INF

const DIRECTIONS:=[Vector2i.UP,Vector2i(1,-1),Vector2i.RIGHT,Vector2i(1,1),
	Vector2i.DOWN,Vector2i(-1,1),Vector2i.LEFT,Vector2i(-1,-1)]

func region_for(start:Vector2i) -> int:
	# Cache the flood fill so a group can choose reachable slots by a wall.
	if not nav.is_in_boundsv(start) or nav.is_point_solid(start): return -1
	if start in regions: return regions[start]
	var id := regions.size()
	var queue:Array[Vector2i]=[start]
	regions[start]=id
	while not queue.is_empty():
		var c:Vector2i=queue.pop_back()
		for dir:Vector2i in DIRECTIONS:
			var n:=c+dir
			if n in regions or not nav.is_in_boundsv(n) or nav.is_point_solid(n): continue
			regions[n]=id
			queue.append(n)
	return id

# CD 0x7D32: creation signals the owner's flagship. Map records and
# simulator fixtures use spawn directly, without a production order.
func produce(kind:int,owner:int,pos:Vector2,label:String) -> Unit:
	var u:=spawn(kind,owner,pos,label,[],recruit_level(kind) if owner==0 else 1)
	if sector_id and owner==0 and kind!=PACK: campaign_stats[3 if kind<44 else 4]+=1
	if kind!=PACK: battle.destruction.production(u.bounds)
	if mother and mother.alive and mother.owner==owner: bay_goal=BAY_FULL
	return u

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
	if kind==PACK: u.hull_frame=mineral_rng.randi_range(0,15) # CD 0x289D3
	if kind in PADS:
		for anchor in PADS[kind]: u.pads.append(Pad.new(anchor,kind==56))
	units.append(u)
	if owner==0 and kind in research: schools.append(u)
	return u

# CD 0x2E051 checks the tile beneath the cursor, including partial edges.
func player_unit_at(point:Vector2,tolerance:float) -> Unit:
	if fog_enabled and not is_explored(Vector2i((point/CELL).floor())): return null
	var u:=point_unit(point,tolerance)
	return u if u and known_unit(u) else null

func point_unit(point:Vector2, tolerance:float) -> Unit:
	var closest: Unit
	var distance := INF
	for u in units:
		var d := point.distance_to(u.pos)
		if (u.bounds.has_point(point) or d < tolerance) and d < distance:
			distance = d
			closest = u
	return closest

# CD 0x2E124, 0x2E822 and 0x2DBA1. The first selected hull speaks
# for the group. One counter covers all races, selections and orders.
enum Reply { SELECT, MOVE, TARGET }
var reply_count:=0
var voice_rng:=RandomNumberGenerator.new()

func respond_to_player(action:Reply):
	if selected.is_empty(): return
	var speaker:=selected[0]
	if speaker.owner!=0 or not speaker.alive or speaker.kind==PACK: return
	if speaker.kind>=58:
		if action==Reply.SELECT: sound.emit(0) # fx-061
		return
	var race:=floori(speaker.kind/11.0) if speaker.kind<44 else (speaker.kind-50)%4
	if speaker.kind==6: race=3 # BASIC starting race, independent of production tab
	var fx:=69+11*race
	reply_count=(reply_count+1)%11
	if action==Reply.SELECT:
		fx+=3 if reply_count==0 else voice_rng.randi_range(0,2)
	else:
		fx+=7 if reply_count==0 else 4
		# 0x2E752 fixes the special Terran flagship move to fx-109.
		if reply_count!=0 or speaker.kind!=6 or action!=Reply.MOVE:
			fx+=voice_rng.randi_range(0,2)
	voice.emit(fx)

func select_unit(u:Unit, add:bool=false):
	if not add: selected.clear()
	if not u: return
	if u.kind==55 and u.owner==0:
		battle.detonate(u)
		return
	if add and u in selected: selected.erase(u)
	else:
		if not u.mobile: selected.clear()
		elif not selected.is_empty() and not selected[0].mobile: selected.clear()
		selected.append(u)
	if not add: respond_to_player(Reply.SELECT)

func select_box(box:Rect2, add:bool):
	if not add or (not selected.is_empty() and not selected[0].mobile): selected.clear()
	for u in units:
		if u.mobile and box.has_point(u.pos) and u not in selected: selected.append(u)
	if not add: respond_to_player(Reply.SELECT)

func group(scouts:bool):
	if scouts: selected.assign(explorers)
	else: selected.assign([mother])
	respond_to_player(Reply.SELECT)

# Keep selection order for the lead ship and its voice. No DOS slot size cap.
func save_group(slot:int) -> bool:
	var ships:=selected.filter(func(u): return u.mobile)
	if ships.is_empty() and not selected.is_empty(): return false
	control_groups[slot]=ships
	return true

func recall_group(slot:int,add:=false) -> bool:
	var ships:=control_groups[slot]
	if ships.is_empty(): return false
	if not add:
		selected.assign(ships)
	else:
		var seen:={}
		selected=selected.filter(func(u): return u.mobile)
		for u in selected: seen[u]=true
		for u in ships:
			if not seen.has(u): selected.append(u)
	respond_to_player(Reply.SELECT)
	return true

func remove_from_groups(u:Unit):
	for ships in control_groups: ships.erase(u)

func halt():
	# CD 0x30167 checks ownership before issuing order 7.
	for u in selected:
		if u.owner!=0: continue
		if battle: battle.forget(u)
		u.course.clear()
		u.moving=false
	respond_to_player(Reply.TARGET)

func nearest_free(cell:Vector2i, taken:Array[Rect2], region:int, approach_from:=Vector2i(-1,-1)) -> Vector2i:
	var best := Vector2i(-1,-1)
	var score := INF
	var reach:=5
	for y in range(cell.y-reach,cell.y+reach+1):
		for x in range(cell.x-reach,cell.x+reach+1):
			var c := Vector2i(x,y)
			if region<0 or regions.get(c,-1)!=region: continue
			var d := cell.distance_squared_to(c)
			# For order 10 approach the near side of the hull on equal rings.
			if approach_from.x>=0:
				var delta:=(cell-c).abs()
				d=maxi(delta.x,delta.y)*GRID.length_squared()+approach_from.distance_squared_to(c)
			if d >= score: continue
			var free := true
			var ship := Rect2(nav.get_point_position(c)-SHIP/2,SHIP)
			for v in taken:
				if ship.intersects(v):
					free = false
					break
			if free:
				best = c
				score = d
	return best

# Keep the original close formation. When it fills up, walk the perimeter
# of each larger square once per order, sharing the cursor across the fleet.
class OverflowSlots:
	var radius:=6
	var offset:=0

	func next_cell(center:Vector2i) -> Vector2i:
		var side:=radius*2
		var point:=center-Vector2i(radius,radius)
		if offset<side: point.x+=offset
		elif offset<side*2: point+=Vector2i(side,offset-side)
		elif offset<side*3: point+=Vector2i(side*3-offset,side)
		else: point.y+=side*4-offset
		offset+=1
		if offset==side*4:
			radius+=1
			offset=0
		return point

func overflow_cell(goal:Vector2i,taken:Array[Rect2],region:int,slots:OverflowSlots) -> Vector2i:
	while slots.radius<maxi(GRID.x,GRID.y):
		var c:=slots.next_cell(goal)
		if regions.get(c,-1)!=region: continue
		var area:=Rect2(nav.get_point_position(c)-SHIP/2,SHIP)
		if not taken.any(func(other): return area.intersects(other)): return c
	return Vector2i(-1,-1)

# CD 0xE2A8 accepts a friendly class-3 unit. The loaded droid keeps its
# level and damage, but does not occupy a second cell or acquire targets.
func launcher_order(launcher:Unit,point:Vector2,droid:Unit) -> bool:
	var delta:=(point-launcher.pos).abs()
	# CD 0x2DD76 checks a loaded launcher before bypassing the range check.
	var unlimited:=launcher.payload!=null and 20 in completed
	if not Rect2(Vector2.ZERO,WORLD).has_point(point) or (not unlimited and maxf(delta.x,delta.y)>=launcher.stats[10]):
		notice.emit("Вне радиуса Droid Launcher")
		return false
	if not launcher.payload:
		if not droid or droid.owner!=launcher.owner or droid.frame.size!=Vector2(23,23):
			notice.emit("Выбери своего дроида")
			return false
		battle.forget(droid)
		droid.course.clear()
		droid.moving=false
		battle.show_droid(launcher,droid)
		if last_built==droid: last_built=null
		remove_from_groups(droid)
		units.erase(droid)
		launcher.payload=droid
	else:
		var cargo:=launcher.payload
		var grid:=pursuit_grid(cargo.frame.size)
		var dest:=grid.get_point_position(Vector2i(((point-grid.offset)/CELL).round()).clamp(Vector2i.ZERO,GRID-Vector2i.ONE))
		var area:=Rect2(dest-cargo.frame.size/2,cargo.frame.size)
		if occupied(area):
			notice.emit("Место занято")
			return false
		launcher.payload=null
		cargo.pos=dest
		units.append(cargo)
		battle.show_droid(launcher,cargo)
	sound.emit(55)
	return true

func order(point:Vector2, shift:=false, destinations:Dictionary={}) -> bool:
	var target:=player_unit_at(point,0) if battle else null
	if not issue_order(point,shift,destinations,target): return false
	respond_to_player(Reply.TARGET if target else Reply.MOVE)
	return true

func issue_order(point:Vector2,shift:bool,destinations:Dictionary,enemy:Unit) -> bool:
	if selected.size()==1 and selected[0].kind==54 and selected[0].owner==0:
		return transfer(selected[0],enemy)
	if selected.size()==1 and selected[0].kind==68 and selected[0].owner==0:
		var station:=selected[0]
		if station not in units or not station.alive or finished: return false
		if not Rect2(Vector2.ZERO,WORLD).has_point(point): return false
		if mother:
			var problem:=payment_issue(47)
			if not problem.is_empty():
				notice.emit(problem)
				return false
			pay(47)
		elif not station.spend_charge(): return false # The duel has no economy.
		battle.launch_station_charge(station,point)
		sound.emit(ABILITY_SOUNDS[2])
		return true
	if selected.is_empty() or not selected[0].mobile:
		notice.emit("Выбери корабль или группу")
		return false
	if selected.size()==1 and selected[0].kind==13 and (selected[0].payload or (enemy and enemy.owner==0 and enemy.frame.size.x==23)):
		return launcher_order(selected[0],point,enemy)
	var group_units:=selected
	if enemy and enemy.kind==PACK:
		# A mixed box selection may include the unarmed flagship.
		group_units=selected.filter(func(u): return u.kind in SCOUTS)
		if group_units.is_empty():
			notice.emit("Для раскола солинита выбери разведчика")
			return false
	if enemy and enemy.owner==0 and selected.size()==1:
		var actor:=selected[0]
		if actor.kind==35 and enemy!=actor: return switch_places(actor,enemy)
		if actor.kind in REPAIRS and enemy!=actor: return battle.request_repair(actor,enemy)
	var attack:=enemy!=null and (enemy.owner!=0 or enemy.kind==57) and (sector_id!=0 or enemy.kind!=54)
	if attack:
		group_units=group_units.filter(func(u): return u.can_attack and battle.can_target(u,enemy))
		if group_units.is_empty():
			if selected.any(func(u): return u.can_attack):
				notice.emit("Корабли не могут атаковать эту цель")
				return false
			attack=false
			group_units=selected
	if not attack:
		if not route(group_units,point,shift,destinations,true): return false
		for u in group_units: battle.forget(u)
		return true
	# Keep ships already in range on their current cell. Otherwise the first
	# movement tick reserves a new cell before combat can stop them.
	var approach:Array[Unit]=[]
	for u in group_units:
		if not shift and battle.in_range(u,enemy):
			u.course.resize(1 if u.moving and not u.course.is_empty() else 0)
		else: approach.append(u)
	if not approach.is_empty() and not attack_route(approach,enemy,shift,destinations):
		# A wall can prevent closing without preventing a shot.
		if not group_units.any(func(u): return battle.in_range(u,enemy)):
			notice.emit("Нет прохода для корабля.")
			return false
		for u in approach:
			u.course.resize(1 if u.moving and not u.course.is_empty() else 0)
	for u in group_units: battle.focus(u,enemy,shift)
	pulse.emit(enemy.pos,Color("65ffe1"))
	return true

func attack_route(ships:Array,target:Unit,close_attack:bool,destinations:Dictionary={}) -> bool:
	return route(ships,target.pos,false,destinations,false,target if close_attack else null)

func route(group_units:Array,point:Vector2,convoy:=false,destinations:Dictionary={},feedback:=false,close_target:Unit=null) -> bool:
	var taken:Array[Rect2] = []
	for v in units:
		if v not in group_units:
			var dest := v.pos if v==close_target or v.course.is_empty() else v.course[-1]
			taken.append(Rect2(dest-v.frame.size*0.5,v.frame.size))
	var sent := 0
	var goal := cell_at(point)
	if sector_id and mother in group_units and Rect2(Vector2.ZERO,WORLD).has_point(point):
		goal=goal.clamp(Vector2i(0,1),GRID-Vector2i(2,1))
	if not nav.is_in_boundsv(goal): return false
	# The nearest hull takes the lead. Followers using Shift stop along
	# the leader's approach, two cells apart, instead of passing it.
	var line:=PackedVector2Array()
	var landings:={}
	var group_order:=group_units.duplicate()
	group_order.sort_custom(func(a,b): return a.pos.distance_squared_to(point)<b.pos.distance_squared_to(point))
	for u in group_order:
		if u.frame.size!=SHIP:
			var goal_pos:Vector2=destinations.get(u,point)
			var path:=hull_path(u,goal_pos,taken)
			if path.is_empty(): continue
			taken.append(Rect2(path[-1]-u.frame.size/2,u.frame.size))
			u.course=path
			u.convoy=convoy
			u.moving=false
			u.waiting=0
			u.previous_cell=Vector2.INF
			sent+=1
			continue
		var start := cell_at(u.pos)
		var region := region_for(start)
		if not nav.is_point_solid(goal) and regions.get(goal,-1)!=region: continue
		var slot:=cell_at(destinations[u]) if destinations.has(u) else goal
		if convoy and line.size()>sent*2:
			slot=cell_at(line[-1-sent*2])
		var cell:=Vector2i(-1,-1)
		if slot!=goal or not landings.has(region):
			cell=nearest_free(slot,taken,region,start if close_target else Vector2i(-1,-1))
		if cell.x==-1 and sent>0 and slot==goal and region>=0:
			if not landings.has(region): landings[region]=OverflowSlots.new()
			cell=overflow_cell(goal,taken,region,landings[region])
		if cell.x == -1: continue
		var path := grid_route(nav,start,cell)
		if path.is_empty(): continue
		if sent==0: line=path.duplicate()
		taken.append(Rect2(nav.get_point_position(cell)-u.frame.size*0.5,u.frame.size))
		# On a mid-step order finish the safe segment before turning.
		if path.size()>1 and u.pos.is_equal_approx(path[0]): path.remove_at(0)
		u.course = path
		u.convoy=convoy
		u.moving=false
		u.waiting=0
		u.previous_cell=Vector2.INF
		sent += 1
	if not feedback: return sent>0
	if sent == 0:
		notice.emit("Нет прохода для корабля.")
		return false
	pulse.emit(point,Color("65ffe1"))
	return true

func hull_path(u:Unit,goal:Vector2,taken:Array[Rect2],partial:=true) -> PackedVector2Array:
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/CELL).round())
	var target:=Vector2i(((goal-grid.offset)/CELL).round())
	var marked:Array[Vector2i]=[]
	for other in units:
		if other!=u and other.kind<44 and not other.moving: mask_hull(grid,u.frame.size,other.bounds,marked)
	for area in taken: mask_hull(grid,u.frame.size,area,marked)
	var path:=PackedVector2Array()
	if grid.is_in_boundsv(start) and grid.is_in_boundsv(target) and not grid.is_point_solid(start):
		path=grid_route(grid,start,target,partial)
		if not path.is_empty() and u.pos.is_equal_approx(path[0]): path.remove_at(0)
	for cell in marked: grid.set_point_solid(cell,false)
	return path

func detour(u:Unit, blocker:Unit):
	if u.frame.size!=SHIP:
		# A partial detour can stop across another group member's destination.
		var alternate:=hull_path(u,u.course[-1],[],false)
		if not alternate.is_empty(): u.course=alternate
		return
	# Overlay live hulls for this one search. Never clear a terrain or
	# station cell, or change the cached connectivity of the static map.
	var start:=cell_at(u.pos)
	var goal:=cell_at(u.course[-1])
	var marked:Array[Vector2i]=[]
	for other in units:
		if other!=u and other.kind<44 and not other.moving: block_rect(other.bounds,marked)
	var path:=PackedVector2Array()
	if not nav.is_point_solid(start) and not nav.is_point_solid(goal):
		path=grid_route(nav,start,goal)
	var yield_path:=PackedVector2Array()
	if path.is_empty() and blocker.owner==u.owner and blocker.mobile and blocker!=mother and blocker.frame.size==SHIP and blocker.course.is_empty():
		# A parked scout may seal the entire channel. Give it a reachable
		# berth outside the incoming ship's route, without pushing it through walls.
		var candidates:Array[Unit]=[blocker]
		for v in explorers:
			if v!=blocker and v!=u and v.course.is_empty() and v.pos.distance_to(blocker.pos)<130:
				candidates.append(v)
		for scout in candidates:
			for c in marked: nav.set_point_solid(c,false)
			marked.clear()
			for other in units:
				if other!=scout and other.navigating: block_rect(other.reserved,marked)
			yield_path=side_path(scout,u)
			if yield_path.size()>1:
				blocker=scout
				break
	for c in marked: nav.set_point_solid(c,false)
	if path.size()>1:
		if u.pos.is_equal_approx(path[0]): path.remove_at(0)
		u.course=path
	elif yield_path.size()>1:
		yield_path.remove_at(0)
		blocker.course=yield_path
		blocker.moving=false
		blocker.convoy=false

func side_path(scout:Unit,leader:Unit) -> PackedVector2Array:
	var start:=cell_at(scout.pos)
	var best:=PackedVector2Array()
	for radius in range(1,7):
		for x in range(-radius,radius+1):
			for y in range(-radius,radius+1):
				if maxi(absi(x),absi(y))!=radius: continue
				var c:=start+Vector2i(x,y)
				if not nav.is_in_boundsv(c) or nav.is_point_solid(c): continue
				var berth:=Rect2(nav.get_point_position(c)-SHIP/2,SHIP)
				var clear:=true
				var prev:=leader.bounds
				for pt in leader.course:
					var next:=Rect2(pt-SHIP/2,SHIP)
					if prev.merge(next).intersects(berth):
						clear=false
						break
					prev=next
				if not clear: continue
				var route:=nav.get_point_path(start,c)
				if route.size()>1 and route.size()<=radius+3 and (best.is_empty() or route.size()<best.size()):
					best=route
		if not best.is_empty(): break
	return best

func step_blocker(u:Unit,point:Vector2) -> Unit:
	var sweep:=u.bounds.merge(Rect2(point-u.frame.size/2,u.frame.size))
	for other in units:
		if other!=u and other.kind<44 and sweep.intersects(other.reserved): return other
	return null

func sidestep(u:Unit) -> bool:
	# CD 0xB332 and 0xBEBB try straight, clockwise, counterclockwise.
	# Droids on their final step try only the assigned cell.
	if u.course.size()<2 and u.frame.size.x==23: return false
	var direction:=DIRECTIONS.find(Vector2i((u.course[0]-u.pos).sign()))
	if direction<0: return false
	var grid:=pursuit_grid(u.frame.size)
	var start:=Vector2i(((u.pos-grid.offset)/CELL).round())
	var goal:=Vector2i(((u.course[-1]-grid.offset)/CELL).round())
	if not grid.is_in_boundsv(goal) or grid.is_point_solid(goal): return false
	for turn in [1,-1]:
		var next:=start+Vector2i(DIRECTIONS[posmod(direction+turn,8)])
		if not grid.is_in_boundsv(next) or grid.is_point_solid(next): continue
		var point:=grid.get_point_position(next)
		if point==u.previous_cell or step_blocker(u,point): continue
		var path:=grid_route(grid,next,goal)
		if path.is_empty() or path.size()>u.course.size()+1: continue
		u.course=path
		return true
	return false

func move_ship(u:Unit):
	if u.course.is_empty(): return
	if not u.moving:
		var other:=step_blocker(u,u.course[0])
		if other and (u.convoy or not sidestep(u)):
			# 0xB6B1..0xB781 counts consecutive failed steps.
			u.waiting+=1
			if u.waiting>=100:
				u.waiting=0
				u.course.clear()
				if u.computer_pilot and battle:
					battle.pursuit.erase(u)
					battle.goal_cells.erase(u)
			elif u.waiting in [15,80]:
				if battle and battle.pursuit.has(u) and battle.pursuit[u].alive:
					pursue(u,battle.pursuit[u].pos)
				else: detour(u,other)
			return
		u.previous_cell=u.pos
		u.moving=true
		u.waiting=0
	var delta:=u.course[0]-u.pos
	if delta.length_squared()>0.01:
		u.turn_to(posmod(roundi(delta.angle()*8/PI)+4,16))
	if not u.can_step(rng.randi()): return
	# DOS applies its step to each axis, including diagonal moves.
	u.pos.x=move_toward(u.pos.x,u.course[0].x,u.step_size)
	u.pos.y=move_toward(u.pos.y,u.course[0].y,u.step_size)
	if u.pos.is_equal_approx(u.course[0]):
		u.course.remove_at(0)
		u.moving=false

# CD 0x2DEF0: Ctrl-click on a friendly structure queues command 6.
# 0x180E9 subtracts 200 from shields. No attack, XP or blast damage.
func destroy(u:Unit):
	if not u or u not in units or u.kind<50 or u.owner!=0 or not u.alive: return
	resolve_effect(u,PackedInt32Array([200,0,0,0,0,0,0,0]),-1)

func owned(kind:int) -> Unit:
	for u in units:
		if u.owner==0 and u.kind==kind and u.alive: return u
	return null

# CD 0x16A7E, 0x16B69. Strictly greater than 36 minus four per base.
func charge_period() -> int:
	var period:=31 if 77 in completed else 37 # CD 0x16BE6, counter > 30 - 4*bases
	for kind in range(70,74):
		if owned(kind): period-=4
	return period

func recharge_after(id:int) -> float:
	var drain:=mini(CAPACITY,int(data.costs[id][5]))
	var new_base:=id%16==0 and not owned(70+floori(id/16.0))
	return drain*(charge_period()-(4 if new_base else 0))*STEP_DT

func cooldown() -> float:
	return maxf(0,((CAPACITY-production)*charge_period()-charge_ticks)*STEP_DT)

func charge():
	if production>=CAPACITY: return
	charge_ticks+=1
	if charge_ticks>=charge_period():
		charge_ticks=0
		production+=1

func unlocked(id:int) -> bool:
	return id>=0 and id<64 and id%16 in research[58+floori(id/16.0)].slots

func restriction(id:int) -> String:
	if not unlocked(id):
		if id>=0 and id<64 and id%16==0:
			for branch:Research in research.values():
				if branch.next_university==58+floori(id/16.0):
					return "Получи договор у "+Research.PANEL[branch.university][8]+" на 50-й волне"
		return "Технология закрыта"
	var base:=owned(70+floori(id/16.0))
	if id%16==0 and base: return "База уже построена"
	if id%16!=0 and not base: return "Сначала построй базу этой расы"
	var race:=floori(id/16.0)
	if id%16 in [12,13] and not owned(62+race): return "Сначала построй "+Research.PANEL[58+race][11]
	if id%16==15 and not owned(66+race): return "Сначала построй "+Research.PANEL[58+race][14]
	return payment_issue(id)

func payment_issue(id:int) -> String:
	for i in MATERIALS.size():
		if stock[MATERIALS[i]]<data.costs[id][i]: return "Недостаточно ресурсов"
	if production<CAPACITY: return "До готовности %.1f с"%cooldown()
	return ""

func site(id:int,point:Vector2) -> Rect2:
	var frame:Array=data.sprites[str(Research.kind_for(id))]
	var size:=Vector2(frame[1],frame[2])
	var pos:=Vector2(cell_at(point))*nav.cell_size+nav.offset
	if size.x==144: pos+=Vector2(1,-1)
	elif size.y==92: pos+=Vector2(1 if size.x==92 else 0,-23)
	return Rect2(pos-size/2,size)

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
		if u.owner!=0 or not u.alive or u.kind==PACK: continue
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

func site_issue(area:Rect2,order_id:=-1) -> String:
	if order_id==15:
		if not Rect2(Vector2.ZERO,WORLD).encloses(area): return "За пределами карты"
		update_exploration()
		var start:=Vector2i((area.position/CELL).floor())
		for y in range(start.y,start.y+4):
			for x in range(start.x,start.x+4):
				if not explored[y*GRID.x+x]: return "Сначала разведай всю площадку"
		if occupied(area): return "Место занято"
		return ""
	var delta:=(area.get_center()-mother.pos).abs()
	if maxf(delta.x,delta.y)>mother.stats[10]: return "Слишком далеко от флагмана"
	if occupied(area): return "Место занято"
	return ""

func berth(station:Unit,size:=SHIP) -> Vector2:
	if size!=SHIP:
		var grid:=pursuit_grid(size)
		var center:=Vector2i(((station.pos-grid.offset)/CELL).round())
		var reach:=Vector2i(((station.frame.size+size)/(2*CELL)).ceil())
		for y in range(-reach.y,reach.y+1):
			for x in range(-reach.x,reach.x+1):
				if absi(x)!=reach.x and absi(y)!=reach.y: continue
				var cell:=center+Vector2i(x,y)
				if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell): continue
				var point:=grid.get_point_position(cell)
				if not occupied(Rect2(point-size/2,size)): return point
		return Vector2.INF
	var radius:=roundi(station.frame.size.x/48.0)+1
	for y in range(-radius,radius+1):
		for x in range(-radius,radius+1):
			if maxi(absi(x),absi(y))!=radius: continue
			var c:=cell_at(station.pos)+Vector2i(x,y)
			if not nav.is_in_boundsv(c) or nav.is_point_solid(c): continue
			var pos:=nav.get_point_position(c)
			if not occupied(Rect2(pos-SHIP/2,SHIP)): return pos
	return Vector2.INF

func switch_places(actor:Unit,other:Unit) -> bool:
	if not battle.in_range(actor,other) or actor.readiness<State.READY:
		notice.emit("Switcher должен быть готов и находиться в радиусе цели")
		return false
	var a:=Rect2(actor.pos-other.frame.size/2,other.frame.size)
	var b:=Rect2(other.pos-actor.frame.size/2,actor.frame.size)
	if a.intersects(b) or occupied(a,[actor,other]) or occupied(b,[actor,other]):
		notice.emit("Недостаточно места для обмена")
		return false
	actor.spend_charge()
	for u in [actor,other]:
		battle.forget(u)
		u.course.clear()
		u.moving=false
	battle.show_swap(actor.bounds,other.bounds)
	actor.pos=b.get_center()
	other.pos=a.get_center()
	if other.kind>=50: update_routes(other)
	sound.emit(31)
	return true

func transfer(portal:Unit,u:Unit) -> bool:
	if not u or not u.mobile: return false
	var dest:=berth(portal,u.frame.size)
	if dest==Vector2.INF:
		notice.emit("Нет места у телепорта")
		return false
	battle.forget(u)
	u.course.clear()
	u.moving=false
	u.waiting=0
	if u==mother:
		for craft in shuttles:
			if craft.cargo: resources[craft.sample]=craft.cargo
		shuttles.clear()
	var departure:=u.bounds
	u.pos=dest
	battle.show_transfer(departure,u.bounds)
	sound.emit(2)
	return true

func pay(id:int):
	var cost:Array=data.costs[id]
	for i in MATERIALS.size(): stock[MATERIALS[i]]-=int(cost[i])
	production=maxi(0,production-int(cost[5]))
	charge_ticks=0

func build(id:int,point:=Vector2.ZERO) -> bool:
	var problem:=restriction(id)
	var pos:=Vector2.ZERO
	if problem.is_empty():
		if id%16==15 and id!=15:
			if not Rect2(Vector2.ZERO,WORLD).has_point(point): return false
		elif id%16 in [12,13]:
			pos=Vector2.INF
			for factory in units:
				if factory.kind!=62+floori(id/16.0) or factory.owner!=0: continue
				pos=droid_exit(factory)
				if pos!=Vector2.INF: break
			if pos==Vector2.INF: problem="Нет свободного выхода из "+Research.PANEL[58+floori(id/16.0)][11]
		elif is_unit_order(id):
			var sprite:Array=data.sprites[str(Research.kind_for(id))]
			pos=berth(owned(70+floori(id/16.0)),Vector2(sprite[1],sprite[2]))
			if pos==Vector2.INF: problem="Нет свободного выхода с базы"
		else:
			var area:=site(id,point)
			problem=site_issue(area,id)
			pos=area.get_center()
	if not problem.is_empty():
		notice.emit(problem)
		return false
	pay(id)
	var race:=58+floori(id/16.0)
	if id==15:
		var station:=owned(66)
		var departure:=station.bounds
		station.pos=pos
		update_routes(station)
		battle.show_fold(departure,station.bounds)
		sound.emit(ABILITY_SOUNDS[0])
		return true
	if id%16==15:
		battle.launch_station_charge(owned(Research.kind_for(id)),point)
		sound.emit(ABILITY_SOUNDS[race-58])
		return true
	last_built=produce(Research.kind_for(id),0,pos,Research.PANEL[race][id%16])
	if last_built.kind in SCOUTS: explorers.append(last_built)
	if not is_unit_order(id):
		if id%16==0:
			for slot in Research.START:
				if slot not in research[race].slots: research[race].slots.append(slot)
		update_routes(last_built)
	sound.emit(UNIT_BUILT_SOUND if is_unit_order(id) else STATION_BUILT_SOUND)
	return true

func update_routes(station:Unit):
	rebuild_paths()
	for u in units:
		if not u.navigating or u.course.is_empty(): continue
		var previous:=u.bounds
		for pt in u.course:
			var next:=Rect2(pt-u.frame.size/2,u.frame.size)
			if previous.merge(next).intersects(station.bounds):
				u.course.clear()
				u.moving=false
				break
			previous=next

func find_type(kind:int) -> Unit:
	for u in units:
		if u.kind == kind: return u
	return null

func best_level() -> int:
	var high := 1
	for u in explorers: high = maxi(high,u.level)
	return high

func eligible(u:Unit, school:Unit) -> bool:
	if not u.mobile or not u.course.is_empty() or school.owner!=u.owner or not school.alive: return false
	if u==mother:
		if u.pos.distance_to(school.pos)>85: return false
	elif not school.bounds.grow(CELL+4).has_point(u.pos): return false
	if u!=mother: return u.can_study(school.kind)
	var branch:Research=research[school.kind]
	return branch.completed()<branch.total()

func can_train(u:Unit) -> bool:
	for school in schools:
		if eligible(u,school): return true
	return false

func study(kind:int):
	var branch:Research=research[kind]
	var discovered:=branch.learn()
	if discovered.is_empty(): return
	notice.emit("Открыто   ·   "+discovered)
	sound.emit(TECH_SOUND[kind])

func train():
	if time+0.000001<next_training: return
	next_training=time+PULSE_INTERVAL
	var pulse:=false
	var promoted:=false
	for school in schools:
		if eligible(mother,school):
			mother.start_wave(Wave.GREEN,time)
			pulse=true
			study(school.kind)
		for u in units:
			if u==mother or not eligible(u,school): continue
			pulse=true
			if u.gain_credit(true):
				u.start_wave(Wave.LEVEL,time)
				promoted=true
			else:
				u.start_wave(Wave.GREEN,time)
	if sector_id:
		for school in units:
			if school.owner<2 or school.kind not in research or not school.alive: continue
			for u in units:
				if u.owner!=school.owner or u.campaign_tag<=0 or not u.course.is_empty(): continue
				if u.can_study(school.kind) and school.bounds.grow(CELL+4).has_point(u.pos):
					var level_up:=u.gain_credit(true)
					u.start_wave(Wave.LEVEL if level_up else Wave.GREEN,time)
					if not u.can_study(school.kind): u.refresh_order=true
	if pulse: sound.emit(LEARN_SOUND)
	if promoted: sound.emit(LEVEL_SOUND)

# Called once for each confirmed contact. Tests may supply a resolved effect.
func contact(source:Unit, victim:Unit, effect:=PackedInt32Array(),point:=Vector2.INF):
	if finished or source not in units or victim not in units: return
	if (source.is_flagship and not source.armed_flagship) or not source.alive or not victim.alive: return
	if source.gain_credit():
		source.start_wave(Wave.LEVEL,time)
		sound.emit(LEVEL_SOUND)
	if effect.is_empty():
		effect=source.roll_effect(rng)
		# 0x15E7B: all four scout types add 25 to the rolled shield hit.
		if victim.kind==PACK and source.kind in SCOUTS: effect[0]+=25
		if source.kind==36 and victim.kind>=50: effect[0]+=10
		if victim.kind<44 and victim.kind%11 in [9,10]:
			if source.kind==43: effect[0]+=10
			if source.kind==4: effect[4]+=10 # CD 0x15E6A
		if source.kind==27 and victim.owner==source.owner and victim.kind!=57:
			effect=PackedInt32Array([0,0,0,0,0,0,0,-1]) # CD 0x15EB2
	resolve_effect(victim,effect,source.owner,point)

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

func resolve_effect(victim:Unit,effect:PackedInt32Array,owner:int,point:=Vector2.INF):
	if victim not in units or not victim.alive: return
	var previous:=victim.owner
	var channel:=impact_wave(victim,effect)
	victim.start_wave(channel,time)
	battle.scatter_sparks(victim.pos if point==Vector2.INF else point,channel)
	victim.apply_effect(effect,owner)
	if victim.alive and victim.owner==previous: return
	battle.forget(victim)
	if victim.campaign_tag>0: victim.campaign_tag=-1
	victim.retreat_issued=false
	victim.home_pending=false
	victim.computer_pilot=false
	victim.course.clear()
	victim.moving=false
	victim.waiting=0
	victim.convoy=false
	if victim.payload: victim.payload.owner=victim.owner # CD 0x162EE
	remove_from_groups(victim)
	selected.erase(victim)
	explorers.erase(victim)
	schools.erase(victim)
	if not victim.alive:
		if sector_id and owner==0 and previous>1 and victim.kind!=PACK:
			campaign_stats[0 if victim.is_flagship else (1 if victim.kind<44 else 2)]+=1
		battle.destruction.spawn(victim.kind,victim.owner,victim.bounds)
		battle.loss_feedback(victim)
		units.erase(victim)
		if victim.kind==PACK:
			scatter(victim.pos)
			packs+=1
		else:
			drop_salvage(victim)
		if victim==mother:
			shuttles.clear()
			selected.clear()
			sound.emit(3)
	elif victim.mobile and victim.kind in SCOUTS:
		explorers.append(victim)
	rebuild_paths()
	if not victim.alive and victim.kind==21 and victim.hp[State.System.TECH]>0:
		battle.droid_blast(victim.pos)

func step_units():
	for u in units:
		u.turned=false
		if u.kind==PACK:
			# 0x8816..0x8847: two increments, then reset (15 goes to 0).
			u.hull_frame+=2
			if u.hull_frame>15: u.hull_frame=0
			continue
		# CD 0x8A17 draws both halves before 0x8A97 advances the hull.
		if not u.pads.is_empty() and u.kind!=56:
			u.hull_frame=u.next_hull_frame
			u.next_hull_frame+=signi(u.hull_goal-u.next_hull_frame)
			u.hull_goal=2-u.hull_goal
		# CD 0x8C97: advance once per tick, independent of charge and targeting.
		if u.kind in STATION_FRAMES:
			u.station_frame=(u.station_frame+1)%STATION_FRAMES[u.kind]
		if u!=mother and u.readiness<State.READY: u.recharge(rng.randi())
		if u.navigating: move_ship(u)

func tick(dt:float):
	if campaign_won or (finished and not battle.destruction.active()): return
	step_fraction+=dt*STEP_HZ
	var steps:=floori(step_fraction+0.000001)
	step_fraction-=steps
	for i in steps:
		if finished:
			if not battle.destruction.active(): break
			battle.advance_effects()
		else:
			step_mission()
			if jump_to or campaign_won: break

func step_mission():
	time+=STEP_DT
	if sector_id:
		regenerate()
		enemy_ai.step(self)
	charge()
	step_units()
	if sector_id: enemy_ai.defend(self)
	update_exploration()
	if battle:
		battle.update()
		if finished: return
	mine()
	train()
	if sector_id: check_gates()

func pickup_in_flight(point:Vector2) -> bool:
	for u in units:
		if u.kind!=6: continue
		for craft in u.shuttles:
			if craft.sample==point: return true
	return false

func free_pickup(point:Vector2) -> Vector2:
	while resources.has(point) or pickup_in_flight(point):
		point.x+=1
	return point

func drop_item(point:Vector2,code:int,quantity:int):
	add_deposit(free_pickup(point),code,quantity,0)

func add_deposit(point:Vector2,code:int,quantity:int,phase:int):
	var entry:=Deposit.new()
	entry.code=code
	entry.quantity=quantity
	entry.period=1 if entry.fragment else mineral_rng.randi_range(1,2)
	# CD 0x1FC9E and 0x1FB82 advance on global ticks divisible by the period.
	entry.phase=phase-floori(roundi(time*STEP_HZ)/float(entry.period))
	resources[point]=entry

func resource_frame(entry:Deposit) -> int:
	var tick:=roundi(time*STEP_HZ)
	var frame:=entry.phase+floori(float(tick)/entry.period)
	return posmod(frame,8 if entry.code in [104,105] else 16)

# CD 0x14551 dispatches by hull class, independently of who destroyed it.
func drop_salvage(u:Unit):
	# 0x14559, 0x14E61, 0x1525E skip pickups only. Explosions still run.
	if u.alien: return
	if u.is_flagship:
		for code in [106,105,102,103,104]:
			for i in 5:
				var offset:=Vector2(rng.randi_range(-40,39),rng.randi_range(-40,39))
				drop_item(u.pos+offset,code,2 if code==106 else 3)
		return
	if u.kind<44 and u.kind%11 in [8,9,10]: return
	var race:=(u.kind-50)%4 if u.kind>=50 else floori(u.kind/11.0)
	drop_item(u.pos,106,2)
	var spread:=Vector2(rng.randi_range(-12,12),rng.randi_range(-12,12))
	var boosted:bool=u.owner>1 and SALVAGE_SECTORS[race] in completed
	drop_item(u.pos+spread,MATERIALS[1+race],3 if boosted else 1)

func scatter(origin:Vector2):
	# 0x1449A..0x1453D creates 15 immediately available type-117 pickups.
	for i in 15:
		var offset:=Vector2(mineral_rng.randi_range(-100,99),mineral_rng.randi_range(-100,99))
		add_deposit(free_pickup(origin+offset),106,3,mineral_rng.randi_range(0,15))

# CD 0x89BF: production and the shuttle share a single target (+0xB4).
# Each simulation tick moves the current frame (+0xAC) one step toward it.
func advance_bay(base:Unit=null):
	if not base: base=mother
	base.bay_frame+=signi(base.bay_goal-base.bay_frame)
	if base.bay_frame==base.bay_goal: base.bay_goal=0

func mine():
	harvest(mother)
	if sector_id:
		for u in units:
			if u.kind==6 and u.owner>1 and u.alive: harvest(u)

func harvest(base:Unit):
	advance_bay(base)
	# CD 0xDBF0..0xDEB7 shares one readiness check between shuttle and missiles.
	var armed:=base==mother and mother.armed_flagship and mother.readiness>=State.READY
	try_launch(base)
	if armed: battle.fire_flagship(mother)
	if base==mother and mother.readiness<State.READY: mother.recharge(rng.randi())
	var active:Array[Shuttle]=[]
	for craft in base.shuttles:
		if craft.cargo:
			var distance:=anchor_distance(craft.pos,base)
			if distance>0 and distance<50: base.bay_goal=BAY_FULL
			if battle.guide_to(craft,base.pos,mineral_rng):
				base.bay_goal=BAY_FULL
				# CD 0x15C1F credits the size variant on delivery.
				# 0x16B26 replaces the computer's five balances with 50
				# each tick. Delivery never adds production charge.
				if base==mother:
					stock[craft.cargo.code]+=craft.cargo.quantity
					sound.emit(4)
				continue
		elif battle.guide_to(craft,craft.sample,mineral_rng):
			collect_nearby(craft)
			if not craft.cargo: continue
		active.append(craft)
	base.shuttles=active

# CD 0xC953 compares lower-left anchors of 46x46 and 23x23 sprites.
func anchor_distance(point:Vector2,base:Unit=null) -> float:
	if not base: base=mother
	var delta:=(point-base.pos+Vector2(12,-12)).abs()
	return maxf(delta.x,delta.y)

# CD 0xDBF0..0xDD45 rescans while opening and charges only at frame 7.
func try_launch(base:Unit=null):
	if not base: base=mother
	if base.readiness<State.READY: return
	var best:=float(base.stats[10])
	var sample:=Vector2.INF
	for p:Vector2 in resources:
		var distance:=anchor_distance(p,base)
		if distance>=base.stats[10]: continue
		# Each eligible item requests 7. Only a new nearest item clears it.
		base.bay_goal=BAY_LAUNCH
		if distance<=best:
			if base.bay_frame==BAY_LAUNCH: base.bay_goal=0
			best=distance
			sample=p
	if sample==Vector2.INF:
		if base.bay_goal==BAY_LAUNCH: base.bay_goal=0
		return
	if base.bay_frame!=BAY_LAUNCH or not base.spend_charge(): return
	var shuttle:=Shuttle.new()
	shuttle.sample=sample
	shuttle.pos=base.pos
	shuttle.speed=1
	shuttle.primary=posmod(roundi(base.heading*8/PI),16)
	shuttle.secondary=(shuttle.primary+4)%16
	base.shuttles.append(shuttle)

# CD 0x15982 searches the list again at the actual point of arrival.
func collect_nearby(shuttle:Shuttle):
	for point:Vector2 in resources:
		var delta:=(point-shuttle.pos).abs()
		if maxf(delta.x,delta.y)>=20 or delta==Vector2.ZERO: continue
		shuttle.sample=point
		shuttle.cargo=resources[point]
		resources.erase(point)
		shuttle.cargo_offset=point-shuttle.pos
		shuttle.secondary=(shuttle.primary+8)%16
		shuttle.locked=false
		return
