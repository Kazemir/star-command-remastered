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
		var forward:=u.pos.direction_to(v.pos)
		var side:=0 if count==1 else (1 if i==0 else -1)
		s.pos=u.pos+forward*14+forward.orthogonal()*side*9
		s.direction=forward.rotated(side*PI/2)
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
	var active:Array[Shot]=[]
	for s in shots:
		s.age+=dt
		if s.age>6 or not s.source.alive or not s.target.alive or s.source.owner==s.target.owner: continue
		var goal:=s.pos.direction_to(s.target.pos)
		s.direction=s.direction.rotated(clampf(s.direction.angle_to(goal),-dt*7,dt*7))
		s.pos+=s.direction*s.source.stats[6]*dt*Sim.STEP_HZ
		if s.target.bounds.has_point(s.pos):
			impact(s)
		else:
			active.append(s)
	shots=active
