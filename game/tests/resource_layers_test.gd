extends SceneTree

# Requires a real renderer. Run with --audio-driver Dummy --path game
# --script res://tests/resource_layers_test.gd. Compare opaque pixels only.

const Sim=preload("res://scripts/mission.gd")
var sim:=Sim.new()
var sector=preload("res://scenes/world/sector.tscn").instantiate()
var view:=SubViewport.new()

func _initialize():
	run.call_deferred()

func shot() -> Image:
	sector.refresh()
	await process_frame
	RenderingServer.force_draw()
	return view.get_texture().get_image()

func run():
	view.size=Vector2i(96,96)
	view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	view.transparent_bg=true
	root.add_child(view)
	view.add_child(sector)
	sector.setup(sim)
	sector.position=Vector2(48,48)-sim.mother.pos
	sector.get_node("Terrain").hide()
	sector.fog.hide()
	sim.selected.clear()
	sim.resources.clear()
	var hull:Image=await shot()
	var failed:=false
	for item in [[102,1],[106,2],[106,3]]:
		sim.resources.clear()
		sim.mining.add_deposit(sim.mother.pos,item[0],item[1],0)
		sector.units.hide()
		var mineral:Image=await shot()
		sector.units.show()
		var both:Image=await shot()
		var matches:=0
		var total:=0
		for i in range(36,60):
			for j in range(36,60):
				var color:=mineral.get_pixel(i,j)
				if color.a<1 or hull.get_pixel(i,j).a<1 or color==hull.get_pixel(i,j): continue
				total+=1
				if both.get_pixel(i,j)==color: matches+=1
		print(item," visible over hull: ",matches,"/",total)
		if matches!=total or total==0: failed=true
	quit(1 if failed else 0)
