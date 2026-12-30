extends Node
# Full scene test. Send input in logical viewport coordinates, advance game time
# without waiting on the wall clock, and save images only in the temp directory.
const Fx=preload("res://scripts/fx.gd")
const Main=preload("res://scripts/main.gd")
var app:Main
var failed := false

# A player may run on while its bus is muted.
func heard(player) -> bool:
	return player.playing and not player.stream_paused and not AudioServer.is_bus_mute(0) and not AudioServer.is_bus_mute(AudioServer.get_bus_index(player.bus))

func audible(fx:int) -> bool:
	return app.audio.players.has(fx) and heard(app.audio.players[fx])

func open_duel():
	app.audio.stop_effects()
	app.test_view=preload("duel_view.gd").new()
	app.hud.get_parent().add_child(app.test_view)
	app.test_view.open(app)
	app.test_view.closed.connect(close_duel)
	app.hud.hide()
	app.sector.hide()
	app.hud.set_process(false)
	app.audio.apply_audio()

func close_duel():
	app.test_view.queue_free()
	app.test_view=null
	app.hud.show()
	app.sector.show()
	app.hud.set_process(true)
	app.audio.apply_audio()

func snap(id, crop:=Rect2i()):
	# A covered macOS window can skip drawing while the simulation advances.
	await get_tree().process_frame
	RenderingServer.force_draw()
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
	app.sector.effects.zoom=app.zoom
	await step(0)
	var center:=Vector2i((app.view_center()*scale).round())
	await snap("native",Rect2i(center-Vector2i(240,180),Vector2i(480,360)))
	app.zoom=old_zoom
	app.focus=old_focus
	app.update_camera()

func click(p:Vector2,id:int=MOUSE_BUTTON_LEFT,shift:=false,ctrl:=false):
	for down in [true,false]:
		var e:=InputEventMouseButton.new()
		e.pressed=down
		e.position=p
		e.button_index=id
		e.shift_pressed=shift
		e.ctrl_pressed=ctrl
		get_viewport().push_input(e,true)

func begin_drag(start:Vector2,finish:Vector2,add:=false) -> InputEventMouseButton:
	var e:=InputEventMouseButton.new()
	e.button_index=MOUSE_BUTTON_LEFT
	e.pressed=true
	e.position=start
	e.shift_pressed=add
	get_viewport().push_input(e,true)
	var motion:=InputEventMouseMotion.new()
	motion.position=finish
	motion.button_mask=MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(motion,true)
	return e

func drag_selection(start:Vector2,finish:Vector2,add:=false,snapshot:=""):
	var e:=begin_drag(start,finish,add)
	await step(0)
	if snapshot: await snap(snapshot)
	e.pressed=false
	e.position=finish
	get_viewport().push_input(e,true)
	await step(0)

func key(k:Key,ctrl:=false,shift:=false,meta:=false):
	for down in [true,false]:
		var e:=InputEventKey.new()
		e.pressed=down
		e.keycode=k
		e.physical_keycode=k
		e.ctrl_pressed=ctrl
		e.shift_pressed=shift
		e.meta_pressed=meta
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

# The person at the desk may move the mouse while the test runs. System
# events reach the window through this callback, push_input does not use it.
func check_real_input():
	var before:Vector2=app.controls.pointer
	var motion:=InputEventMouseMotion.new()
	motion.window_id=get_window().get_window_id()
	motion.position=before+Vector2(40,30)
	motion.global_position=motion.position
	Input.parse_input_event(motion)
	await step(0)
	check(app.controls.pointer==before,"real mouse does not reach the test")

const KEYS:={
	"camera_left":[KEY_A,KEY_LEFT],"camera_right":[KEY_D,KEY_RIGHT],"camera_up":[KEY_W,KEY_UP],"camera_down":[KEY_S,KEY_DOWN],
	"zoom_in":[KEY_EQUAL,KEY_KP_ADD],"zoom_out":[KEY_MINUS,KEY_KP_SUBTRACT],
	"group_1":[KEY_1,KEY_F1],"group_2":[KEY_2,KEY_F2],"group_3":[KEY_3,KEY_F3],"group_4":[KEY_4,KEY_F4],
	"select_flagship":[KEY_ENTER],"select_last_built":[KEY_L],"show_selected":[KEY_SPACE],"follow":[KEY_E],
	"stop":[KEY_X,KEY_H],"next_hint":[KEY_F],"pause":[KEY_ESCAPE],
	"toggle_sound":[KEY_M],"cycle_speed":[KEY_F5],"toggle_effects":[KEY_F9],"toggle_music":[KEY_F10],"toggle_fullscreen":[KEY_F11],
}

# The frame of the portrait stays in place whatever is selected, and none of
# its sides falls between the pixels of a scaled window.
func check_portrait_frame(m):
	var selection=app.hud.selection_card
	check(selection.get_node("Portrait").global_position.y==app.hud.minimap.global_position.y,"portrait and map share the top edge")
	var kept:Array=m.selected.duplicate()
	var pack=m.units.filter(func(u): return u.kind==app.Sim.Kind.PACK)[0]
	var cases:={"nothing":[],"ship":[m.mother],"group":m.explorers.slice(0,2),"solinite":[pack]}
	var window:=get_window()
	var lost:=[]
	for factor in [1.0,.95,.9,.8,.7]:
		window.content_scale_factor=factor
		for title in cases:
			m.selected.assign(cases[title])
			await step(0)
			await get_tree().process_frame
			RenderingServer.force_draw()
			var img:=get_viewport().get_texture().get_image()
			var portrait:Control=selection.get_node("Portrait")
			var scale:=img.get_width()/get_viewport().get_visible_rect().size.x
			var area:=portrait.get_global_rect()
			var box:=Rect2(area.position*scale,area.size*scale)
			var middle:=box.get_center()
			for side in [["top",Vector2(0,1),Vector2(middle.x+3,box.position.y)],["bottom",Vector2(0,1),Vector2(middle.x+3,box.end.y)],
				["left",Vector2(1,0),Vector2(box.position.x,middle.y+3)],["right",Vector2(1,0),Vector2(box.end.x,middle.y+3)]]:
				var seen:=false
				for d in [-2,-1,0,1]:
					var c:=img.get_pixelv(Vector2i((side[2]+side[1]*d).floor()))
					if absf(c.r-app.Hud.LINE.r)+absf(c.g-app.Hud.LINE.g)+absf(c.b-app.Hud.LINE.b)<.05: seen=true
				if not seen: lost.append("%s %s %s"%[title,side[0],factor])
			if factor==1.0: await snap("card-"+title)
	window.content_scale_factor=1.0
	check(lost.is_empty(),"portrait frame keeps its place and all sides %s"%[lost])
	m.selected.assign(kept)
	await step(0)

# The editor shows the interface only if the scene holds it, and checks names
# only if the variables have types.
func check_main_scene():
	check(app.scene_file_path==ProjectSettings.get_setting("application/run/main_scene"),"test runs the main scene")
	var state:SceneState=load(app.scene_file_path).get_state()
	var saved:=range(state.get_node_count()).map(func(i): return str(state.get_node_path(i)))
	for node in [app.hud,app.menu,app.controls.cursor]:
		check("./"+str(app.get_path_to(node)) in saved,"%s is saved in the main scene"%node.name)
	for row in [[app,"menu"],[app.session,"app"],[app.audio,"app"],[app.controls,"app"],[app.hud,"app"],[app.menu,"app"],[app.hud.placement,"app"]]:
		var typed:bool=row[0].get_property_list().any(func(p): return p.name==row[1] and p.type==TYPE_OBJECT)
		check(typed,"%s of %s has a type"%[row[1],row[0].name])

func check_input_map(m):
	var wrong:=[]
	for action in KEYS:
		var bound:=InputMap.action_get_events(action).map(func(e): return e.physical_keycode) if InputMap.has_action(action) else []
		if bound!=KEYS[action]: wrong.append(action)
	check(wrong.is_empty(),"every command has its keys in the input map %s"%[wrong])
	if not wrong.is_empty(): return
	var controls=app.controls
	var old_focus:Vector2=app.focus
	var push:=func(physical:Key,logical:Key,down:bool,echo:=false):
		var e:=InputEventKey.new()
		e.physical_keycode=physical
		e.keycode=logical
		e.pressed=down
		e.echo=echo
		get_viewport().push_input(e,true)
	# A Russian layout reports its own letters. The place of the key decides.
	var hint:int=app.hud.hint_index
	push.call(KEY_F,0x410,true)
	check(app.hud.hint_index==(hint+1)%m.data.hints.size(),"commands work in any layout")
	push.call(KEY_F,0x410,true,true)
	check(app.hud.hint_index==(hint+1)%m.data.hints.size(),"a held key gives one command")
	app.hud.hint_index=hint
	# Space, Enter and L follow only while held.
	m.selected.assign([m.mother])
	push.call(KEY_SPACE,KEY_SPACE,true)
	check(controls.follow==m.mother,"held key follows the ship")
	push.call(KEY_X,KEY_X,false)
	check(controls.follow==m.mother,"another key does not end following")
	push.call(KEY_SPACE,KEY_SPACE,false)
	check(controls.follow==null,"released key ends following")
	# A remapped command listens to its new key only.
	var kept:=InputMap.action_get_events("next_hint")
	var other:=InputEventKey.new()
	other.physical_keycode=KEY_J
	InputMap.action_erase_events("next_hint")
	InputMap.action_add_event("next_hint",other)
	push.call(KEY_F,KEY_F,true)
	check(app.hud.hint_index==hint,"old key is free after remapping")
	push.call(KEY_J,KEY_J,true)
	check(app.hud.hint_index==(hint+1)%m.data.hints.size(),"new key gives the command")
	InputMap.action_erase_events("next_hint")
	for e in kept: InputMap.action_add_event("next_hint",e)
	app.hud.hint_index=hint
	app.focus=m.WORLD*.5
	controls.pointer=app.view_center()
	for row in [["camera_left",Vector2.LEFT],["camera_right",Vector2.RIGHT],["camera_up",Vector2.UP],["camera_down",Vector2.DOWN]]:
		var before:Vector2=app.focus
		Input.action_press(row[0])
		controls._process(.1)
		Input.action_release(row[0])
		var moved:Vector2=app.focus-before
		check(moved.normalized().is_equal_approx(row[1]) and is_equal_approx(moved.length(),65*app.prefs.values.camera/100.0/app.zoom),"%s moves the map"%row[0])
	m.selected.clear()
	app.focus=old_focus
	app.update_camera()

