extends SceneTree

# Full mission ticks. The windowed pass uses the actual sector, HUD and camera
# with 3 rendered frames per tick. No transitions, saves or player input.
const Sim=preload("res://scripts/mission.gd")
const TICKS:=1100
const WINDOW:=120
const STRESS:=450
var app
var failed:=false

func _initialize():
	run.call_deferred()

func run():
	if DisplayServer.get_name()!="headless":
		Engine.max_fps=60
		app=load("res://training.tscn").instantiate()
		app.prefs.path=""
		root.add_child(app)
		app.set_physics_process(false)
		app.controls.set_process_input(false)
		app.session.movie.stop()
		app.session.movie.hide()
		app.zoom=1.2
		print("Window ",root.size," renderer ",RenderingServer.get_video_adapter_name())
	for id in [21,24,31]:
		await measure(id,false)
	await measure(31,true)
	if not app:
		measure_reorder()
		for id in [24,45]: measure_attack(id)
	quit(int(failed))

func distribution(values:Array[int]) -> String:
	if values.is_empty(): return "none"
	var sorted:=values.duplicate()
	sorted.sort()
	return "avg %.3f p95 %.3f p99 %.3f max %.3f ms" % [
		float(values.reduce(func(a,b): return a+b,0))/values.size()/1000,
		sorted[ceili(.95*sorted.size())-1]/1000.0,sorted[ceili(.99*sorted.size())-1]/1000.0,sorted.back()/1000.0]

# Separate staged battle near the southwest tower battery. Keep the original
# sector and AI, place extra scouts only on unobstructed cells.
func deploy(m:Sim) -> bool:
	m.selected.clear()
	for y in range(102,80,-2):
		for x in range(8,34,2):
			var cell:=Vector2i(x,y)
			var pos:=m.nav.get_point_position(cell)
			if m.nav.is_point_solid(cell) or m.occupied(Rect2(pos-Sim.SHIP/2,Sim.SHIP)): continue
			var u:=m.spawn(33,0,pos,"Explorer")
			m.explorers.append(u)
			m.selected.append(u)
			if m.selected.size()==48:
				# Only the Shift convoy still plans by regions at the click.
				return m.commands.order(m.nav.get_point_position(Vector2i(19,110)),true)
	return false

func build_tower(m:Sim) -> bool:
	for y in range(-5,6):
		for x in range(-5,6):
			var point:=m.mother.pos+Vector2(x,y)*Sim.CELL
			if m.construction.site_issue(m.construction.site(57,point)).is_empty():
				return m.construction.build(57,point)
	return false

func sector(id:int) -> Sim:
	seed(id)
	var m:=Sim.new(id,Vector2i(-1,-1),id)
	m.rng.seed=id
	m.battle.idle_rng.seed=id
	m.battle.fx.rng.seed=id
	m.battle.fx.destruction.rng.seed=id
	return m

func measure_reorder():
	var m:=sector(31)
	m.production=Sim.CAPACITY
	m.stock[103]+=2
	if not deploy(m) or m.movement.regions.is_empty() or not build_tower(m) or not m.movement.regions.is_empty():
		push_error("Expected tower to invalidate cached regions")
		failed=true
		return
	var target:=m.nav.get_point_position(Vector2i(19,110))
	var routes:Array=[]
	for i in 2:
		var before:=Time.get_ticks_usec()
		var accepted:=m.commands.order(target,true)
		var elapsed:=Time.get_ticks_usec()-before
		var paths:=m.selected.map(func(u): return u.course.duplicate())
		if not accepted or paths.size()!=48 or m.movement.regions.is_empty() or (i==1 and paths!=routes):
			push_error("Different routes after rebuilding regions")
			failed=true
		routes=paths
		print("order ", "cold" if i==0 else "warm", " ms=",elapsed/1000.0)

