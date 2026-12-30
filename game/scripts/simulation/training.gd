extends "component.gd"

# CD 0x1381C: hulls touch, corners included. Ships stop on whole cells.
func eligible(u:Sim.Unit, school:Sim.Unit) -> bool:
	if not u.mobile or u.under_way or not touches(u,school): return false
	if u!=sim.mother: return u.can_study(school.kind)
	var branch:Sim.Research=sim.research[school.kind]
	return branch.completed()<branch.total()

func touches(u:Sim.Unit,school:Sim.Unit) -> bool:
	return school.alive and school.owner==u.owner and school.bounds.grow(Sim.CELL/2).intersects(u.bounds)

func can_train(u:Sim.Unit) -> bool:
	for school in sim.schools:
		if eligible(u,school): return true
	return false

func study(kind:int):
	var branch:Sim.Research=sim.research[kind]
	var discovered:=branch.learn()
	if discovered.is_empty(): return
	sim.notice.emit("Открыто   ·   "+discovered)
	sim.sound.emit(Fx.TECH[kind-Sim.Research.COMPUTRON],Vector2.INF)

# CD 0x119F0 runs in the building's turn among the guns. The recharge
# starts over even with nobody to teach.
func work(school:Sim.Unit):
	if school.readiness<Sim.State.READY or sim.rng.randi()%10!=0: return
	teach(school)

func teach(school:Sim.Unit):
	school.readiness=school.stats[8]
	var pulse:=false
	var promoted:=false
	for u in sim.units:
		if school.owner!=0:
			# 0x11A4D only waits for the current step to end.
			if u.moving or not u.can_study(school.kind) or not touches(u,school): continue
		elif not eligible(u,school): continue
		if u==sim.mother:
			study(school.kind)
			u.start_wave(Sim.Wave.GREEN,sim.time)
			pulse=true
			continue
		# 0x11FB9 promotes without forcing a new group order.
		var level_up:=u.gain_credit(true)
		u.start_wave(Sim.Wave.LEVEL if level_up else Sim.Wave.GREEN,sim.time)
		if school.owner==0:
			pulse=true
			promoted=promoted or level_up
	if pulse: sim.sound.emit(Fx.LEARN,school.pos)
	if promoted: sim.sound.emit(Fx.LEVEL,school.pos)