func move_pointer(p:Vector2):
	var motion:=InputEventMouseMotion.new()
	motion.position=p
	get_viewport().push_input(motion,true)

# Confinement grabs the real mouse, so it is on only within one frame here.
func check_confined_pointer():
	var controls=app.controls
	var old_pointer:Vector2=controls.pointer
	var old_focus:Vector2=app.focus
	var size:=get_viewport().get_visible_rect().size
	var mode:=func() -> int:
		controls._process(0.0)
		return Input.mouse_mode
	controls.can_confine=true
	controls.window_active=true
	get_window().mouse_exited.emit()
	check(mode.call()==Input.MOUSE_MODE_VISIBLE,"pointer outside is not dragged into the battle")
	move_pointer(size*.5)
	check(mode.call()==Input.MOUSE_MODE_CONFINED_HIDDEN and controls.cursor.visible,"battle keeps the pointer in the window")
	move_pointer(Vector2(size.x+3,size.y*.5))
	get_window().mouse_exited.emit()
	check(mode.call()==Input.MOUSE_MODE_CONFINED_HIDDEN and controls.cursor.visible and controls.edge_direction()==Vector2.RIGHT,"edge keeps the pointer and scrolls")
	app.session.paused=true
	check(mode.call()==Input.MOUSE_MODE_HIDDEN,"pause frees the pointer")
	app.session.paused=false
	check(mode.call()==Input.MOUSE_MODE_CONFINED_HIDDEN,"resume confines again")
	get_window().focus_exited.emit()
	check(mode.call()==Input.MOUSE_MODE_VISIBLE and not controls.cursor.visible,"other program gets the pointer")
	get_window().focus_entered.emit()
	check(mode.call()==Input.MOUSE_MODE_CONFINED_HIDDEN,"return to the battle")
	app.menu.visible=true
	check(mode.call()==Input.MOUSE_MODE_HIDDEN,"menu frees the pointer")
	app.menu.visible=false
	controls.free_pointer()
	check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE and mode.call()==Input.MOUSE_MODE_HIDDEN,"switching the window mode frees the pointer")
	controls.can_confine=false
	controls.free_until=0
	app.focus=old_focus
	app.update_camera()
	move_pointer(old_pointer)

# CD 0x5C53. The first steps take a third of the arrow key speed, then two.
func check_edge_scroll():
	var controls=app.controls
	var old_focus:Vector2=app.focus
	var old_pointer:Vector2=controls.pointer
	var old_zoom:float=app.zoom
	var size:=get_viewport().get_visible_rect().size
	var middle:=size*.5
	var center:Vector2=app.sim.WORLD*.5
	var top:float=650*app.prefs.values.camera/100.0
	app.zoom=2.0
	controls.window_active=true
	var travel:=func(p:Vector2,times:Array) -> Vector2:
		move_pointer(middle)
		controls._process(0.0)
		app.focus=center
		app.update_camera()
		move_pointer(p)
		for dt in times: controls._process(dt)
		return (app.focus-center)*app.zoom
	for side in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN,Vector2(1,1)]:
		var p:Vector2=(middle+side*middle).clamp(Vector2.ZERO,size-Vector2.ONE)
		check(travel.call(p,[.1]).is_equal_approx(side*top*.1/3),"edge scroll %s"%side)
	var right:=Vector2(size.x-1,middle.y)
	check(travel.call(right,[.2,.2,.1]).is_equal_approx(Vector2.RIGHT*top*(.2/3+.4/3+.1)),"edge scroll speeds up to arrow keys")
	move_pointer(middle)
	controls._process(.1)
	var rest:Vector2=app.focus
	controls._process(.1)
	check(app.focus==rest,"no scroll away from the edge")
	move_pointer(right)
	controls._process(.1)
	check(((app.focus-rest)*app.zoom).is_equal_approx(Vector2.RIGHT*top*.1/3),"leaving the edge resets the speed")
	check(travel.call(Vector2(size.x-controls.EDGE-2,middle.y),[.1]).is_zero_approx(),"edge zone is narrow")
	travel.call(right,[])
	get_window().mouse_exited.emit()
	controls._process(.1)
	check(app.focus==center,"pointer outside the window does not scroll")
	check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE and not controls.cursor.visible,"system cursor returns outside the window")
	move_pointer(right)
	controls._process(0.0)
	check(Input.mouse_mode==Input.MOUSE_MODE_HIDDEN and controls.cursor.visible,"game cursor returns inside the window")
	move_pointer(Vector2(-5,middle.y))
	controls._process(0.0)
	check(Input.mouse_mode==Input.MOUSE_MODE_VISIBLE and not controls.cursor.visible,"system cursor during a drag past the edge")
	travel.call(right,[])
	get_window().focus_exited.emit()
	controls._process(.1)
	check(app.focus==center,"inactive window does not scroll")
	get_window().focus_entered.emit()
	for gesture in ["holding","panning"]:
		travel.call(right,[])
		controls.set(gesture,true)
		controls._process(.1)
		check(app.focus==center,"no edge scroll while "+gesture)
		controls.set(gesture,false)
	travel.call(right,[])
	controls.placing=57
	var locked:Vector2=app.focus
	controls._process(.1)
	check(app.focus==locked,"no edge scroll during placement")
	controls.placing=-1
	controls.follow=app.sim.mother
	travel.call(right,[.1])
	check(controls.follow==null,"edge scroll stops following")
	app.zoom=old_zoom
	app.focus=old_focus
	app.update_camera()
	move_pointer(old_pointer)
	await step(0)

