extends SceneTree
# Dump static occupancy and routes for random pairs of 2x2 anchors.
# Input of tools/compare_routes.py: --script res://tests/route_dump.gd -- /tmp/routes.json
const Sim=preload("res://scripts/mission.gd")
const Planner=preload("res://scripts/simulation/planner.gd")
func _initialize():
	var galaxy:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))
	var args:=OS.get_cmdline_user_args()
	var shift:=int(args[1]) if args.size()>1 else 0
	var out:={}
	for key in galaxy:
		var id:=int(key)
		var sim:=Sim.new(id)
		var nav=sim.movement.nav
		var solid:=[]
		for y in Sim.GRID.y:
			for x in Sim.GRID.x:
				var hit:=Vector2i(x,y) in sim.terrain_solid
				solid.append(int(hit))
		for u in sim.units:
			if u.kind<50 and u.kind!=Sim.Kind.PACK: continue
			var a:=Vector2i((u.bounds.position/Sim.CELL).round())
			var n:=Vector2i((u.bounds.size/23.0).round())
			for y in range(a.y,a.y+n.y):
				for x in range(a.x,a.x+n.x):
					if x>=0 and y>=0 and x<Sim.GRID.x and y<Sim.GRID.y: solid[y*Sim.GRID.x+x]=1
		var rng:=RandomNumberGenerator.new()
		rng.seed=id+shift
		var pairs:=[]
		var tries:=0
		while pairs.size()<60 and tries<6000:
			tries+=1
			var s:=Vector2i(rng.randi_range(1,Sim.GRID.x-3),rng.randi_range(2,Sim.GRID.y-2))
			var g:=Vector2i(rng.randi_range(1,Sim.GRID.x-3),rng.randi_range(2,Sim.GRID.y-2))
			if nav.is_point_solid(s) or nav.is_point_solid(g) or (s-g).abs().x+(s-g).abs().y<20: continue
			var row:=[s.x,s.y,g.x,g.y]
			var ok:=true
			for bends in [false,true]:
				var cells:=[]
				for p in sim.movement.grid_route(nav,s,g,false,bends):
					var c:=Vector2i(((p-nav.offset)/Sim.CELL).round())
					cells.append([c.x,c.y])
				if cells.is_empty(): ok=false
				row.append(cells)
			var plan:=Planner.new(nav,Vector2i(2,2))
			row.append(plan.route(s,g).map(func(c): return [c.x,c.y]))
			if ok: pairs.append(row)
		# nav solids, to prove that both sides test the same footprint
		var hulls:=[]
		for y in Sim.GRID.y:
			for x in Sim.GRID.x: hulls.append(int(nav.is_point_solid(Vector2i(x,y))))
		out[id]={solid=solid,hulls=hulls,pairs=pairs}
	var f:=FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	print("maps ",out.size()," grid ",Sim.GRID)
	quit()
