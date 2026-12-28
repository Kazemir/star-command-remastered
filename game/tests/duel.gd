extends RefCounted

const Sim=preload("res://scripts/mission.gd")
const Combat=preload("res://scripts/combat.gd")
const FIELD:=Vector2(624,384)
const DT:=Sim.STEP_DT
var sim:=Sim.new()
var battle:Combat=sim.battle
var opponent:Sim.Unit
var running:=false
var ended:=false
var count:int
var fraction:=0.0
var support:=false

func _init(size:=1, mobile_enemy:=false, stations:=false):
	support=stations
	count=size
	sim.fog_enabled=false
	sim.units.clear()
	sim.schools.clear()
	sim.explorers.clear()
	sim.selected.clear()
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.mother=null
	sim.academy=null
	opponent=sim.spawn(33 if mobile_enemy else 53,1,Vector2(479,192),"")
	opponent.heading=-PI/2 if mobile_enemy else 0
	opponent.computer_pilot=mobile_enemy
	for i in size:
		var y:=192 if size==1 else 120+48*i
		var scout:=sim.spawn(33,0,Vector2(119,y),"")
		scout.heading=PI/2
		for credit in 15: scout.gain_credit(true)
		sim.explorers.append(scout)
	if support:
		sim.spawn(55,0,Vector2(423,192),"Bomb")
		sim.spawn(68,0,Vector2(71,312),"Repair Matrix").readiness=Sim.State.READY
	sim.selected.assign(sim.explorers)
	sim.movement.rebuild_paths()

func start():
	if ended: return
	if sim.time==0 and not sim.selected.is_empty() and sim.selected[0].mobile: attack()
	running=true

func halt():
	sim.commands.halt()

func attack():
	# Preserve vertical order so ships do not block each other crossing lanes.
	if sim.selected.any(func(u): return not battle.in_range(u,opponent)):
		var line:=sim.selected.duplicate()
		line.sort_custom(func(a,b): return a.pos.y<b.pos.y)
		var destinations:={}
		var origin:=Vector2.ZERO
		for u in line: origin+=u.pos
		var approach:Vector2=(origin/line.size()).direction_to(opponent.pos)
		var center:Vector2=(opponent.pos-approach*144).clamp(Vector2(71,72),FIELD-Vector2(71,72))
		center.y=clampf(center.y,120,FIELD.y-120)
		for i in line.size():
			destinations[line[i]]=center+Vector2(0,(2*i-line.size()+1)*Sim.CELL)
		sim.commands.order(center,false,destinations)
	else:
		sim.commands.halt()
	for u in sim.selected: battle.focus(u,opponent)
	running=true

func command(point:Vector2):
	if ended or sim.selected.is_empty(): return
	if sim.selected[0].kind==68:
		if sim.commands.order(point): running=true
		return
	if opponent.bounds.grow(6).has_point(point):
		attack()
	else:
		if sim.commands.order(point.clamp(Vector2(71,72),FIELD-Vector2(71,72))):
			for u in sim.selected: battle.forget(u)
		running=true

func advance(dt:float):
	if not running: return
	fraction+=dt
	while fraction+0.0000001>=DT:
		fraction-=DT
		sim.time+=DT
		if ended:
			# Let the last explosion finish without resolving another hit.
			battle.fx.advance()
			if battle.fx.flashes.is_empty() and not battle.fx.destruction.active():
				running=false
				break
			continue
		sim.step_units()
		battle.update()
		if sim.selected.is_empty(): sim.selected.assign(sim.explorers)
		if not opponent.alive or sim.explorers.is_empty():
			ended=true
			battle.shots.clear()
			battle.repairs.clear()
			for u in sim.explorers: u.course.clear()
