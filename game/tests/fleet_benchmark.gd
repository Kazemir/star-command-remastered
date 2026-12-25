extends SceneTree

# Optional headless benchmark. No time thresholds in the regression suite.
const Sim=preload("res://scripts/mission.gd")
const TICKS:=30

func _initialize():
	for count in [50,100,150,300,600]:
		measure(count)
	quit()

func measure(count:int):
	var sim:=Sim.new()
	sim.units.clear()
	sim.selected.clear()
	sim.explorers.clear()
	sim.mother=null
	sim.academy=null
	sim.schools.clear()
	sim.resources.clear()
	sim.terrain_solid.clear()
	sim.movement.rebuild_paths()
	sim.rng.seed=1234
	sim.battle.idle_rng.seed=1234
	for i in count:
		var position:=Vector2(503+i%15*48,600+floori(i/15.0)*48)
		var ship:=sim.spawn(33,0,position,"Explorer")
		sim.selected.append(ship)
		sim.explorers.append(ship)
	sim.movement.region_for(sim.cell_at(sim.selected[0].pos))
	var start:=Time.get_ticks_usec()
	var sent:=sim.commands.order(Vector2(2303,1440))
	var order_us:=Time.get_ticks_usec()-start
	assert(sent and sim.selected.all(func(u): return not u.course.is_empty()))
	var peak_us:=0
	var peak_tick:=0
	var digest:=0
	var movement:=0
	var combat:=0
	var sight:=0
	# Match the order of the three measured phases in step_mission().
	for tick in TICKS:
		sim.time+=Sim.STEP_DT
		start=Time.get_ticks_usec()
		sim.step_units()
		var moved:=Time.get_ticks_usec()
		sim.update_exploration()
		var revealed:=Time.get_ticks_usec()
		sim.battle.update()
		var end:=Time.get_ticks_usec()
		if end-start>peak_us:
			peak_us=end-start
			peak_tick=tick+1
		# Compare the entire run, including detours. Keep this outside the timings.
		for ship in sim.units:
			digest=hash([digest,ship.pos,ship.course,ship.waiting,ship.moving])
		movement+=moved-start
		sight+=revealed-moved
		combat+=end-revealed
	var divisor:=1000.0*TICKS
	print("%d ships | order %.2f ms | per tick: movement %.2f ms, sight %.2f ms, combat %.2f ms, subtotal %.2f ms" % [
		count,order_us/1000.0,movement/divisor,sight/divisor,combat/divisor,(movement+sight+combat)/divisor])
	print("Peak %.2f ms at tick %d | trajectory checksum %d" % [peak_us/1000.0,peak_tick,digest])
