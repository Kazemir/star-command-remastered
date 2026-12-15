extends RefCounted

const Sim=preload("mission.gd")
const EXPLORER:=33
const BASE:=53
const DRIVER:=51
const DRIVER_SOUND:=17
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
	var endpoint:Vector2
	var remaining:=0
	var age:=0.0

class Flash:
	var pos:Vector2
	var age:=0.0
	var destroyed:bool

var model_ref:WeakRef
var sim:Sim:
	get: return model_ref.get_ref()
var heat:Dictionary={}
var cooling:Dictionary={}
var shots:Array[Shot]=[]
var flashes:Array[Flash]=[]
var targets:Dictionary={}
# Separate pointers in DOS: current firing target and destination (+4).
var pursuit:Dictionary={}
var goal_cells:Dictionary={}
var rescan:Dictionary={}
var contacts:=0

func _init(model:Sim):
	model_ref=weakref(model)

func in_range(u:Sim.Unit,v:Sim.Unit) -> bool:
	var diff:=(u.pos-v.pos).abs()
	# DOS compares the greater coordinate difference with range plus target size.
	return can_target(u,v) and maxf(diff.x,diff.y)<u.stats[10]+21

func can_target(u:Sim.Unit,v:Sim.Unit) -> bool:
	# BASIC has two computer factions and a usable neutral exit portal.
	return v.alive and v.kind!=54 and (u.owner==0)!=(v.owner==0)

func hostile(u:Sim.Unit,v:Sim.Unit) -> bool:
	return v!=null and v in sim.units and can_target(u,v)

func forget(u:Sim.Unit):
	heat.erase(u)
	cooling.erase(u)
	targets.erase(u)
	pursuit.erase(u)
	goal_cells.erase(u)
	rescan.erase(u)

func focus(u:Sim.Unit,v:Sim.Unit):
	forget(u)
	pursuit[u]=v
	goal_cells[u]=sim.cell_at(v.pos)
	rescan[u]=true

func acquire(u:Sim.Unit) -> Sim.Unit:
	var preferred:Sim.Unit=pursuit.get(u)
	if u.owner==0 and hostile(u,preferred) and in_range(u,preferred):
		targets[u]=preferred
		return preferred
	var current:Sim.Unit=targets.get(u)
	if hostile(u,current) and in_range(u,current): return current
	targets.erase(u)
	if u.owner!=0 and u.readiness<Sim.State.READY: return null
	var best:Sim.Unit
	var chase:Sim.Unit
	var distance:=INF
	for v in sim.units:
		if not can_target(u,v): continue
		if in_range(u,v):
			# Player scan keeps the last match. Computer ties keep the first.
			if u.owner==0 or not best or v.hp[0]<best.hp[0]: best=v
		elif u.owner!=0 and u.kind==EXPLORER:
			var diff:=(u.pos-v.pos).abs()
			var d:=maxf(diff.x,diff.y)
			if d<u.stats[10]+21+400 and d<distance:
				distance=d
				chase=v
	if best: targets[u]=best
	if u.owner!=0 and u.kind==EXPLORER:
		var next:=best if best else chase
		if next!=preferred:
			goal_cells.erase(u)
			if next: pursuit[u]=next
			else:
				pursuit.erase(u)
				u.course.clear()
				u.moving=false
	return best

func follow(u:Sim.Unit):
	var v:Sim.Unit=pursuit.get(u)
	if not v or u.kind!=EXPLORER: return
	if not hostile(u,v):
		forget(u)
		u.course.clear()
		u.moving=false
		return
	if in_range(u,v):
		# Complete the reserved cell, then turn without drifting toward the target.
		u.course.resize(1 if u.moving and not u.course.is_empty() else 0)
		goal_cells.erase(u)
		return
	var cell:=sim.cell_at(v.pos)
	if goal_cells.has(u):
		var delta:Vector2i=(cell-goal_cells[u]).abs()
		if not u.course.is_empty() and (max(delta.x,delta.y)<2 or sim.rng.randi()%30!=0): return
	if sim.route([u],v.pos): goal_cells[u]=cell

func respond(u:Sim.Unit):
	# 0x16076: computer scouts request a fresh scan, not a forced attacker.
	if u.owner==0 or u.kind!=EXPLORER or not u.alive: return
	if targets.has(u):
		u.course.clear()
		u.moving=false
	forget(u)
	rescan[u]=true