# 48 scouts around the flagship attack every enemy building in turn.
# The checksum covers routes and delays, so an optimisation must keep it.
func measure_attack(id:int):
	var m:=sector(id)
	m.battle.order_rng.seed=id
	m.fog_enabled=false
	m.selected.clear()
	var center:=m.cell_at(m.mother.pos)
	for radius in range(2,40,2):
		for x in range(-radius,radius+1,2):
			for y in range(-radius,radius+1,2):
				if maxi(absi(x),absi(y))!=radius or m.selected.size()==48: continue
				var cell:=center+Vector2i(x,y)
				if not m.nav.is_in_boundsv(cell) or m.nav.is_point_solid(cell): continue
				var pos:=m.nav.get_point_position(cell)
				if m.occupied(Rect2(pos-Sim.SHIP/2,Sim.SHIP)): continue
				m.selected.append(m.spawn(33,0,pos,"Explorer"))
	var times:Array[int]=[]
	var ticks:Array[int]=[]
	var digest:=0
	for target in m.units.duplicate():
		if target.owner<2 or target.kind<50: continue
		var before:=Time.get_ticks_usec()
		m.commands.order(target.pos)
		times.append(Time.get_ticks_usec()-before)
		# Every ship plans when its own delay of 2 to 16 ticks runs out.
		for i in 17:
			before=Time.get_ticks_usec()
			m.step_units()
			ticks.append(Time.get_ticks_usec()-before)
		for u in m.selected: digest=hash([digest,u.course,u.pos])
	if m.selected.size()!=48 or times.is_empty():
		push_error("Incomplete attack workload in sector %d"%id)
		failed=true
		return
	print("attack CAMP",id," ships=48 orders=",times.size()," ",distribution(times)," over50=",times.filter(func(t): return t>50000).size()," checksum=",digest)
	print("  planning ticks ",distribution(ticks)," over50=",ticks.filter(func(t): return t>50000).size())

func measure(id:int,stress:bool):
	var m:=sector(id)
	var start:=0
	var ticks:=TICKS
	if app:
		start=960 if id==24 else (400 if id==21 else 440)
		ticks=360 if stress else WINDOW
		for i in start: m.tick(Sim.STEP_DT)
		app.session.switch_field(m)
		app.hud.hint_index=-1
		app.hud.notification.remaining=0
		if stress:
			app.focus=Vector2(470,2500)
			app.update_camera()
		for i in 20: await process_frame
	var previous:=m.units.duplicate()
	var peak:=m.units.size()
	var builds:=0
	var contacts:int=m.battle.contacts
	var times:Array[int]=[]
	var frames:Array[int]=[]
	var busy:Array[int]=[]
	var shots:=0
	var explosions:=0
	var production:=0
	var player_build_us:=0
	var visible_shots:=0
	var visible_blasts:=0
	var last:=Time.get_ticks_usec()
	for i in range(start,start+ticks):
		if stress and i==STRESS:
			if not deploy(m):
				push_error("Scout deployment failed")
				failed=true
			# Model resources carried from an earlier sector.
			m.stock[103]+=2
			last=Time.get_ticks_usec()
		var before:=Time.get_ticks_usec()
		if stress and i==500:
			if not build_tower(m):
				push_error("Tower construction failed")
				failed=true
			player_build_us=Time.get_ticks_usec()-before
		m.tick(Sim.STEP_DT)
		var elapsed:=Time.get_ticks_usec()-before
		times.append(elapsed)
		peak=maxi(peak,m.units.size())
		for u in m.units:
			if u.owner>1 and not previous.has(u): builds+=1
		previous=m.units.duplicate()
		var fx=m.battle.fx.destruction
		if not fx.blasts.is_empty(): explosions+=1
		if not fx.fragments.is_empty() and fx.fragments.any(func(part): return part.row>=24): production+=1
		shots=maxi(shots,m.battle.shots.size())
		if fx.active() or not m.battle.shots.is_empty(): busy.append(elapsed)
		if app:
			var view:Rect2=app.world_rect()
			for shot in m.battle.shots:
				if view.has_point(shot.pos) and m.is_explored(Vector2i((shot.pos/Sim.CELL).floor())):
					visible_shots+=1
					break
			for blast in fx.blasts:
				var pos:Vector2=blast.pos+Vector2.ONE*blast.size()*.5
				if blast.delay<=0 and view.has_point(pos) and m.is_explored(Vector2i((pos/Sim.CELL).floor())):
					visible_blasts+=1
					break
			for frame in 3:
				await process_frame
				var now:=Time.get_ticks_usec()
				frames.append(now-last)
				last=now
		if m.finished or m.jump_to: break
	var hits:int=m.battle.contacts-contacts
	print("CAMP",id," stress=",stress," ticks=",times.size()," peak_units=",peak,
		" AI=",m.enemy_ai.sides.size()," builds=",builds," hits=",hits," peak_shots=",shots,
		" blast_ticks=",explosions," production_ticks=",production," player_build_us=",player_build_us)
	print("tick ",distribution(times)," slowest=",start+times.find(times.max())+1," over50=",times.filter(func(t): return t>50000).size()," active=",busy.size()," ",distribution(busy))
	if app: print("visible shot/blast ticks ",visible_shots,"/",visible_blasts," frames ",frames.size()," ",distribution(frames)," fps=",1000000.0*frames.size()/frames.reduce(func(a,b): return a+b,0))
	if times.size()!=ticks or builds==0 or production==0 or hits==0 or (stress and explosions==0) \
			or (app and (visible_shots==0 or (stress and visible_blasts==0))):
		push_error("Incomplete campaign workload in sector %d stress=%s" % [id,stress])
		failed=true
