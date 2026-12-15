extends Node
# Full scene test. Send input in logical viewport coordinates, advance game time
# without waiting on the wall clock, and save images only in the temp directory.
var app
var failed := false

func snap(id, crop:=Rect2i()):
	await RenderingServer.frame_post_draw
	var img:=get_viewport().get_texture().get_image()
	if crop.has_area(): img=img.get_region(crop)
	var file:=OS.get_environment("TMPDIR").path_join("scr-"+id+".png")
	if file.is_relative_path(): file=OS.get_user_data_dir().path_join(file)
	img.save_png(file)
	print("snapshot ",file)

func snap_dos_view():
	# Match the 480x360 playfield inside the 640x480 DOS screen.
	var old_focus:Vector2=app.focus
	var old_zoom:float=app.zoom
	var scale:=get_viewport().get_texture().get_image().get_width()/get_viewport().get_visible_rect().size.x
	app.zoom=1.0/scale
	# Center the reference even if the full window extends past the map edge.
	app.camera.zoom=Vector2.ONE*app.zoom
	app.camera.position=Vector2(504,347)+(get_viewport().get_visible_rect().size/2-app.view_center())*scale
	app.camera.force_update_scroll()
	app.sector.zoom=app.zoom
	await step(0)
	var center:=Vector2i((app.view_center()*scale).round())
	await snap("native",Rect2i(center-Vector2i(240,180),Vector2i(480,360)))
	app.zoom=old_zoom
	app.focus=old_focus
	app.update_camera()

func click(p:Vector2,id:int=MOUSE_BUTTON_LEFT,shift:=false):
	for down in [true,false]:
		var e:=InputEventMouseButton.new()
		e.pressed=down
		e.position=p
		e.button_index=id
		e.shift_pressed=shift
		get_viewport().push_input(e,true)

func key(k:Key):
	for down in [true,false]:
		var e:=InputEventKey.new()
		e.pressed=down
		e.keycode=k
		e.physical_keycode=k
		get_viewport().push_input(e,true)

func check(ok:bool,what:String):
	if not ok:
		failed=true
		printerr("FAIL  ",what)
	else: print("OK  ",what)

func step(dt:int):
	for j in dt*60: app.sim.tick(1.0/60)
	await get_tree().process_frame
	await get_tree().process_frame

func check_sprites(m):
	var frame:int=m.bay_frame
	m.bay_frame=0
	check(app.sector.art(m.mother)==m.mother.frame,"idle mothership")
	m.bay_frame=7
	check(app.sector.art(m.mother).position.x==322,"open bay")
	m.bay_frame=15
	check(app.sector.art(m.mother).position.x==690,"delivery flash")
	m.bay_frame=frame
	var sheet:=Rect2(Vector2.ZERO,app.sector.atlas.get_size())
	var valid:=true
	for u in m.units:
		valid=valid and sheet.encloses(app.sector.art(u))
	check(valid,"all starting sprites fit the sheet")