# BASIC Mass Driver, CD 0x108FD: mode 0, fixed destination and burst pauses.
func fire_driver(u:Sim.Unit,v:Sim.Unit):
	if cooling.has(u) or not u.spend_charge(): return
	var s:=Shot.new()
	s.source=u
	s.target=v
	s.speed=u.stats[6]
	s.pos=u.pos+Vector2.UP*8
	var width:=u.stats[4]
	var dy:=int(sim.rng.randi()%width)-(width>>1)
	var dx:=int(sim.rng.randi()%width)-(width>>1)
	s.endpoint=v.pos+Vector2(dx,dy)
	var delta:=s.endpoint-s.pos
	var distance:=maxf(absf(delta.x),absf(delta.y))
	s.direction=delta/maxf(distance,1.0)
	s.remaining=floori(distance/s.speed)
	u.heading=sector(delta)*PI/8
	shots.append(s)
	heat[u]=heat.get(u,0)+5
	if heat[u]>50: cooling[u]=true
	sim.sound.emit(DRIVER_SOUND)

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
	var owner:=v.owner
	sim.contact(u,v)
	if not v.alive or v.owner!=owner: forget(v)
	else: respond(v)
	contacts+=1
	var f:=Flash.new()
	f.destroyed=not v.alive
	f.pos=v.pos if f.destroyed else s.pos
	flashes.append(f)
	if f.destroyed:
		if v.kind in [EXPLORER,BASE]:
			sim.resources[v.pos]=106
			sim.resources[v.pos+Vector2(sim.rng.randi_range(-12,12),12)]=103
		sim.sound.emit(LOSS_SOUND)
	else:
		sim.sound.emit(HIT_SOUND+sim.rng.randi_range(0,2))

func update():
	for f in flashes:
		f.age+=Sim.STEP_DT
	flashes=flashes.filter(func(f): return f.age<(0.48 if f.destroyed else 0.2))
	for u in sim.units:
		if u.kind not in [EXPLORER,BASE,DRIVER] or not u.alive: continue
		if cooling.has(u):
			heat[u]-=1
			if heat[u]<=0: cooling.erase(u)
		if u.owner!=0 and u.kind==EXPLORER: u.computer_pilot=true
		var forced:=rescan.erase(u)
		var preferred:Sim.Unit=pursuit.get(u)
		var explicit_target:=u.owner==0 and hostile(u,preferred) and in_range(u,preferred)
		var scan:=forced or explicit_target or targets.has(u) or sim.rng.randi()%10==0
		var v:Sim.Unit=acquire(u) if scan else null
		follow(u)
		if not v: continue
		if u.kind==DRIVER:
			fire_driver(u,v)
			continue
		var goal:=sector(v.pos-u.pos)
		if u.course.is_empty(): u.turn_to(goal)
		if posmod(roundi(u.heading*8/PI),16)==goal:
			launch(u,v)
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
		s.age+=Sim.STEP_DT
		if s.age>6 or not s.source.alive or not s.target.alive or s.source.owner==s.target.owner: continue
		if s.source.kind==DRIVER:
			if s.remaining>0:
				s.remaining-=1
				s.pos=s.endpoint if s.remaining==0 else s.pos+s.direction*s.speed
				active.append(s)
			else:
				s.pos=s.endpoint
				var error:=(s.pos-s.target.pos).abs()
				if maxf(error.x,error.y)<26: impact(s)
			continue
		if guide(s): impact(s)
		else: active.append(s)
	shots=active

func draw_effects(canvas:CanvasItem,effects:Texture2D,origin:Vector2,scale_factor:float):
	for shot in shots:
		var angle:=wrapf(shot.direction.angle()+PI/2,-PI,PI)
		var index:=roundi(absf(angle)*8/PI)
		canvas.draw_set_transform(origin+shot.pos*scale_factor,0,Vector2(-1 if angle<0 else 1,1)*scale_factor)
		var row:=161 if shot.source.kind==DRIVER else (0 if shot.source.kind==EXPLORER else 23)
		canvas.draw_texture_rect_region(effects,Rect2(-11,-11,23,23),Rect2(index*23,row,23,23))
	canvas.draw_set_transform(origin,0,Vector2.ONE*scale_factor)
	for fx in flashes:
		var w:=46 if fx.destroyed else 23
		var idx:=mini(5 if fx.destroyed else 3,int(fx.age/(0.08 if fx.destroyed else 0.05)))
		canvas.draw_texture_rect_region(effects,Rect2(fx.pos-Vector2.ONE*w*.5,Vector2.ONE*w),Rect2(w*idx,69 if fx.destroyed else 46,w,w))
