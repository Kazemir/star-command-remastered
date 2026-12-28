extends SceneTree
# Port side of tools/cd_arena.py. Args after --: input json, output json.
const Sim=preload("res://scripts/mission.gd")

func _init():
	var a:=OS.get_cmdline_user_args()
	var job:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(a[0]))
	var out={} if job.mode=="battle" else []
	for n in range(int(job.from),int(job.to)):
		if job.mode=="sector": out.append(cross(job,n))
		else:
			for sc in job.scenarios: out.get_or_add(sc.name,[]).append(fight(sc,n,job.marks))
	var f:=FileAccess.open(a[1],FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()

func seeded(sim:Sim,n:int):
	sim.rng.seed=hash([n,"a"])
	sim.battle.order_rng.seed=hash([n,"b"])
	sim.battle.idle_rng.seed=hash([n,"c"])

func cross(spec:Dictionary,n:int) -> Dictionary:
	var sim:=Sim.new(int(spec.sector),Vector2i(spec.entry[0],spec.entry[1]),n)
	seeded(sim,n)
	var f:=sim.mother
	var route:Array=spec.route.duplicate()
	var out:=[]
	var since:=0
	var sent:=0
	var goal:=Vector2i.ZERO
	var t:=1
	while t<=int(spec.ticks):
		if sim.finished or not f.alive or f not in sim.units: break
		var at:=Vector2i((f.hull_anchor()/24).floor())
		if route.size():
			var due:bool=t==int(spec.at[sent]) if spec.has("at") else since==0 or (at==goal and not f.moving) or t-since>int(spec.patience)
			if due:
				var g:Array=route.pop_front()
				goal=Vector2i(g[0],g[1])
				since=t
				sent+=1
				sim.selected.assign([f])
				sim.commands.order(Vector2(goal)*24+sim.nav.offset)
		sim.step_mission()
		if t%100==0: out.append(f.hp[0])
		t+=1
	return {"shield":out,"ticks":mini(t,int(spec.ticks))}

func fight(sc:Dictionary,n:int,marks:Array) -> Array:
	var sim:=Sim.new(21,Vector2i(12,12),n)
	sim.data.enemy_plans=[]
	sim.units.assign([sim.mother])
	sim.explorers.clear()
	seeded(sim,n)
	var us:=[]
	for raw in sc.records:
		var u:=sim.spawn(int(raw[1]),int(raw[0]),Vector2(raw[2],raw[3])*24,"",raw)
		u.pos+=Vector2(u.frame.size.x*0.5,23-u.frame.size.y*0.5)
		u.home=u.pos
		us.append(u)
	sim.movement.rebuild_paths()
	var got:=[]
	for t in range(1,int(marks[-1])+1):
		sim.step_mission()
		if float(t) in marks or t in marks:
			var row:=[]
			for u in us:
				if u not in sim.units: row.append(null)
				else:
					var p:Vector2=u.hull_anchor()
					row.append([u.owner,u.hp[0],u.hp[1],u.hp[2],u.hp[3],u.level,u.xp,p.x,p.y])
			got.append(row)
	return got