# CD 0x6071..0x60EB: grey until the first slot of the race, its base, opens.
func check_race_buttons(m):
	var panel=app.hud.production
	var branches:Dictionary=m.research
	var kept:Array=[]
	for race in 4: kept.append(branches[58+race].slots.duplicate())
	var look:=func(race:int,mouse:Vector2) -> Array:
		panel.update_state(m,race,-1,mouse)
		return range(4).map(func(i): return panel.race_look(i))
	for race in 4: branches[58+race].slots.assign([0] if race==3 else [])
	check(look.call(3,Vector2.ZERO)==[0,0,0,2],"closed races are grey")
	branches[58].slots.assign([0])
	branches[59].slots.assign([5])
	check(look.call(3,Vector2.ZERO)==[1,0,0,2],"an open base colours its race")
	check(look.call(0,Vector2.ZERO)==[2,0,0,1],"the chosen race is bright")
	check(look.call(3,panel.buttons.race2.get_center())==[1,0,0,2],"the pointer does not colour a closed race")
	# The buttons must sit in the sockets of the CD console art.
	var unit:float=panel.size.x/617
	var fits:=absf(panel.size.y-94*unit)<.1
	for i in 4:
		var socket:Vector2=[Vector2(118,17),Vector2(155,17),Vector2(155,50),Vector2(118,50)][i]
		fits=fits and panel.races[i].position.distance_to(socket*unit)<.1 and panel.races[i].size.distance_to(Vector2(36,32)*unit)<.1
	for slot in 16:
		var rect:Rect2=panel.order_rect(slot)
		fits=fits and rect.position.distance_to(Vector2(207+51*(slot%8),7+41*(slot>>3))*unit)<.1 and rect.size.distance_to(Vector2(50,40)*unit)<.1
	check(fits and panel.CONSOLE.get_size()==Vector2(617,94),"lamp, races and orders fit the CD console")
	var stored:int=m.production
	m.production=7
	look.call(3,panel.position+panel.get_node("Charge").get_rect().get_center())
	check(panel.charge_hover and panel.charge_text().contains("7 / 15") and panel.charge_text().contains("%.1f с"%m.construction.cooldown()),"lamp tip tells the time left")
	check(panel.bold.get_string_size("Заряд   14 / 15   ·   готовность через 88.8 с   ·   +1 за 8.88 с",HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<panel.get_node("ChargeTip").size.x-16,"lamp tip fits its frame")
	m.production=15
	look.call(3,Vector2.ZERO)
	check(not panel.charge_hover and panel.charge_text().contains("готов к строительству"),"lamp tip tells when it is ready")
	m.production=stored
	# 0x2F1C9..0x2F250: a closed race cannot be opened, not even with a click tone.
	var ui=app.audio.ui_sound
	app.controls.faction=3
	ui.stop()
	app.controls.button("race1")
	check(app.controls.faction==3 and not ui.playing,"closed race ignores the click")
	app.controls.button("race0")
	check(app.controls.faction==0,"open race takes the click")
	branches[58].slots.assign([])
	app.controls.reset_field()
	check(app.controls.faction==3,"another field never starts on a closed race")
	# The grid covers a known order that lacks its building or already stands.
	branches[61].slots.assign([0,1,8,12])
	look.call(3,Vector2.ZERO)
	check(panel.blocked==(int(m.owned(73)!=null)|int(m.owned(73)==null)<<1|int(m.owned(65)==null)<<12),"grid follows the CD rules")
	for race in 4: branches[58+race].slots.assign(kept[race])
	panel.update_state(m,app.controls.faction,app.controls.placing,app.controls.pointer)

func check_trackpad():
	var controls=app.controls
	var old_focus:Vector2=app.focus
	var old_pointer:Vector2=controls.pointer
	var center:Vector2=app.sim.WORLD*.5
	var speed:float=16*app.prefs.values.camera/100.0/app.zoom
	var start:=func(at:Vector2,delta:Vector2):
		move_pointer(app.view_center())
		controls.cancel_drag()
		app.focus=at
		app.update_camera()
		var e:=InputEventPanGesture.new()
		e.position=app.view_center()
		e.delta=delta
		get_viewport().push_input(e,true)
	start.call(center,Vector2(3,-2))
	check(app.focus==center,"a swipe does not jump")
	controls._process(1.0/60)
	var first:Vector2=app.focus-center
	check(first.x>0 and first.y<0 and first.length()<speed*Vector2(3,2).length()*.4,"a swipe starts softly")
	for i in 60: controls._process(1.0/60)
	check(((app.focus-center)-Vector2(3,-2)*speed).length()<.5,"a swipe keeps its whole distance")
	start.call(center,Vector2(3,-2))
	for i in 122: controls._process(1.0/120)
	check(((app.focus-center)-Vector2(3,-2)*speed).length()<.5,"same distance at 120 frames")
	start.call(Vector2(0,center.y),Vector2(-40,0))
	controls._process(1.0/60)
	var edge:Vector2=app.focus
	var back:=InputEventPanGesture.new()
	back.position=app.view_center()
	back.delta=Vector2(1,0)
	get_viewport().push_input(back,true)
	controls._process(1.0/60)
	check(app.focus.x>edge.x,"no hidden debt at the map edge")
	start.call(center,Vector2(5,0))
	controls.pan_map(center)
	controls._process(1.0/60)
	check(app.focus==center,"radar jump stops the swipe")
	app.focus=old_focus
	app.update_camera()
	move_pointer(old_pointer)

func check_double_click(m):
	var controls=app.controls
	var before:Array=m.selected.duplicate()
	var old_focus:Vector2=app.focus
	var old_pointer:Vector2=controls.pointer
	var old_zoom:float=app.zoom
	var scouts:Array=m.units.filter(func(u): return u.owner==0 and u.kind==33)
	var lead=scouts[0]
	var place:Array=scouts.map(func(u): return u.pos)
	app.zoom=1.0
	app.focus=lead.pos
	app.update_camera()
	# One scout is hidden by the panel, inside the window but not on the map.
	var size:=get_viewport().get_visible_rect().size
	scouts[1].pos=app.unproject(Vector2(size.x*.5,size.y-10))
	for u in scouts.slice(2): u.pos=lead.pos+Vector2(60,0)
	var twice:=func(p:Vector2):
		for double in [false,true]:
			for down in [true,false]:
				var e:=InputEventMouseButton.new()
				e.button_index=MOUSE_BUTTON_LEFT
				e.position=p
				e.pressed=down
				e.double_click=double and down
				get_viewport().push_input(e,true)
	twice.call(app.project(lead.pos))
	check(m.selected.size()==scouts.size()-1 and m.selected[0]==lead and scouts[1] not in m.selected,"double click selects the type in view")
	var bomb=m.spawn(55,0,lead.pos+Vector2(-150,0),"")
	var shots:int=m.battle.shots.size()
	twice.call(app.project(bomb.pos))
	check(m.selected==[bomb] and m.battle.shots.size()==shots+1,"two clicks detonate a Bomb")
	m.battle.shots.resize(shots)
	m.units.erase(bomb)
	for i in scouts.size(): scouts[i].pos=place[i]
	m.selected.assign(before)
	app.zoom=old_zoom
	app.focus=old_focus
	app.update_camera()
	controls.pointer=old_pointer

func check_distant_sound():
	var audio=app.audio
	var was_on:bool=app.prefs.values.sound
	app.prefs.values.sound=true
	audio.apply_audio()
	audio.stop_effects()
	var near:Vector2=app.focus
	var far:=near+Vector2(2000,0)
	var active:=func(): return audio.channels.filter(func(c): return c.playing)
	audio.play_sound(21,near)
	audio.play_sound(17,far)
	var on:Array=active.call()
	check(on.size()==2 and is_equal_approx(on[0].volume_db-on[1].volume_db,linear_to_db(8.8)),"distant shot is quieter")
	audio.play_sound(17,near)
	check(active.call().size()==2 and is_equal_approx(on[0].volume_db,on[1].volume_db),"same effect in one frame keeps the nearest source")
	for n in range(36,46): audio.play_sound(n,near)
	check(active.call().size()==8,"eight channels for the field")
	audio.play_sound(62)
	check(audible(62),"interface has its own channel")
	check(on.all(func(c): return c.bus==&"Effects") and audio.radio.bus==&"Voices" and audio.score.bus==&"Music" and app.session.movie.bus==&"Effects","every player has its bus")
	var bus:=AudioServer.get_bus_index("Effects")
	audio.apply_audio()
	var before:=AudioServer.get_bus_volume_db(bus)
	var near_level:float=on[0].volume_db
	var effects:int=app.prefs.values.effects
	app.prefs.values.effects=effects/2
	audio.apply_audio()
	check(is_equal_approx(before-AudioServer.get_bus_volume_db(bus),linear_to_db(2)) and on[0].volume_db==near_level,"volume setting keeps the distance level")
	app.prefs.values.effects=0
	audio.apply_audio()
	check(AudioServer.is_bus_mute(bus) and not AudioServer.is_bus_mute(AudioServer.get_bus_index("Voices")) and not AudioServer.is_bus_mute(0),"zero effects mute one bus")
	app.prefs.values.effects=effects
	app.prefs.values.sound=false
	audio.apply_audio()
	check(AudioServer.is_bus_mute(0) and not audible(62),"sound off mutes everything")
	app.prefs.values.sound=true
	audio.play_voice(Fx.VOICE)
	audio.button_sound()
	var held:Array=active.call()+[audio.radio]
	app.session.paused=true
	audio.apply_audio()
	check(held.size()>1 and held.all(func(c): return c.stream_paused) and heard(audio.ui_sound),"pause holds the field, not the buttons")
	app.session.paused=false
	audio.apply_audio()
	var old_zoom:float=app.zoom
	app.zoom=.6
	check(audio.level_at(app.focus+Vector2(1100,0),21)>audio.loudness(1.0),"fights inside a zoomed out view stay audible")
	app.zoom=old_zoom
	app.prefs.values.sound=was_on
	audio.stop_effects()
	audio.apply_audio()
	check(active.call().is_empty(),"stop field effects")

func check_top_bar(m):
	var bar=app.hud.top_bar
	var previous:Vector2=app.controls.pointer
	var screen:=get_viewport().get_visible_rect()
	check(bar.get_global_rect()==Rect2(0,0,screen.size.x,app.hud.TOP),"top bar spans viewport")
	check(not app.hud.buttons.has("galaxy") and bar.sector_id==0,"BASIC hides campaign button")
	check(app.hud.buttons.audio==bar.get_node("Audio").get_global_rect() and app.hud.buttons.pause==bar.get_node("Pause").get_global_rect(),"top bar button hit areas")
	for i in 5:
		app.controls.pointer=bar.resources[i].get_global_rect().get_center()
		await step(0)
		check(bar.hovered_resource==i and bar.resource_count(i)=="%02d"%m.stock[102+i],"stock and hover %d"%(102+i))
	app.controls.pointer=bar.get_node("Technology").get_global_rect().get_center()
	await step(0)
	check(bar.technology_hover and bar.hovered_resource==-1 and bar.branch==m.research[58+app.controls.faction],"technology tooltip follows faction")
	app.controls.pointer=previous
	await step(0)

func check_minimap(m):
	var map=app.hud.minimap
	var area:Rect2=map.radar.get_global_rect()
	var old_focus:Vector2=app.focus
	var old_pointer:Vector2=app.controls.pointer
	var selected:Array=m.selected.duplicate()
	check(map.sim==m and map.displayed==m.discoveries.size() and map.image.get_size()==Vector2i(120,90),"radar rebuilt for BASIC after campaign")
	check(map.radar_cell(Vector2i(1,1))==Vector2i.ZERO and map.radar_cell(m.GRID-Vector2i.ONE)==Vector2i(119,89),"DOS radar truncates field cells")
	check(map.image.get_pixel(0,0).is_equal_approx(map.UNKNOWN) and map.on_radar(m.mother),"unknown radar background and visible flagship")
	click(area.get_center())
	check(app.focus.is_equal_approx(m.WORLD*.5) and not map.dragging,"radar click moves camera to world center")
	await drag_selection(area.get_center(),area.position+area.size*Vector2(.75,.25))
	check(app.focus.is_equal_approx(m.WORLD*Vector2(.75,.25)) and map.view.is_equal_approx(app.world_rect()),"radar drag updates camera rectangle")
	await drag_selection(area.get_center(),area.end+Vector2(12,5))
	check(not map.dragging and app.world_rect().end.is_equal_approx(m.WORLD) and selected==m.selected,"drag past radar clamps camera without changing selection")
	app.focus=old_focus
	app.controls.pointer=old_pointer
	app.update_camera()
	await step(0)

func check_sprites(m):
	var frame:int=m.bay_frame
	m.bay_frame=0
	check(app.sector.units.art(m.mother)==m.mother.frame,"idle mothership")
	m.bay_frame=7
	check(app.sector.units.art(m.mother).position.x==322,"open bay")
	m.bay_frame=15
	check(app.sector.units.art(m.mother).position.x==690,"delivery flash")
	m.bay_frame=frame
	var valid:=true
	for u in m.units:
		var sheet:=Rect2(Vector2.ZERO,app.sector.units.sheet_for(u).get_size())
		valid=valid and sheet.encloses(app.sector.units.art(u))
	check(valid,"all starting sprites fit the sheet")

func check_descriptions():
	var hud=app.hud
	var model=app.sim
	var complete:=true
	var fits:=true
	var card=hud.build_card
	var controller:Array
	var damage:String
	for id in 64:
		card.present(id,model,hud.traits,Vector2(1400,720))
		var lines:Array=card.lines
		var stats:Dictionary=card.stats
		if id==62: controller=lines
		if id==57: damage=stats["Урон щиту"]
		complete=complete and card.cost==model.data.costs[id] and card.restriction==model.construction.restriction(id)
		complete=complete and not lines.is_empty() and lines.size()<=3
		complete=complete and stats.is_empty()==(id%16==15)
		complete=complete and str(model.Research.kind_for(id)) in model.data.sprites
		for line in lines:
			fits=fits and hud.regular.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<=389
		for label in stats:
			fits=fits and hud.bold.get_string_size(stats[label],HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<=404.0/stats.size()-15
	for levels in hud.traits:
		for lines in levels:
			for line in lines:
				fits=fits and hud.regular.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x<284
	check(complete,"64 build descriptions and distinct ability rows")
	check(fits,"description text fits both panels")
	check(hud.selection_card.unit_traits(6,1)==["Добывает ресурсы","Строит сооружения"],"mothership roles")
	check(hud.selection_card.unit_traits(33,7).size()==3 and hud.selection_card.unit_traits(33,1).size()==2,"traits follow ship level")
	check(card.lines!=controller and damage=="1–2","Controller and Missile Base details")
	card.hide()

func check_startup():
	check(app.session.movie_id=="logo" and app.session.movie.is_playing() and AudioServer.is_bus_mute(0),"CD logo starts muted")
	check(app.session.talk_for_tick(70001)=="" and app.session.talk_for_tick(70000) in ["talk1","talk2","talk3","talk4","talk5"],"TALK depends on BIOS ticks modulo seven")
	var full:bool="--test-full-intro" in OS.get_cmdline_user_args()
	if full:
		var deadline:=Time.get_ticks_msec()+100000
		var seen_intro:=false
		while app.menu.page=="movie" and Time.get_ticks_msec()<deadline:
			seen_intro=seen_intro or app.session.movie_id=="intro"
			await get_tree().process_frame
		check(seen_intro and app.menu.page=="home","automatic logo and intro playback")
		app.session.play_movie("logo")
	key(KEY_ENTER)
	await step(0)
	check(app.session.movie_id=="intro" and app.session.movie.is_playing(),"skip logo only")
	key(KEY_ESCAPE)
	await step(0)
	check(app.menu.page=="home" and not app.session.movie.visible and app.session.movie.stream==null,"skip all startup movies")
	for n in range(1,6):
		app.session.play_movie("talk%d"%n)
		await step(0)
		check(app.session.movie.is_playing() and not app.audio.score.playing,"TALK%d opens without menu music"%n)
		click(Vector2(400,300))
		await step(0)
		check(app.menu.page=="home" and not app.session.movie.visible,"TALK%d click returns to title"%n)
	if "--test-audio-toggle" in OS.get_cmdline_user_args():
		app.session.play_movie("intro")
		key(KEY_M)
		check(not AudioServer.is_bus_mute(0) and not app.audio.score.playing,"intro audio without menu music")
		key(KEY_SPACE)
		if app.menu.page=="movie": key(KEY_SPACE)
		check(app.menu.page=="home" and app.audio.score.playing and not app.audio.score.stream_paused,"menu music starts after the last movie")
		key(KEY_M)
		app.audio.score.stop() # Restore the silent startup state for the title tests.

func check_flagships():
	var sector=app.sector.units
	var m=app.sim
	var stats=m.mother.stats.duplicate()
	var prefs=app.prefs.values.duplicate()
	var codes:=["111","323","233","411","441","334"]
	for i in codes.size():
		for digit in codes[i]: key(KEY_F1+int(digit)-1)
		key(KEY_F10)
		check(sector.flagship_model==i+1 and sector.sheet_for(m.mother)==sector.SECRET_HULLS,"secret hull %d"%(i+1))
		for frame in 16:
			m.bay_frame=frame
			check(sector.art(m.mother)==Rect2(frame*46,i*46,46,46),"secret bay frame")
	m.bay_frame=0
	check(m.mother.stats==stats and sector.sheet_for(m.explorers[0])!=sector.SECRET_HULLS,"cosmetic flagship only")
	await snap("secret")
	for i in 4: key(KEY_F1)
	key(KEY_F10)
	check(not sector.flagship_model and sector.sheet_for(m.mother)==sector.atlas,"extra key restores normal hull")
	key(KEY_F5)
	key(KEY_F9)
	key(KEY_F10)
	check(app.prefs.values==prefs,"credits leave speed and audio untouched")

# A browser has no system fonts to fall back on, so every caption must fit the
# built-in one.
func check_captions():
	var missing:={}
	var folders:=["res://scripts"]
	while not folders.is_empty():
		var folder:String=folders.pop_back()
		for name in DirAccess.get_directories_at(folder): folders.append(folder.path_join(name))
		for name in DirAccess.get_files_at(folder):
			if name.get_extension()!="gd": continue
			for symbol in FileAccess.get_file_as_string(folder.path_join(name)):
				if symbol.unicode_at(0)>126 and not ThemeDB.fallback_font.has_char(symbol.unicode_at(0)): missing[symbol]=name
	check(missing.is_empty(),"captions fit the built-in font %s"%missing)

func check_title():
	var menu=app.menu
	var m=app.sim
	check(menu.visible and menu.page=="home" and not app.session.started and m.time==0,"title freezes BASIC at launch")
	await snap("title")
	click(menu.buttons.credits.get_center())
	await step(0)
	check(menu.page=="credits","original credits screen")
	await snap("credits")
	await check_flagships()
	key(KEY_ESCAPE)
	await step(0)
	click(menu.buttons.settings.get_center())
	await step(0)
	await snap("settings")
	check(menu.page=="settings" and menu.buttons.size()==9,"settings from title")
	check(menu.settings.visible and not menu.home.visible,"only settings page visible")
	key(KEY_DOWN)
	key(KEY_LEFT)
	check(menu.current=="music" and app.prefs.values.music==75,"keyboard follows settings rows")
	key(KEY_RIGHT)
	key(KEY_UP)
	check(menu.current=="sound" and app.prefs.values.music==80,"restore music with keyboard")
	var track:Rect2=menu.settings.tracks.music
	click(track.position+Vector2(track.size.x*.25,16))
	check(app.prefs.values.music==25 and app.audio.muted,"set music volume without unmuting")
	key(KEY_F10)
	check(app.audio.muted and app.prefs.values.music==0,"F10 respects master mute")
	key(KEY_F10)
	check(app.prefs.values.music==25,"restore music slider")
	key(KEY_F5)
	check(app.prefs.rate==2.0,"F5 fast")
	key(KEY_F5)
	check(app.prefs.rate==0.5,"F5 slow")
	key(KEY_F5)
	check(app.prefs.rate==1.0,"F5 normal")
	var saved=app.prefs.get_script().new()
	saved.path=OS.get_temp_dir().path_join("scr-test-%d.cfg"%OS.get_process_id())
	saved.values=app.prefs.values.duplicate()
	saved.save()
	saved.values=saved.DEFAULTS.duplicate()
	saved.read()
	check(saved.values.music==25 and not saved.save_error,"settings persist to ConfigFile")
	DirAccess.remove_absolute(saved.path)
	click(menu.buttons.reset.get_center())
	check(app.prefs.values==app.prefs.DEFAULTS,"reset settings")
	key(KEY_ESCAPE)
	await step(0)
	check(menu.home.visible and not menu.settings.visible,"return to home scene")
	check(not menu.buttons.has("duel"),"no test duel on title")
	click(menu.buttons.campaign.get_center())
	await step(0)
	var galaxy=menu.galaxy
	check(galaxy.visible and not menu.dialog.visible and menu.page=="campaign" and galaxy.selected==32 and galaxy.data.size()==31,"campaign map starts at HQ")
	await snap("galaxy")
	var links:=0
	var locks:=0
	var fits:=true
	for id in galaxy.cells:
		var record:Dictionary=galaxy.data[str(id)]
		links+=record.exits.size()
		locks+=record.exits.values().count(true)
		galaxy.select(id)
		fits=fits and galaxy.preview.get_size()==Vector2(320,200)
		fits=fits and menu.bold.get_string_size(record.title,HORIZONTAL_ALIGNMENT_LEFT,-1,26).x<=432
		for line in [record.goal,record.reward]:
			fits=fits and menu.font.get_multiline_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,432,19).y<=90
	check(links==76 and locks==2,"38 paired routes and two hyperspace locks")
	check(fits,"all 31 briefings fit their cards")
	key(KEY_HOME)
	key(KEY_LEFT)
	check(galaxy.selected==31,"follow west gate")
	key(KEY_DOWN)
	key(KEY_RIGHT)
	check(galaxy.selected==41,"no gate to adjacent sector 42")
	click(galaxy.cells[38].get_center())
	await step(0)
	check(galaxy.selected==38 and galaxy.data["38"].exits["48"],"inspect hyperspace lock")
	key(KEY_ESCAPE)
	await step(0)
	check(menu.visible and menu.page=="home" and menu.current=="campaign" and m.time==0,"map returns to title")
	click(menu.buttons.play.get_center())
	await step(0)
	check(app.session.started and not menu.visible and app.sector.visible and app.hud.visible,"start BASIC")
	var previous_selection:Array=m.selected.duplicate()
	var release:=begin_drag(app.view_center(),app.view_center()+Vector2(120,80))
	check(app.controls.dragging,"begin marquee before pause")
	key(KEY_ESCAPE)
	await step(0)
	check(not app.controls.holding and not app.controls.dragging and not app.controls.panning and not app.hud.minimap.dragging,"pause clears pointer gestures")
	key(KEY_ESCAPE)
	release.pressed=false
	release.position=app.controls.pointer
	get_viewport().push_input(release,true)
	check(not app.session.paused and m.selected==previous_selection,"release after pause preserves selection")
	key(KEY_ESCAPE)
	await step(0)
	await snap("pause-menu")
	check(app.hud.pause_menu.is_visible_in_tree() and app.hud.buttons.size()==4 and app.hud.buttons.has_all(["resume","home","settings","restart"]),"only pause commands accept clicks")
	check(app.hud.buttons.home==app.hud.pause_menu.get_node("Home").get_global_rect(),"pause menu button alignment")
	click(app.hud.buttons.settings.get_center())
	await step(0)
	check(app.session.paused and menu.visible and menu.page=="settings","settings from pause")
	key(KEY_ESCAPE)
	await step(0)
	check(app.session.paused and not menu.visible,"settings return to pause")
	click(app.hud.buttons.restart.get_center())
	await step(0)
	check(menu.page=="restart","restart requires confirmation")
	key(KEY_ESCAPE)
	await step(0)
	click(app.hud.buttons.home.get_center())
	await step(0)
	check(menu.visible and menu.page=="home" and app.session.paused,"return to main menu with paused match")
	click(menu.buttons.credits.get_center())
	await step(0)
	for k in [KEY_F3,KEY_F3,KEY_F4,KEY_F10,KEY_ESCAPE]: key(k)
	await step(0)
	var frozen:float=m.time
	click(menu.buttons.campaign.get_center())
	await step(0)
	click(menu.buttons.back.get_center())
	await step(0)
	check(menu.page=="home" and app.session.paused and app.sim==m and m.time==frozen,"map preserves paused BASIC")
	click(menu.buttons.campaign.get_center())
	await step(0)
	click(menu.buttons.launch.get_center())
	await step(0)
	check(menu.dialog.visible and not galaxy.visible and menu.page=="new_campaign" and menu.dialog.name_field.has_focus(),"empty slot opens commander name field")
	var letter:=InputEventKey.new()
	letter.keycode=KEY_M
	letter.unicode=109
	letter.pressed=true
	get_viewport().push_input(letter,true)
	check(menu.dialog.name_field.text=="m" and app.audio.muted,"name input bypasses game shortcuts")
	key(KEY_ESCAPE)
	await step(0)
	key(KEY_ENTER)
	await step(0)
	letter.keycode=KEY_V
	letter.unicode=118
	get_viewport().push_input(letter,true)
	check(menu.page=="new_campaign" and menu.dialog.name_field.text=="v","type a name right after opening the dialog with Enter")
	menu.dialog.name_field.text="Вега"
	await snap("commander")
	key(KEY_ENTER)
	await step(0)
	check(app.session.campaign.commander=="Вега","commander stored with campaign")
	check(menu.visible and menu.report.visible and menu.page=="report" and not menu.report.reward and app.sim.time==0,"initial campaign briefing")
	check(app.audio.score.stream.loop and app.audio.score.stream.get_length()>777 and not app.audio.score.playing,"loop complete CD track, respect mute")
	key(KEY_ENTER)
	await step(0)
	check(app.sim.sector_id==32 and not menu.visible and not app.session.paused,"launch solo campaign")
	check(app.sector.units.flagship_model==6 and app.sector.units.sheet_for(app.sim.mother)==app.sector.units.SECRET_HULLS,"credits choice follows campaign")
	app.choose_flagship(0)
	var move:=InputEventMouseMotion.new()
	move.position=app.view_center()
	get_viewport().push_input(move,true)
	await snap("hq")
	check(app.hud.minimap.sim==app.sim and app.hud.minimap.displayed==app.sim.discoveries.size(),"radar switched to campaign HQ")
	app.sim.completed.append_array([43,48])
	app.sim.apply_upgrades()
	await step(0)
	app.hud.build_card.present(49,app.sim,app.hud.traits,Vector2(1400,720))
	app.hud.build_card.hide()
	check(app.hud.build_card.stats["Щит"]==str(int(app.sim.ship_stats[33][3][0])),"campaign tooltip uses recruit IV")
	check(app.sim.mother.armed_flagship,"campaign flagship has missiles")
	check(app.hud.top_bar.sector_id==32 and app.hud.buttons.galaxy==app.hud.top_bar.get_node("Galaxy").get_global_rect(),"campaign sector button")
	click(app.hud.buttons.galaxy.get_center())
	await step(0)
	check(menu.page=="campaign" and menu.visible and menu.from_pause,"galaxy from top bar")
	key(KEY_ESCAPE)
	await step(0)
	click(app.hud.minimap.radar.get_global_rect().get_center(),MOUSE_BUTTON_RIGHT)
	await step(0)
	check(menu.page=="campaign" and menu.visible and menu.from_pause,"galaxy from radar")
	key(KEY_ESCAPE)
	await step(0)
	var hq=app.sim
	# Keep the fixture's previously cleared sectors visible on the chart.
	app.session.campaign.checkpoint.visited.append_array([43,48])
	var audio:bool="--test-audio-toggle" in OS.get_cmdline_user_args()
	if audio: key(KEY_M)
	var score=app.audio.score.stream
	if audio: app.audio.score.seek(145.0)
	for u in hq.units.duplicate():
		if u.objective: hq.resolve_effect(u,PackedInt32Array([10000,0,0,0,0,0,0,0]),0); hq.settle_units()
	app._physics_process(.05)
	check(not menu.visible and 32 in hq.completed and hq.battle.fx.destruction.active(),"final explosion visible before reward")
	for frame in 30:
		if menu.visible: break
		app._physics_process(.05)
	await step(0)
	check(menu.visible and menu.report.visible and menu.page=="report" and menu.report.reward and 32 in hq.completed,"reward on completing HQ")
	check(hq.campaign_stats[2]==2,"destroyed stations on report")
	var frozen_time:float=hq.time
	app._physics_process(3)
	check(hq.time==frozen_time,"report pauses battlefield")
	await snap("reward")
	click(menu.buttons["continue"].get_center())
	await step(0)
	check(not menu.visible,"dismiss reward with mouse")
	hq.mother.pos=hq.nav.get_point_position(Vector2i(3,37))
	app.controls.center_selected()
	await step(0)
	click(app.project(hq.nav.get_point_position(Vector2i(0,37))),MOUSE_BUTTON_RIGHT)
	app._physics_process(5.0)
	await step(0)
	check(app.sim.sector_id==31 and app.session.campaign.current==31,"fly through gate from battlefield")
	check(menu.visible and menu.page=="report" and menu.report.previous==32 and not menu.report.reward,"sector jump report")
	check(app.sim.campaign_stats[2]==2 and app.sim.time==0,"retain counters and freeze arrival")
	check(not hq.sound.is_connected(app.audio.play_sound) and not hq.voice.is_connected(app.audio.play_voice),"detach previous sector audio")
	check(app.sim.sound.is_connected(app.audio.play_sound) and app.sim.voice.is_connected(app.audio.play_voice),"attach current sector audio")
	check(not app.controls.follow and not app.controls.follow_action and app.controls.placing==-1,"clear input state on sector jump")
	await snap("jump")
	if audio:
		check(app.audio.score.stream==score and app.audio.score.playing and not app.audio.score.stream_paused and app.audio.score.get_playback_position()>=144.0,"CD music across jump")
		check(app.audio.players.values().all(func(player): return not player.playing),"no unrelated effect at hyperspace entry")
		key(KEY_F10)
		check(app.audio.score.stream_paused,"music toggle on report")
		key(KEY_F10)
		key(KEY_M)
	key(KEY_ESCAPE)
	await step(0)
	check(not menu.visible and app.sector.visible and app.sim.time==0,"resume on arrival")
	var field=app.sector
	check(field.units.sim==app.sim and field.resources.sim==app.sim and field.effects.sim==app.sim and field.fog.sim==app.sim,"render layers follow jump to sector 31")
	check(field.get_node("Terrain").get_index()<field.units.get_index() and field.units.get_index()<field.resources.get_index() and field.resources.get_index()<field.effects.get_index() and field.effects.get_index()<field.fog.get_index(),"terrain, units, resources, effects and fog in draw order")
	await snap("arrival")
	var entry:Vector2=app.sim.mother.pos
	await check_defeat(0,31,true)
	check(app.sim.mother.pos==entry and 32 in app.sim.completed and app.sim.campaign_stats[2]==2,"retry at arrival gate keeps HQ progress")
	key(KEY_ESCAPE)
	await step(0)
	click(app.hud.buttons.home.get_center())
	await step(0)
	click(menu.buttons.campaign.get_center())
	await step(0)
	click(menu.buttons.fresh.get_center())
	await step(0)
	key(KEY_ESCAPE)
	await step(0)
	check(menu.page=="campaign" and app.session.campaign.current==31,"cancel replacing campaign")
	var previous=app.sim
	key(KEY_2)
	await step(0)
	check(galaxy.slot==1 and galaxy.selected==32 and app.sim==previous,"preview empty second slot without changing match")
	key(KEY_ENTER)
	await step(0)
	menu.dialog.name_field.text="Орион"
	click(menu.buttons.confirm.get_center())
	await step(0)
	check(app.session.active_slot==1 and app.session.campaign.commander=="Орион" and app.sim.sector_id==32,"launch second campaign by mouse")
	key(KEY_ENTER)
	await check_defeat(1,32,false)
	key(KEY_ESCAPE)
	await step(0)
	click(app.hud.buttons.home.get_center())
	await step(0)
	click(menu.buttons.campaign.get_center())
	await step(0)
	await snap("slots")
	click(menu.buttons.slot0.get_center())
	key(KEY_ENTER)
	await step(0)
	check(app.session.active_slot==0 and app.sim==previous and app.session.campaign.current==31,"resume first slot in memory")
	key(KEY_ESCAPE)
	await step(0)
	click(app.hud.buttons.home.get_center())
	await step(0)
	click(menu.buttons.campaign.get_center())
	await step(0)
	click(menu.buttons.slot1.get_center(),MOUSE_BUTTON_LEFT,false,true)
	await step(0)
	check(menu.page=="delete_campaign","Ctrl click requests deletion")
	key(KEY_ESCAPE)
	await step(0)
	check(FileAccess.file_exists(app.session.profiles[1].path),"cancel preserves second file")
	click(menu.buttons.slot1.get_center(),MOUSE_BUTTON_LEFT,false,true)
	await step(0)
	click(menu.buttons.confirm.get_center())
	await step(0)
	check(not FileAccess.file_exists(app.session.profiles[1].path) and not app.session.profiles[1].live and app.session.campaign.current==31,"confirmed deletion isolated to second slot")
	key(KEY_ESCAPE)
	await step(0)
	click(menu.buttons.exit.get_center())
	await step(0)
	check(menu.page=="exit","confirm exit during a match")
	key(KEY_ESCAPE)
	await step(0)
	await check_finale()
	click(menu.buttons.campaign.get_center())
	await step(0)
	click(menu.buttons.slot0.get_center(),MOUSE_BUTTON_LEFT,false,true)
	await step(0)
	click(menu.buttons.confirm.get_center())
	await step(0)
	check(menu.page=="campaign" and app.sim==m and not app.session.campaign.live and not FileAccess.file_exists(app.session.campaign.path),"delete active slot without resurrecting its simulation")
	key(KEY_ESCAPE)
	await step(0)
	click(menu.buttons.play.get_center())
	await step(0)
	check(not app.session.paused and not menu.visible and app.sim==m and m.time==0,"continue same mission")

func check_defeat(slot:int,sector:int,mouse:bool):
	var menu=app.menu
	var path:String=app.session.campaign.path
	var saved:=FileAccess.get_file_as_bytes(path)
	var audio:bool="--test-audio-toggle" in OS.get_cmdline_user_args()
	var clips:Array=menu.defeat.SOUNDS
	for i in 3:
		check(clips[i]==114+i and app.audio.clips[clips[i]].resource_path.ends_with("fx-%d.wav"%(114+i)),"defeat CD clip %d"%i)
	var audible:=audio and mouse
	if audible: key(KEY_M)
	var lost=app.sim
	lost.resolve_effect(lost.mother,PackedInt32Array([10000,0,0,0,0,0,0,0]),3); lost.settle_units()
	app._physics_process(.05)
	check(lost.finished and not menu.visible and not audible(clips[0]),"finish flagship destruction without duplicate FX-114")
	app._physics_process(3.0)
	check(menu.visible and menu.defeat.visible and menu.page=="defeat" and menu.defeat.sound_index==1,"CAMPLOSE opens once with first effect")
	key(KEY_ENTER)
	check(menu.page=="defeat","ignore early confirmation")
	for i in 3:
		check(self.audible(clips[i])==audible and menu.defeat.sound_index==i+1,"defeat sample %d respects mute"%i)
		app._physics_process(.1)
	app._physics_process(.5)
	check(menu.defeat.sound_index==3 and menu.page=="defeat","wait for input after three effects")
	if mouse:
		await snap("defeat")
		click(app.view_center())
		if audible: check(app.audio.ui_sound.playing and app.audio.ui_sound.stream==app.audio.clips[62],"defeat confirmation FX-62")
	else: key(KEY_ESCAPE)
	await step(0)
	check(menu.page=="campaign" and menu.galaxy.slot==slot and menu.galaxy.selected==sector and menu.buttons.has("launch"),"defeat returns to lost campaign slot")
	if audible: key(KEY_M)
	key(KEY_ENTER)
	await step(0)
	check(app.sim!=lost and app.sim.mother.alive and app.sim.sector_id==sector and menu.page=="report","retry from sector checkpoint")
	check(FileAccess.get_file_as_bytes(path)==saved,"defeat and retry preserve saved progress")
	key(KEY_ENTER)
	await step(0)

func check_finale():
	var menu=app.menu
	var final_field:=preload("res://scripts/mission.gd").new(57,Vector2i(-1,-1),57)
	app.session.campaign.checkpoint.sector=57
	app.session.campaign.checkpoint.visited.append(57)
	app.session.campaign_sim=final_field
	app.session.switch_field(final_field)
	for u in final_field.units.duplicate():
		if u.objective: final_field.resolve_effect(u,PackedInt32Array([10000,0,0,0,0,0,0,0]),0); final_field.settle_units()
	var audio:bool="--test-audio-toggle" in OS.get_cmdline_user_args()
	if audio: key(KEY_M)
	for i in 101: app._physics_process(.05)
	check(not menu.visible and final_field.reward_at<0,"Narvek has no regular reward screen")
	app._physics_process(.05)
	await get_tree().create_timer(.4).timeout
	check(menu.page=="movie" and menu.visible and app.session.movie.is_playing(),"Narvek movie starts")
	if audio:
		check(app.audio.score.stream_paused and not AudioServer.is_bus_mute(0),"movie replaces campaign music")
		key(KEY_M)
	check(AudioServer.is_bus_mute(0) and (not app.audio.score.playing or app.audio.score.stream_paused),"mute covers ending and music")
	await snap("narvek")
	if audio: key(KEY_ESCAPE)
	var deadline:=Time.get_ticks_msec()+16000
	while menu.page=="movie" and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	check(menu.victory.visible and menu.page=="winner" and not app.session.movie.visible,"movie ends on the WIN2 screen")
	await snap("winner")
	key(KEY_ENTER)
	await step(0)
	check(menu.page=="home" and menu.visible,"winner returns to title")
	app.session.campaign.checkpoint={}
	app.session.campaign.read()
	check(app.session.campaign.checkpoint.get("victory")==final_field.campaign_stats,"victory stats survive reload")
	app.session.enter_campaign()
	await step(0)
	check(menu.page=="winner","completed campaign opens results directly")
	key(KEY_ESCAPE)
	await step(0)

func run(scene):
	app=scene
	await get_tree().create_timer(.25).timeout
	app.set_physics_process(false)
	app.controls.can_confine=false
	DisplayServer.window_set_input_event_callback(func(_event): pass,get_window().get_window_id())
	# Focus and pointer crossings of the real window would also change the state.
	DisplayServer.window_set_window_event_callback(func(_event): pass,get_window().get_window_id())
	await check_real_input()
	var m=app.sim
	check(app.audio.muted and not app.audio.score.playing,"silent startup")
	await check_startup()
	check_captions()
	await check_title()
	await check_top_bar(m)
	check_confined_pointer()
	await check_edge_scroll()
	check_race_buttons(m)
	check_main_scene()
	await check_portrait_frame(m)
	check_input_map(m)
	check_trackpad()
	check_double_click(m)
	check_distant_sound()
	var prior_pointer:Vector2=app.controls.pointer
	app.controls.pointer=app.view_center()
	var notice=app.hud.notification
	app.hud.toast("Проверка уведомления",3.0)
	await step(0)
	check(notice.is_visible_in_tree() and notice.caption=="Проверка уведомления" and is_equal_approx(notice.get_global_rect().get_center().x,get_viewport().get_visible_rect().size.x*.5),"centered HUD notification")
	notice.remaining=0
	app.controls.pointer=prior_pointer
	await step(0)
	check(not notice.visible or notice.caption!="Проверка уведомления","expired HUD notification")
	app.controls.cursor_phase=0.0
	var frames:=[]
	for i in 9:
		app.controls.update_cursor(0.0 if i==0 else app.sim.STEP_DT,false)
		frames.append(app.controls.cursor.frame)
	check(frames==[0,1,2,3,4,3,2,1,0],"CD cursor ping-pong")
	for modifier in [KEY_CTRL,KEY_META]:
		var event:=InputEventKey.new()
		event.keycode=modifier
		for down in [true,false]:
			event.pressed=down
			Input.parse_input_event(event)
			await step(0)
			check(app.controls.cursor.frame_coords.y==int(down),"demolition modifier %d %s"%[modifier,down])

	if OS.get_cmdline_user_args().has("--test-audio-toggle"):
		click(app.hud.buttons.audio.get_center())
		await step(0)
		check(not app.audio.muted and not app.hud.top_bar.muted and app.audio.score.playing,"enable score from top bar")
		key(KEY_F9)
		app.audio.button_sound()
		check(not heard(app.audio.ui_sound) and app.audio.score.playing,"F9 silences effects independently")
		key(KEY_F9)
		key(KEY_F10)
		check(app.audio.score.stream_paused and app.prefs.values.effects==80,"F10 silences music independently")
		key(KEY_F10)
		var ui=app.audio.ui_sound
		var ok=app.audio.clips[62]
		var denied=app.audio.clips[117]
		check(ok.resource_path.ends_with("fx-062.wav") and denied.resource_path.ends_with("fx-117.wav"),"CD button clips")
		ui.stop()
		var closed:Array=m.research[58].slots.duplicate()
		m.research[58].slots.assign([0])
		click(app.hud.buttons["race0"].get_center())
		check(ui.playing and ui.stream==ok and app.controls.faction==0,"race tab clicks")
		await step(0)
		click(app.hud.buttons["make0"].get_center())
		check(ui.playing and ui.stream==denied and app.controls.placing==-1,"unavailable order gets rejection tone")
		m.research[58].slots.assign(closed)
		click(app.hud.buttons["race3"].get_center())
		await step(0)
		var prev:int=m.production
		m.production=15
		ui.stop()
		click(app.hud.buttons["make57"].get_center())
		check(ui.playing and ui.stream==ok and app.controls.placing==57,"placement clicks before construction")
		app.controls.update_cursor(0.0,true)
		check(app.controls.cursor.frame_coords.y==2,"placement overrides demolition")
		key(KEY_ESCAPE)
		app.controls.update_cursor(0.0,true)
		check(app.controls.cursor.frame_coords.y==1,"Escape returns to held demolition")
		click(app.hud.buttons["make57"].get_center())
		click(app.view_center(),MOUSE_BUTTON_RIGHT)
		app.controls.update_cursor(0.0,false)
		check(app.controls.cursor.visible and app.controls.cursor.frame_coords.y==0 and app.controls.cursor.position==app.view_center().round()+Vector2(0,2),"right click restores arrow at CD offset")
		m.production=prev
		check([Fx.UNIT_BUILT]+Fx.ABILITY==[60,66,22,34,46],"production clips")
		check(range(69,112).filter(func(n): return (n-69)%11<10).all(func(n): return app.audio.clips[n].get_length()>0),"40 original radio clips")
		m.commands.group(false)
		check(app.audio.radio.playing and app.audio.radio.stream in [app.audio.clips[102],app.audio.clips[103],app.audio.clips[104]],"flagship selection voice")
		m.commands.halt()
		check(app.audio.radio.playing and app.audio.radio.stream in [app.audio.clips[106],app.audio.clips[107],app.audio.clips[108]],"command replaces selection voice")
		ui.stop()
		click(app.hud.buttons["pause"].get_center())
		check(app.audio.radio.stream_paused and ui.playing and not ui.stream_paused,"pause radio but hear button")
		await step(0)
		ui.stop()
		click(app.hud.buttons["resume"].get_center())
		check(not app.session.paused and ui.playing,"resume click")
		await step(0)
		key(KEY_M)
		check(app.audio.muted and app.audio.score.stream_paused and not heard(app.audio.radio),"mute again")
		m.commands.select_unit(m.explorers[0])
		check(not heard(app.audio.radio),"selection stays muted")
		click(app.hud.buttons["race3"].get_center())
		check(not heard(ui),"buttons stay muted")
		m.selected.clear()
	check_sprites(m)
	check_descriptions()
	var before:float=m.time
	key(KEY_F2)
	check(app.test_view==null and not app.hud.buttons.has("duel"),"no test duel via F2 or HUD")
	open_duel()
	await step(0)
	check(app.test_view!=null and not app.sector.visible,"enter duel from BASIC")
	await snap("duel")
	click(app.test_view.buttons["size"].get_center())
	await step(0)
	var panel=app.test_view
	await drag_selection(panel.origin+Vector2(155,190)*panel.scale_factor,panel.origin+Vector2(84,91)*panel.scale_factor)
	check(panel.sim.selected.size()==2,"duel reverse box selects two scouts")
	key(KEY_2)
	key(KEY_SPACE)
	var arena=app.test_view.duel
	arena.sim.rng.seed=123
	arena.advance(5.5)
	await step(0)
	check(arena.count==4 and arena.battle.contacts>0,"group combat from UI")
	await snap("battle")
	key(KEY_V)
	key(KEY_SPACE)
	key(KEY_X)
	var mobile=app.test_view.duel
	mobile.sim.rng.seed=123
	# The chase starts on one draw in thirty.
	mobile.battle.order_rng.seed=123
	mobile.advance(10.0)
	await step(0)
	check(mobile.opponent.kind==33 and mobile.opponent.pos.x<479 and mobile.battle.contacts>0,"V switches to pursuing Explorer")
	await snap("pursuit")
	key(KEY_ESCAPE)
	await step(0)
	check(app.test_view==null and app.sector.visible and app.sim==m and m.time==before,"resume original BASIC")
	open_duel()
	await step(0)
	check(app.test_view!=null,"test arena reopens")
	key(KEY_B)
	await step(0)
	var view=app.test_view
	var bomb=view.sim.find_type(55)
	var matrix=view.sim.find_type(68)
	click(view.origin+bomb.pos*view.scale_factor)
	# The blast lands on the next tick, the station leaves on the one after.
	for i in 2: view.duel.battle.update()
	check(not bomb.alive and view.duel.opponent.hp[0]<view.duel.opponent.maximum[0],"Bomb detonation")
	click(view.origin+matrix.pos*view.scale_factor)
	click(view.origin+view.sim.explorers[0].pos*view.scale_factor,MOUSE_BUTTON_RIGHT)
	check(view.duel.battle.repairs.size()==1,"Repair Matrix dispatch")
	key(KEY_ESCAPE)
	await step(0)
	await snap("initial")
	await check_minimap(m)
	var dark=m.commands.point_unit(m.BLOCKADE,1)
	check(dark and not app.hud.minimap.on_radar(dark) and not m.commands.player_unit_at(dark.pos,0),"hidden blockade on radar and battlefield")
	check(app.sector.fog.displayed==m.discoveries.size() and app.sector.fog.fog_mask.get_pixel(0,0).r>0 and app.sector.fog.fog_mask.get_pixelv(m.cell_at(m.mother.pos)).r==0,"fog covers unknown space only")
	await drag_selection(app.project(Vector2(755,530)),app.project(Vector2(679,310)),false,"marquee")
	check(m.selected.size()==3 and not app.controls.dragging,"reverse box selects three scouts")
	await drag_selection(app.project(Vector2(571,300)),app.project(Vector2(627,366)),true)
	check(m.selected.size()==4 and m.mother not in m.selected,"Shift box adds fourth scout")
	key(KEY_1,true)
	key(KEY_ENTER)
	key(KEY_2,false,false,true)
	key(KEY_1)
	check(m.selected.size()==4 and m.mother not in m.selected,"Ctrl+1 records scouts")
	key(KEY_2,false,true)
	check(m.selected.size()==5 and m.mother in m.selected,"Cmd+2 records flagship and Shift+2 merges")
	click(app.hud.buttons.group2.get_center())
	key(KEY_F2)
	check(m.selected==[m.mother],"F2 recalls the same slot")
	click(app.hud.buttons.group2.get_center())
	check(m.selected.size()==5,"HUD records and recalls group")
	await snap("groups")
	var commands=app.hud.command_bar
	check(commands.hovered_group==2 and commands.buttons.group2==commands.groups[2].get_global_rect(),"group tooltip and hit area follow slot three")
	check(commands.buttons.size()==8 and not commands.buttons.has("1"),"four commands and four control groups")
	key(KEY_ENTER)
	await snap_dos_view()
	await step(2)
	await snap("shuttle")
	var selection=app.hud.selection_card
	# The longest row: name, damaged value and loss side by side.
	var row:=0.0
	for title in selection.SYSTEMS: row=maxf(row,ThemeDB.fallback_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,selection.NAME_SIZE).x)
	for part in selection.values_for(88,88,100): row+=selection.bold.get_string_size(part,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
	check(selection.values_for(25,50,100)==["25/50"," −50"] and selection.values_for(0,0,50)==["0/0"," −50"] and selection.values_for(30,50,50)==["30/50",""],"gauge shows the lost maximum")
	check(row+6<selection.gauges[2].size.x,"loss fits beside the system name")
	var bounds:Rect2=selection.get_global_rect()
	check(bounds.position.x>app.hud.minimap.radar.get_global_rect().end.x and bounds.end.x<app.hud.production.position.x and bounds.end.y==get_viewport().get_visible_rect().end.y,"selection card fits between radar and orders")
	var previous_pointer:Vector2=app.controls.pointer
	for index in 4:
		app.controls.pointer=selection.gauges[index].get_global_rect().get_center()
		await step(0)
		check(selection.hovered_system==index,"flagship subsystem hover %d"%index)
	check(selection.tooltip(m.mother,2).contains("шаттла") and selection.tooltip(m.explorers[0],2).contains("действия"),"different tech tips for flagship and scouts")
	app.controls.pointer=previous_pointer
	click(app.project(m.academy.pos+Vector2.UP*33))
	check(m.selected==[m.find_type(61)],"select tall Academy")
	await step(0)
	await snap("academy")
	check(selection.hovered_system==-1 and selection.rank_for(m.academy).is_empty(),"academy has no ship rank or active subsystem tip")
	app.hud.notification.remaining=0
	var center:Vector2=app.view_center()
	click(center,MOUSE_BUTTON_WHEEL_UP)
	check(app.zoom>1.8,"zoom")
	var sample:=center+Vector2(120,-55)
	check(app.project(app.unproject(sample)).is_equal_approx(sample) and app.world_rect().get_center().is_equal_approx(app.focus),"camera maps world and screen after zoom")
	click(center,MOUSE_BUTTON_WHEEL_DOWN)
	check(not app.hud.buttons.has("1") and app.hud.buttons.has_all(["0","2","3","4"]),"four commands without scout button")
	key(KEY_R)
	check(m.selected==[m.find_type(61)],"R leaves Academy selected")
	key(KEY_1)
	check(m.selected.size()==4,"recall scouts from saved group")
	var radar_area:Rect2=app.hud.minimap.radar.get_global_rect()
	click(radar_area.position+radar_area.size*Vector2(431,240)/m.WORLD,MOUSE_BUTTON_RIGHT,true)
	check(m.explorers.all(func(u): return u.convoy),"Shift right click on BASIC radar orders convoy")
	click(app.project(Vector2(431,240)),MOUSE_BUTTON_RIGHT,true)
	check(m.explorers.all(func(u): return u.convoy),"Shift + right click")
	click(app.project(m.academy.pos),MOUSE_BUTTON_RIGHT)
	check(m.explorers.all(func(u): return not u.convoy),"ordinary order resumes passing")
	await step(1)
	await snap("order")
	await step(125)
	# The flight and the lessons take 112 to 129 seconds, depending on the rolls.
	for extra in 40:
		if m.terran.treaty: break
		await step(1)
	check(m.terran.treaty,"academy")
	check(app.hud.top_bar.seconds==int(m.time) and app.hud.top_bar.branch.treaty,"top bar time and treaty after training")
	key(KEY_F)
	await step(0)
	check(app.hud.hint_index==0 and m.selected==m.explorers,"optional hint preserves selection")
	await snap("hint")
	check(app.hud.mission_hint.visible and app.hud.buttons.mission==app.hud.mission_hint.get_global_rect() and app.hud.mission_hint.message==m.data.hints[0].text,"mission hint text and dismissal area")
	click(app.hud.card.get_center())
	await step(0)
	check(app.hud.hint_index==-1 and not app.hud.mission_hint.visible and not app.hud.buttons.has("mission"),"dismiss hint")
	key(KEY_ENTER)
	await step(0)
	var production=app.hud.production
	var panel_rect:Rect2=production.get_global_rect()
	var screen:=get_viewport().get_visible_rect()
	check(screen.encloses(panel_rect) and panel_rect.position.y>=screen.end.y-app.hud.BASE,"production panel inside bottom HUD")
	var closed_races:Array=range(3).map(func(i): return m.research[58+i].slots.duplicate())
	for index in [1,2,0]:
		m.research[58+index].slots.assign([0])
		click(app.hud.buttons["race"+str(index)].get_center())
		await step(0)
		check(app.hud.top_bar.branch==m.research[58+index],"top bar switches to faction %d"%index)
		var aligned:bool=app.controls.faction==index and production.buttons.size()==20
		for slot in 16:
			var rect:Rect2=app.hud.buttons["make"+str(index*16+slot)]
			aligned=aligned and panel_rect.encloses(rect) and rect.is_equal_approx(production.orders.get_child(slot).get_global_rect())
		check(aligned,"all slots aligned in faction %d"%index)
	await step(0)
	check(app.controls.faction==0 and app.hud.buttons.has("make0"),"Computron panel")
	for i in 3: m.research[58+i].slots.assign(closed_races[i])
	click(app.hud.buttons["race3"].get_center())
	await step(0)
	for id in [48,49,56,63]:
		app.controls.pointer=app.hud.buttons["make"+str(id)].get_center()
		await step(0)
		var tip=app.hud.build_card
		check(tip.is_visible_in_tree() and tip.order==id and screen.encloses(tip.get_global_rect()) and tip.get_global_rect().end.y<panel_rect.position.y,"visible build card %d"%id)
		await snap("details"+str(id))
	app.controls.pointer=app.hud.buttons["make57"].get_center()
	await step(0)
	check(app.hud.top_bar.resource_count(1)=="%02d"%m.stock[103],"crystal count after harvesting")
	await snap("industry")
	click(app.hud.buttons["make57"].get_center())
	await step(0)
	var zone:Rect2i=app.camera.placement
	var locked_focus:Vector2=app.focus
	var locked_zoom:float=app.zoom
	check(app.controls.placing==57 and zone==m.construction.build_window() and app.world_rect().grow(.01).encloses(Rect2(Vector2(zone.position)*24,Vector2(zone.size)*24)),"preview station")
	app.controls.pan_map(Vector2(2300,1600))
	app.controls.change_zoom(1.2)
	key(KEY_SPACE)
	check(app.focus==locked_focus and app.zoom==locked_zoom and app.camera.placement==zone,"construction locks radar, zoom and centering")

	key(KEY_ESCAPE)
	check(app.controls.placing==-1 and not app.session.paused and not app.camera.placement.has_area(),"cancel without pausing")
	click(app.hud.buttons["make57"].get_center())
	app.controls.pointer=app.project(m.mother.pos)
	await step(0)
	check(app.hud.placement.visible and not app.hud.placement.problem.is_empty(),"placement warns about occupied flagship position")
	app.controls.pointer=app.project(Vector2(407,336))
	await step(0)
	check(app.hud.placement.is_visible_in_tree() and app.hud.placement.order==57 and app.hud.placement.problem.is_empty(),"valid station preview")
	check(not app.hud.build_card.visible,"hide build card during placement")
	await snap("placement")
	click(app.project(Vector2(407,336)))
	check(m.last_built!=null and m.last_built.kind==53 and app.controls.placing==-1 and not app.camera.placement.has_area(),"confirm station")
	await step(20)
	check(not app.hud.placement.visible,"hide preview after construction")
	click(app.hud.buttons["make49"].get_center())
	key(KEY_L)
	await step(0)
	check(m.explorers.size()==5 and m.selected==[m.last_built],"order and select latest ship")
	check(app.hud.top_bar.resource_count(1)=="%02d"%m.stock[103],"crystal count after unit order")
	await snap("factory")
	check(selection.rank_for(m.last_built).ends_with(" XP"),"new scout shows rank and experience")
	for code in [KEY_L,KEY_SPACE,KEY_ENTER]:
		var subject=m.mother if code==KEY_ENTER else m.last_built
		var origin:Vector2=subject.pos
		var press:=InputEventKey.new()
		press.keycode=code
		press.pressed=true
		get_viewport().push_input(press,true)
		subject.pos=Vector2(1200,900)
		await step(0)
		check(app.focus==subject.pos,"camera follows held key %d"%code)
		press.pressed=false
		get_viewport().push_input(press,true)
		subject.pos=origin
		await step(0)
		check(app.focus==Vector2(1200,900) and not app.controls.follow,"camera stops on release %d"%code)
	# Restore the selected ship for the next panel check.
	key(KEY_L)
	var station=m.find_type(53)
	app.controls.follow=null
	app.focus=station.pos
	app.update_camera()
	await step(0)
	click(app.project(station.pos))
	var before_drops:int=m.resources.size()
	key(KEY_E)
	check(m.selected==[station] and app.controls.follow==station and station.alive and m.resources.size()==before_drops,"E follows selected Missile Base without demolition")
	click(app.project(station.pos),MOUSE_BUTTON_LEFT,false,true)
	m.settle_units()
	check(station not in m.units and m.resources.size()==before_drops+2,"Ctrl-click leaves two pickups at Missile Base")
	# Place four ships in the open corridor and drive the real mouse handlers.
	var pack=m.commands.point_unit(Vector2(1583,504),0)
	check(m.commands.player_unit_at(pack.pos,0)==null,"unknown solinite cannot be inspected")
	app.focus=pack.pos+Vector2.LEFT*70
	app.update_camera()
	for i in 4:
		var u=m.explorers[i]
		u.pos=pack.pos+Vector2(-120+48*(i%2),-24+48*floori(i/2.0))
		u.heading=PI/2
		u.readiness=m.State.READY
	m.update_exploration()
	await step(0)
	check(app.sector.fog.displayed==m.discoveries.size() and app.hud.minimap.on_radar(pack),"radar cell revealed with scouts")
	click(app.project(pack.pos))
	await step(0)
	check(m.selected==[pack],"inspect intact solinite")
	await drag_selection(app.project(pack.pos+Vector2(-150,-55)),app.project(pack.pos+Vector2(-42,55)))
	check(m.selected.size()==4,"box selects four scouts at pack")
	click(app.project(pack.pos),MOUSE_BUTTON_RIGHT,true)
	check(m.selected.all(func(u): return u.close_attack and not u.convoy and m.battle.pursuit.get(u)==pack),"Shift click issues group close attack")
	click(app.project(pack.pos),MOUSE_BUTTON_RIGHT)
	check(m.selected.all(func(u): return not u.close_attack and u.course.is_empty()),"plain click restores ranged attack")
	m.tick(.3)
	await step(0)
	check(m.battle.shots.size()==4 and pack.hp[0]==100,"group launches at solinite before damage")
	await snap("pack-flight")
	await step(3)
	check(m.packs==1 and not pack.alive,"one group volley cracks targeted pack")
	await terran_panel(m)
	await other_panels(m)
	# Keep progress newer than both checkpoints while restarting BASIC.
	var live:=[]
	var files:=[]
	for slot in 2:
		app.session.enter_campaign(true,slot)
		app.session.leave_report()
		app.sim.tick(.25)
		app.sim.stock[103]=9+slot
		live.append(app.sim)
		files.append(FileAccess.get_file_as_bytes(app.session.campaign.path))
	app.session.enter_training()
	app.zoom=1.3
	app.focus=Vector2(890,960)
	app.controls.placing=57
	app.controls.button("pause")
	app.controls.button("restart")
	await step(0)
	click(app.menu.buttons.confirm.get_center())
	await step(0)
	check(app.session.started and not app.menu.visible and not app.session.paused and app.sim!=m,"restart opens fresh BASIC directly")
	check(app.sim==app.session.basic and app.sim.time==0 and app.controls.placing==-1 and not app.controls.follow,"reset BASIC field and controls")
	check(app.zoom==app.camera.START_ZOOM and app.focus==app.camera.START_FOCUS,"reset BASIC camera")
	for slot in 2:
		app.session.enter_campaign(false,slot)
		check(app.sim==live[slot] and app.sim.stock[103]==9+slot and is_equal_approx(app.sim.time,.25),"resume live campaign %d after BASIC restart"%slot)
		check(not files[slot].is_empty() and FileAccess.get_file_as_bytes(app.session.campaign.path)==files[slot],"unchanged checkpoint %d"%slot)
		app.session.profiles[slot].erase()
	app.quit_game(1 if failed else 0)

func terran_panel(m):
	app.controls.follow=null
	app.focus=Vector2(510,360)
	app.zoom=1.6
	app.update_camera()
	m.stock[106]=100
	m.stock[103]=100
	await step(0)
	for id in [59,58,62]:
		m.production=15
		click(app.hud.buttons["make"+str(id)].get_center())
		var spot:=Vector2.ZERO
		for x in range(12,30):
			if spot!=Vector2.ZERO: break
			for y in range(12,20):
				var point:=Vector2(23+24*x,24*y)
				if m.construction.placement_issue(id,point).is_empty():
					spot=point
					break
		app.controls.pointer=app.project(spot)
		await step(0)
		click(app.controls.pointer)
		check(app.controls.placing==-1 and m.owned(m.Research.kind_for(id))!=null,"panel places "+str(id))
	var fleet:Array=[]
	for id in [50,51,52,53,54,55,60,61]:
		m.production=15
		click(app.hud.buttons["make"+str(id)].get_center())
		check(app.controls.placing==-1 and m.last_built.kind==m.Research.kind_for(id),"panel launches "+str(id))
		fleet.append(m.last_built)
	m.selected.assign(fleet)
	await step(1)
	m.production=15
	app.hud.notification.remaining=0
	app.controls.pointer=Vector2(200,120)
	await step(0)
	await snap("terran-fleet")
	click(app.hud.buttons["make63"].get_center())
	await step(0)
	click(app.view_center())
	check(app.controls.placing==-1 and m.production==0 and m.battle.repairs.size()==1,"Controller orders a launch, not a second station")

func other_panels(m):
	for code in m.MATERIALS: m.stock[code]=200
	m.terrain_solid.clear()
	m.selected.clear()
	app.focus=Vector2(1008,816)
	app.zoom=1.2
	app.update_camera()
	for race in 3:
		m.units.clear()
		m.units.append(m.mother)
		m.mother.pos=Vector2(1007,816)
		m.update_exploration()
		m.paths.rebuild()
		m.research[58+race].slots.assign(range(16))
		click(app.hud.buttons["race"+str(race)].get_center())
		await step(0)
		check(app.controls.faction==race,"switch production tab %d"%race)
		for slot in [0,11,14,2,12,15]:
			var id:int=race*16+slot
			m.production=15
			click(app.hud.buttons["make"+str(id)].get_center())
			if not m.is_unit_order(id):
				check(app.camera.placement.has_area()==(slot!=15),"camera lock for order %d"%id)
				var offset:Vector2={0:Vector2(-120,0),11:Vector2(48,-72),14:Vector2(120,72),15:Vector2(220,-72)}[slot]
				app.controls.pointer=app.project(m.mother.pos+offset)
				await step(0)
				click(app.controls.pointer)
			check(app.controls.placing==-1 and m.production<15 and m.owned(m.Research.kind_for(id))!=null,"panel order %d"%id)
		await snap("fleet-"+str(race))
