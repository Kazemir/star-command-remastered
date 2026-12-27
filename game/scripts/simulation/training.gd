extends "component.gd"

var next_training := 0.25

func eligible(u:Sim.Unit, school:Sim.Unit) -> bool:
	if not u.mobile or not u.course.is_empty() or school.owner!=u.owner or not school.alive: return false
	if u==sim.mother:
		if u.pos.distance_to(school.pos)>85: return false
	elif not school.bounds.grow(Sim.CELL+4).has_point(u.pos): return false
	if u!=sim.mother: return u.can_study(school.kind)
	var branch:Sim.Research=sim.research[school.kind]
	return branch.completed()<branch.total()

func can_train(u:Sim.Unit) -> bool:
	for school in sim.schools:
		if eligible(u,school): return true
	return false

func study(kind:int):
	var branch:Sim.Research=sim.research[kind]
	var discovered:=branch.learn()
	if discovered.is_empty(): return
	sim.notice.emit("Открыто   ·   "+discovered)
	sim.sound.emit(Sim.TECH_SOUND[kind])

func train():
	if sim.time+0.000001<next_training: return
	next_training=sim.time+Sim.PULSE_INTERVAL
	var pulse:=false
	var promoted:=false
	for school in sim.schools:
		if eligible(sim.mother,school):
			sim.mother.start_wave(Sim.Wave.GREEN,sim.time)
			pulse=true
			study(school.kind)
		for u in sim.units:
			if u==sim.mother or not eligible(u,school): continue
			pulse=true
			if u.gain_credit(true):
				u.start_wave(Sim.Wave.LEVEL,sim.time)
				promoted=true
			else:
				u.start_wave(Sim.Wave.GREEN,sim.time)
	if sim.sector_id:
		for school in sim.units:
			if school.owner<2 or school.kind not in sim.research or not school.alive: continue
			for u in sim.units:
				if u.owner!=school.owner or u.campaign_tag<=0 or not u.course.is_empty(): continue
				if u.can_study(school.kind) and school.bounds.grow(Sim.CELL+4).has_point(u.pos):
					# CD 0x11FB9 promotes without forcing a new group order.
					var level_up:=u.gain_credit(true)
					u.start_wave(Sim.Wave.LEVEL if level_up else Sim.Wave.GREEN,sim.time)
	if pulse: sim.sound.emit(Sim.LEARN_SOUND)
	if promoted: sim.sound.emit(Sim.LEVEL_SOUND)
