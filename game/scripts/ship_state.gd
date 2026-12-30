extends RefCounted

const Kind=preload("kind.gd")
enum System { SHIELD, ENGINE, TECH, CONTROL }
const MAX_LEVEL := 7
const SCHOOL_CAP := 4
const SCHOOL_XP := 5
const READY := 10
# STARCOM.EXE 1.0, dispatch at 0x13DE8. Zero excludes flagships and placeholders.
const THRESHOLDS := [
	5,10,10,5,8,5,0,35,0,5,5,
	5,10,5,25,25,15,0,50,0,5,5,
	5,10,5,5,15,25,0,35,0,5,5,
	5,10,5,5,10,7,0,35,0,5,5
]

var kind:int
var owner:int
var campaign_tag:=-1
# The four limits without permanent damage, for display only. CD hits cap
# them at 100. The original never shows how much was lost.
var full:=PackedInt32Array([1,1,1,1])
var alien:bool:
	get: return campaign_tag in [-2,-3]

var level:=1
var xp:=0
var threshold:int:
	get: return THRESHOLDS[kind] if kind>=0 and kind<THRESHOLDS.size() else 0
var hp:=PackedInt32Array([0,0,0,0])
var maximum:=PackedInt32Array([0,0,0,0])
# CD 0x143F5 removes a hull in the object pass, not on the hit. Until then
# it moves, fires and stays a target with no shield left.
var alive:=true
var rows:Array
var stats:PackedInt32Array
var step_size:int:
	get: return stats[9]
var readiness:=0
var follow_up:=false
var armed_flagship:=false
var is_flagship:bool:
	get: return kind in Kind.FLAGSHIPS
var is_ship:bool:
	get: return kind<Kind.PACK
var is_building:bool:
	get: return kind>=Kind.TURRET
var is_droid:bool:
	get: return kind in Kind.DROIDS
var race:int:
	get: return Kind.race(kind)
var volley_size:int:
	get:
		if not alive: return 0
		if is_flagship: return 2 if armed_flagship else 0
		if kind==Kind.ROC4: return 1+int(level>=4)+int(level>=6)+int(level>=7)
		# CD 0xF24F/0xF34B and 0xF5BF/0xF6CB compare zero-based ranks.
		if kind in [Kind.OBLITERATOR,Kind.DEVASTATOR]: return 1+int(level>=4)+int(level>=7)
		if kind==Kind.OBLITEROID: return 3
		return 2 if kind in [Kind.TECHPOST,Kind.MISSILE_BASE] or (kind in Kind.SCOUTS and level==MAX_LEVEL) else 1

func configure(model:int, player:int, levels:Array, record:Array=[],rank:=1):
	kind=model
	owner=player
	rows=levels
	level=rank
	stats=PackedInt32Array(rows[level-1])
	if not record.is_empty():
		# BASIC stores four current/max pairs followed by the remaining 25 fields.
		for i in range(4,29): stats[i]=int(record[i+8])
	for i in 4:
		hp[i]=stats[i] if record.is_empty() else int(record[4+i*2])
		maximum[i]=stats[i] if record.is_empty() else int(record[5+i*2])
	remember_limits()

func can_study(university:int) -> bool:
	return alive and threshold>0 and level<SCHOOL_CAP and university==Kind.SCHOOL+race

func gain_credit(academy:=false) -> bool:
	if not alive or threshold==0 or level>=(SCHOOL_CAP if academy else MAX_LEVEL): return false
	xp+=1
	if xp<(SCHOOL_XP if academy else threshold): return false
	xp=0
	var old:Array=rows[level-1]
	var next:Array=rows[level]
	level+=1
	for i in 4:
		var growth:=int(next[i])-int(old[i])
		maximum[i]=maxi(0,maximum[i]+growth)
		hp[i]=clampi(hp[i]+growth,0,maximum[i])
		full[i]=clampi(full[i]+growth,0,100)
	# Normal promotion leaves the original readiness reset value untouched.
	var reset:=stats[8]
	stats=PackedInt32Array(next)
	stats[8]=reset
	return true

func remember_limits():
	for i in 4: full[i]=clampi(maximum[i],0,100)

# Shares of the undamaged system: what is left and what can be repaired.
func share(system:int) -> Vector2:
	return (Vector2(hp[system],maximum[system])/maxi(1,full[system])).min(Vector2.ONE)

func lost(system:int) -> int:
	return maxi(0,full[system]-maximum[system])

func shows_bar() -> bool:
	return share(System.SHIELD).x<1

func divisor(system:int) -> int:
	if hp[system]==0: return 5 if system==System.ENGINE else 14
	if 2*hp[system]<=maximum[system]: return 2 if system==System.ENGINE else 4
	return 1

func can_step(draw:int) -> bool:
	var d:=divisor(System.ENGINE)
	return alive and (draw%2==1 if d==2 else draw%d==0)

func recharge(draw:int):
	if alive and readiness<READY and (kind in Kind.SCHOOLS or draw%divisor(System.TECH)==0):
		readiness+=1

func spend_charge() -> bool:
	if not alive or readiness<READY: return false
	# CD 0xD574 and 0xD81D. The short reset still requires Tech ticks.
	follow_up=kind in [Kind.TECH_DISRUPTOR,Kind.PENETRATOR] and level==MAX_LEVEL and not follow_up
	readiness=8 if follow_up else mini(READY,stats[8])
	return true

# Alternating current and maximum damage, negative values repair.
func roll_effect(rng:RandomNumberGenerator) -> PackedInt32Array:
	if (is_flagship and not armed_flagship) or not alive: return PackedInt32Array()
	return roll_pairs(stats,12,rng)

static func roll_pairs(values:PackedInt32Array,start:int,rng:RandomNumberGenerator) -> PackedInt32Array:
	var effect:=PackedInt32Array()
	for i in range(start,start+16,2):
		effect.append(values[i+1]+int(rng.randi()%maxi(1,values[i])))
	return effect

# CD 0x16062, evaluated before the impact changes subsystem health.
func shield_damage(effect:PackedInt32Array) -> int:
	var spill:=0
	if hp[System.ENGINE]==0: spill+=effect[2]
	if hp[System.TECH]==0: spill+=effect[4]
	return effect[0]+spill

# CD 0x16289–0x162EE. Class 4 turrets can change sides. Class 2 carriers
# lose their shields. Teleportal is the only capturable class 5 station.
func can_be_captured() -> bool:
	if alien: return false
	if is_building: return kind in Kind.TURRETS or kind==Kind.TELEPORTAL
	return is_ship and not is_flagship and kind not in Kind.CARRIERS

func apply_effect(effect:PackedInt32Array, source_owner:int):
	assert(effect.size()==8)
	if not alive: return
	var shield:=shield_damage(effect)
	for i in 4:
		maximum[i]=clampi(maximum[i]-effect[2*i+1],0,100)
		var damage:=shield if i==System.SHIELD else effect[2*i]
		hp[i]=clampi(hp[i]-damage,0,maximum[i])
	for i in 4: full[i]=maxi(full[i],maximum[i])
	if hp[System.CONTROL]==0 and source_owner>=0:
		if can_be_captured():
			owner=source_owner
			hp[System.CONTROL]=maximum[System.CONTROL]
		else:
			hp[System.SHIELD]=0
			maximum[System.SHIELD]=0
