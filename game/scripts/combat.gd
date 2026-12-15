extends RefCounted

const Sim=preload("mission.gd")
const EXPLORER:=33
const BASE:=53
const SHOT_SOUND:=11
const HIT_SOUND:=13
const LOSS_SOUND:=16

class Shot:
	var source:Sim.Unit
	var target:Sim.Unit
	var pos:Vector2
	var direction:Vector2
	var primary:int
	var secondary:int
	var speed:int
	var locked:=false
	var age:=0.0

class Flash:
	var pos:Vector2
	var age:=0.0
	var destroyed:bool

var sim:Sim
var shots:Array[Shot]=[]
var flashes:Array[Flash]=[]
var targets:Dictionary={}
var contacts:=0
var flight_fraction:=0.0

func _init(model:Sim):
	sim=model

func in_range(u:Sim.Unit,v:Sim.Unit) -> bool:
	var diff:=(u.pos-v.pos).abs()
	# DOS compares the greater coordinate difference with range plus target size.
	return v.alive and v.owner!=u.owner and maxf(diff.x,diff.y)<u.stats[10]+21

func acquire(u:Sim.Unit) -> Sim.Unit:
	var current:Sim.Unit=targets.get(u)
	if current and current in sim.units and in_range(u,current): return current
	var best:Sim.Unit
	var distance:=INF
	for v in sim.units:
		if not in_range(u,v): continue
		var d:=u.pos.distance_squared_to(v.pos)
		if d<distance:
			distance=d
			best=v
	targets[u]=best
	return best

func launch(u:Sim.Unit,v:Sim.Unit):
	if not u.spend_charge(): return
	var count:=u.volley_size
	for i in count:
		var s:=Shot.new()
		s.source=u
		s.target=v
		s.speed=u.stats[6]
		s.primary=sector(v.pos-u.pos)
		var offset:=4
		if count==2:
			offset=(4 if i==0 else -4) if u.kind==BASE else (-4 if i==0 else 4)
		s.secondary=posmod(s.primary+offset,16)
		s.direction=step_vector(s.primary)
		s.pos=u.pos
		if u.kind==BASE: s.pos.y-=8
		if u.kind==BASE or i==count-1: s.pos+=s.direction*s.speed
		shots.append(s)
	sim.sound.emit(SHOT_SOUND+int(u.kind==BASE))

func impact(s:Shot):
	var u:=s.source
	var v:=s.target
	sim.contact(u,v)
	contacts+=1
	var f:=Flash.new()
	f.destroyed=not v.alive
	f.pos=v.pos if f.destroyed else s.pos
	flashes.append(f)
	if f.destroyed:
		targets.erase(v)
		# The two Terran types in the exercise leave solinite and a crystal.
		sim.resources[v.pos]=106
		sim.resources[v.pos+Vector2(sim.rng.randi_range(-12,12),12)]=103
		sim.sound.emit(LOSS_SOUND)
	else:
		sim.sound.emit(HIT_SOUND+sim.rng.randi_range(0,2))

func update(dt:float):
	for f in flashes:
		f.age+=dt
	flashes=flashes.filter(func(f): return f.age<(0.48 if f.destroyed else 0.2))
	for u in sim.units:
		if u.kind not in [EXPLORER,BASE] or not u.alive: continue
		var v:=acquire(u)
		if not v: continue
		var facing:=u.pos.angle_to_point(v.pos)+PI/2
		if u.course.is_empty(): u.heading=rotate_toward(u.heading,facing,dt*7)
		if absf(angle_difference(u.heading,facing))<=PI/16:
			launch(u,v)
	flight_fraction+=dt*Sim.READINESS_HZ
	while flight_fraction>=1.0-0.000001:
		flight_fraction-=1.0
		fly()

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

func steer(n:int,goal:int,period:int) -> int:
	if n==goal or (period>1 and turn_draw()%period!=0): return n
	return posmod(n+(1 if posmod(goal-n,16)<=8 else -1),16)

# Guided mode 1, 0x1E8BD. Both headings contribute to the displacement.
func guide(s:Shot) -> bool:
	var delta:=(s.target.pos-s.pos).abs()
	if maxf(delta.x,delta.y)<50: s.locked=true
	var goal:=sector(s.target.pos-s.pos)
	for i in 2: s.primary=steer(s.primary,goal,1 if s.locked else 3)
	s.secondary=steer(s.secondary,s.primary,1 if s.locked else 4)
	s.direction=step_vector(s.primary)
	s.pos+=(s.direction+step_vector(s.secondary))*s.speed
	delta=(s.target.pos-s.pos).abs()
	return maxf(delta.x,delta.y)<10

func fly():
	var active:Array[Shot]=[]
	for s in shots:
		s.age+=1.0/Sim.READINESS_HZ
		if s.age>6 or not s.source.alive or not s.target.alive or s.source.owner==s.target.owner: continue
		if guide(s): impact(s)
		else: active.append(s)
	shots=active