func run(scene):
	app=scene
	await get_tree().create_timer(.25).timeout
	app.set_physics_process(false)
	var m=app.sim
	check_sprites(m)
	var before:float=m.time
	key(KEY_F2)
	await step(0)
	check(app.duel_view!=null and not app.sector.visible,"enter duel from BASIC")
	await snap("duel")
	click(app.duel_view.buttons["size"].get_center())
	await step(0)
	key(KEY_SPACE)
	var arena=app.duel_view.duel
	arena.sim.rng.seed=123
	arena.advance(5.5)
	await step(0)
	check(arena.count==4 and arena.battle.contacts>0,"group combat from UI")
	await snap("battle")
	key(KEY_V)
	key(KEY_SPACE)
	key(KEY_X)
	var mobile=app.duel_view.duel
	mobile.sim.rng.seed=123
	mobile.advance(7.5)
	await step(0)
	check(mobile.opponent.kind==33 and mobile.opponent.pos.x<479 and mobile.battle.contacts>0,"V switches to pursuing Explorer")
	await snap("pursuit")
	key(KEY_ESCAPE)
	await step(0)
	check(app.duel_view==null and app.sector.visible and app.sim==m and m.time==before,"resume original BASIC")
	click(app.hud.buttons["duel"].get_center())
	await step(0)
	check(app.duel_view!=null,"duel via header")
	key(KEY_F2)
	await step(0)
	await snap("initial")
	await snap_dos_view()
	await step(2)
	await snap("shuttle")
	click(app.project(m.target+Vector2.UP*33))
	check(m.selected==[m.find_type(61)],"select tall Academy")
	await step(0)
	await snap("academy")
	app.hud.left=0
	var center:Vector2=app.view_center()
	click(center,MOUSE_BUTTON_WHEEL_UP)
	check(app.zoom>1.8,"zoom")
	click(center,MOUSE_BUTTON_WHEEL_DOWN)
	click(app.hud.buttons["1"].get_center())
	check(m.selected.size()==4,"scout command")
	click(app.project(Vector2(431,240)),MOUSE_BUTTON_RIGHT,true)
	check(m.explorers.all(func(u): return u.convoy),"Shift + right click")
	click(app.project(m.target),MOUSE_BUTTON_RIGHT)
	check(m.explorers.all(func(u): return not u.convoy),"ordinary order resumes passing")
	await step(1)
	await snap("order")
	await step(125)
	check(m.stage==1,"academy")
	key(KEY_F)
	await step(0)
	await snap("base")
	click(center)
	key(KEY_E)
	check(m.stage==2,"decommission")
	key(KEY_2)
	key(KEY_F)
	await step(0)
	await snap("solinite")
	click(center,MOUSE_BUTTON_RIGHT)
	await step(48)
	check(m.stage==3,"solinite")
	key(KEY_1)
	key(KEY_F)
	click(center,MOUSE_BUTTON_RIGHT)
	await step(90)
	key(KEY_E)
	await step(112)
	check(m.stage==4,"Teleportal")
	key(KEY_F)
	click(center,MOUSE_BUTTON_RIGHT)
	await step(45)
	await snap("jump")
	click(app.hud.buttons["4"].get_center())
	check(m.stage==5,"portal")
	key(KEY_ESCAPE)
	await step(0)
	check(app.paused,"pause")
	await snap("pause")
	key(KEY_ESCAPE)
	key(KEY_F)
	await step(0)
	click(app.project(m.target),MOUSE_BUTTON_RIGHT)
	m.rng.seed=123
	for i in m.RALLY.size():
		await step(75)
		check(m.rally>i,"clear approach %d"%(i+1))
		key(KEY_F)
		await step(0)
		click(app.project(m.target),MOUSE_BUTTON_RIGHT)
	for second in 110:
		for frame in 20: m.tick(0.05)
		if m.blockade and m.blockade.hp[0]<50 and not m.battle.shots.is_empty():
			await step(0)
			await snap("basic-combat")
			break
	check(m.blockade!=null and m.blockade.hp[0]<50,"BASIC station takes damage")
	for second in 75:
		if not m.blockade or m.finished: break
		m.tick(1.0)
	check(m.blockade==null,"scouts open final passage")
	key(KEY_F)
	await step(0)
	click(app.project(m.target),MOUSE_BUTTON_RIGHT)
	key(KEY_2)
	for u in m.rear_guard:
		key(KEY_F)
		await step(0)
		click(app.project(m.target),MOUSE_BUTTON_RIGHT)
		for second in 30:
			m.tick(1.0)
			if not u.alive: break
		check(not u.alive,"clear "+u.title)
	key(KEY_F)
	await step(0)
	click(app.project(m.target),MOUSE_BUTTON_RIGHT)
	await step(138)
	check(m.stage==6,"finish")
	await snap("finish")
	app.quit_game(1 if failed else 0)
