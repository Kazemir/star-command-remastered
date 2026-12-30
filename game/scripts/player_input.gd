extends Node

const Sim=preload("mission.gd")
var app
const Hud=preload("hud.gd")
var hud:Hud
var sim:Sim:
	get: return app.sim
# CD 0x5C53 scrolls from the outer two pixels of 480. A window needs more.
const EDGE:=8.0
const EDGE_FULLSCREEN:=4.0
# CD 0x2CCFC adds a cell every four passes. At normal speed the third step
# equals the arrow keys, which always move three cells.
const EDGE_STEP:=.2
const EDGE_STEPS:=3
# Screen pixels per unit of a two finger swipe, and the share of the rest that
# the map covers per second. A swipe settles in about a tenth of a second.
const SWIPE:=16.0
const SWIPE_RATE:=18.0
var pointer := Vector2.ZERO
var pointer_inside:=false
var window_active:=true
var can_confine:=not OS.has_feature("web")
var free_until:=0
var edge_time:=0.0
var glide:=Vector2.ZERO
var cursor:=Sprite2D.new()
var cursor_phase:=0.0
var press := Vector2.ZERO
var holding := false
var dragging := false
var panning := false
var follow: Sim.Unit
# The held command that keeps the camera on a ship. Empty while E follows.
var follow_action:=&""
var faction:=3
var placing:=-1:
	set(value):
		if placing==value: return
		placing=value
		if value>=0 and value%16!=15:
			cancel_drag()
			follow=null
			follow_action=&""
			app.camera.placement=sim.construction.build_window()
		elif app.camera.placement.has_area():
			app.camera.placement=Rect2i()
		else: return
		app.update_camera()

func setup(host,ui:CanvasLayer):
	app=host
	hud=app.hud
	hud.minimap.camera_requested.connect(pan_map)
	hud.minimap.order_requested.connect(func(point:Vector2,shift:bool): sim.commands.order(point,shift))
	hud.minimap.galaxy_requested.connect(func(): app.session.show_menu("campaign",true))
	get_window().focus_exited.connect(cancel_drag)
	ui.add_child(cursor)
	cursor.texture=preload("res://assets/textures/cursors.png")
	cursor.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	cursor.hframes=5
	cursor.vframes=3
	cursor.centered=false
	cursor.scale=Vector2(2,2)
	pointer=get_viewport().get_mouse_position()
	get_window().focus_exited.connect(release_camera)
	get_window().focus_exited.connect(func(): window_active=false)
	get_window().focus_entered.connect(func(): window_active=true)
	get_window().mouse_exited.connect(func(): pointer_inside=false)

func cancel_drag():
	holding=false
	dragging=false
	hud.minimap.dragging=false
	panning=false
	glide=Vector2.ZERO

func reset_field():
	cancel_drag()
	follow=null
	follow_action=&""
	placing=-1
	if not sim.construction.unlocked(faction*16): faction=3

func box() -> Rect2:
	var size:=get_viewport().get_visible_rect().size
	var corner:=pointer.clamp(Vector2(0,Hud.TOP),size-Vector2(0,Hud.BASE))
	return Rect2(press,corner-press).abs()

func pan_map(point:Vector2):
	if app.camera.placement.has_area(): return
	follow=null
	glide=Vector2.ZERO
	app.focus=point
	app.update_camera()

func change_zoom(amount:float):
	if app.camera.placement.has_area(): return
	app.camera.zoom_at(pointer,amount)
	follow=null
	app.update_camera()

func button(action:String):
	if action.begins_with("race"):
		var race:=int(action.trim_prefix("race"))
		# CD 0x2F1C9..0x2F250 ignores a race whose base is still closed.
		if not sim.construction.unlocked(race*16): return
		app.audio.button_sound()
		faction=race
		placing=-1
		return
	if action.begins_with("make"):
		var id:=int(action.trim_prefix("make"))
		var problem:=sim.construction.restriction(id)
		placing=-1
		if not problem.is_empty():
			hud.toast(problem)
			app.audio.button_sound(false)
		elif Sim.is_unit_order(id):
			# Instant orders already play the production effect.
			if not sim.construction.build(id): app.audio.button_sound(false)
		else:
			app.audio.button_sound()
			placing=id
			hud.notification.remaining=0
			follow=null
		return
	if action in ["0","2","4"]: placing=-1
	match action:
		"pause","resume": app.session.pause_game()
		"restart":
			if sim.finished: app.session.restart()
			else: app.session.show_menu("restart",true)
		"home": app.session.show_menu()
		"galaxy": app.session.show_menu("campaign",true)
		"settings": app.session.show_menu("settings",true)
		"quit": app.quit_game()
		"audio": app.set_preference("sound",app.audio.muted)
		"0":
			var same:=sim.selected==[sim.mother]
			sim.commands.group(false)
			if same: center_selected()
		"2": sim.commands.halt()
		"3": hud.hint_index=(hud.hint_index+1)%sim.data.hints.size()
		"mission": hud.hint_index=-1
		"4":
			if sim.selected.is_empty():
				hud.toast("Сначала выбери объект")
				app.audio.button_sound(false)
				return
			center_selected()
	app.audio.button_sound()

func control_group(slot:int,save:bool,add:bool):
	if save:
		var ok:=sim.commands.save_group(slot)
		app.audio.button_sound(ok)
		if not ok: hud.toast("Выбери свои корабли")
		elif sim.control_groups[slot].is_empty(): hud.toast("Группа %d очищена"%(slot+1))
		else: hud.toast("Группа %d сохранена   ·   %d"%[slot+1,sim.control_groups[slot].size()])
	elif sim.commands.recall_group(slot,add):
		placing=-1
		follow=null
	else:
		hud.toast("Выбери корабли и нажми Ctrl или Cmd + %d"%(slot+1))

func release_camera():
	if follow_action:
		follow=null
		follow_action=&""

func center_selected(held:=&""):
	if app.camera.placement.has_area(): return
	if not sim.selected.is_empty():
		follow_action=held
		follow=sim.selected[0]
		app.focus=follow.pos
		app.update_camera()

func _input(e:InputEvent):
	if not app or not app.is_node_ready(): return
	# The input map goes by the place of a key. On-screen keyboards send none.
	if e is InputEventKey and not e.physical_keycode: e.physical_keycode=e.keycode
	if e is InputEventMouse:
		pointer=e.position
		pointer_inside=true
	if app.menu.visible and app.menu.page=="new_campaign" and e is InputEventKey:
		# Leave text, shortcuts and IME input to the name field.
		if e.pressed and not e.echo and (e.is_action("ui_cancel") or e.is_action("ui_text_submit")):
			get_viewport().set_input_as_handled()
			app.menu.activate("cancel" if e.is_action("ui_cancel") else "confirm")
		return
	if follow_action and e.is_action_released(follow_action): release_camera()
	if e is InputEventKey and e.pressed and not e.echo:
		# The secret codes of the CD credits use fixed keys.
		if app.menu.visible and app.menu.page=="credits" and e.physical_keycode>=KEY_F1 and e.physical_keycode<=KEY_F10:
			app.menu.credits_key(e.physical_keycode)
			return
		if global_command(e): return
	if app.menu.visible:
		app.menu.handle(e)
		# The Enter that opens the name dialog must not reach its field as well.
		if e is InputEventKey: get_viewport().set_input_as_handled()
		return
	if app.test_view:
		app.test_view.handle(e)
		return
	if e is InputEventKey:
		if e.pressed and not e.echo: field_command(e)
		return
	if app.session.paused or sim.finished:
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			var action:=hud.button_at(pointer)
			if action in ["resume","restart","quit","home","settings"]: button(action)
		return
	if e is InputEventMouseButton:
		field_click(e)
	else:
		field_motion(e)

# These work in the menus as well.
func global_command(e:InputEventKey) -> bool:
	if e.is_action("toggle_sound"): button("audio")
	elif e.is_action("cycle_speed"):
		app.set_preference("speed",(app.prefs.values.speed+1)%3)
		hud.toast("Скорость игры  ·  "+app.menu.settings.SPEEDS[app.prefs.values.speed])
	elif e.is_action("toggle_effects"): app.audio.audio_channel("effects")
	elif e.is_action("toggle_music"): app.audio.audio_channel("music")
	elif e.is_action("toggle_fullscreen"): app.set_preference("fullscreen",not app.prefs.values.fullscreen)
	else: return false
	return true

func field_command(e:InputEventKey):
	if e.is_action("pause") and not sim.finished:
		if placing>=0 and not app.session.paused: placing=-1
		else: app.session.pause_game()
		return
	if app.session.paused or sim.finished: return
	for slot in Sim.GROUP_COUNT:
		if e.is_action("group_%d"%(slot+1)):
			control_group(slot,e.ctrl_pressed or e.meta_pressed,e.shift_pressed)
			return
	if e.is_action("stop"): button("2")
	elif e.is_action("select_flagship"):
		button("0")
		center_selected(&"select_flagship")
	elif e.is_action("select_last_built"):
		if sim.last_built in sim.units and sim.last_built.owner==0:
			placing=-1
			sim.commands.select_unit(sim.last_built)
			center_selected(&"select_last_built")
	elif e.is_action("next_hint"): button("3")
	elif e.is_action("follow"): button("4")
	elif e.is_action("show_selected"): center_selected(&"show_selected")
	elif e.is_action("zoom_in"): change_zoom(1.2)
	elif e.is_action("zoom_out"): change_zoom(1/1.2)

func field_motion(e:InputEvent):
	if app.camera.placement.has_area(): return
	if e is InputEventPanGesture:
		follow=null
		glide+=e.delta*SWIPE*app.prefs.values.camera/100.0
	if e is InputEventMagnifyGesture:
		pointer=e.position
		change_zoom(e.factor)
	if e is InputEventMouseMotion:
		if hud.minimap.dragging: hud.minimap.drag(pointer)
		elif panning:
			app.focus-=e.relative/app.zoom
			follow=null
			app.update_camera()
		elif holding and pointer.distance_to(press)>3: dragging=true

func field_click(e:InputEventMouseButton):
	var id:int=e.button_index
	if not e.pressed:
		if id==MOUSE_BUTTON_MIDDLE: panning=false
		if id==MOUSE_BUTTON_LEFT:
			if holding:
				if dragging or pointer.distance_to(press)>3:
					sim.commands.select_box(Rect2(app.unproject(box().position),box().size/app.zoom),e.shift_pressed)
				else:
					sim.commands.click_unit(sim.commands.player_unit_at(app.unproject(pointer),12/app.zoom),e.shift_pressed)
			holding=false
			dragging=false
			hud.minimap.dragging=false
		return
	if id==MOUSE_BUTTON_LEFT:
		var action:=hud.button_at(pointer)
		if action.begins_with("group"):
			var slot:=int(action.trim_prefix("group"))
			control_group(slot,e.ctrl_pressed or e.meta_pressed or sim.control_groups[slot].is_empty(),e.shift_pressed)
			return
		if not action.is_empty():
			button(action)
			return
	if placing>=0 and id==MOUSE_BUTTON_RIGHT:
		placing=-1
		return
	if app.camera.placement.has_area() and id!=MOUSE_BUTTON_LEFT: return
	if not app.camera.placement.has_area() and hud.minimap.press(e,sim.sector_id!=0): return
	if over_hud(): return
	var point:Vector2=app.unproject(pointer)
	match id:
		MOUSE_BUTTON_WHEEL_UP: change_zoom(1.14)
		MOUSE_BUTTON_WHEEL_DOWN: change_zoom(1/1.14)
		MOUSE_BUTTON_MIDDLE: panning=true
		MOUSE_BUTTON_LEFT:
			if placing>=0:
				if sim.construction.build(placing,point,app.camera.placement): placing=-1
				else: app.audio.button_sound(false)
			elif e.ctrl_pressed or e.meta_pressed:
				sim.commands.destroy(sim.commands.player_unit_at(point,0))
			else:
				var u:=sim.commands.player_unit_at(point,12/app.zoom) if e.double_click else null
				if u and u.owner==0 and u.mobile:
					sim.commands.select_same(u,field_view(),e.shift_pressed)
					return
				press=pointer
				holding=true
		MOUSE_BUTTON_RIGHT:
			sim.commands.order(point,e.shift_pressed)

# The part of the map between the panels.
func field_view() -> Rect2:
	var size:=get_viewport().get_visible_rect().size
	var corner:Vector2=app.unproject(Vector2(0,Hud.TOP))
	return Rect2(corner,app.unproject(Vector2(size.x,size.y-Hud.BASE))-corner)

func over_hud() -> bool:
	return pointer.y<Hud.TOP or pointer.y>get_viewport().get_visible_rect().size.y-Hud.BASE or hud.card.has_point(pointer)

func battle_active() -> bool:
	return not app.menu.visible and not app.test_view and not app.session.paused and not sim.finished

func fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]

# A confined macOS window cannot be resized, and going full screen is animated.
func free_pointer():
	free_until=Time.get_ticks_msec()+2000
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE

# Keeps the pointer in a windowed battle, so the edges scroll as in DOS.
# It never pulls in a pointer that is still outside.
func confines(inside:bool) -> bool:
	if not can_confine or not window_active or not battle_active(): return false
	if fullscreen() or Time.get_ticks_msec()<free_until: return false
	return inside or Input.mouse_mode==Input.MOUSE_MODE_CONFINED_HIDDEN

func edge_direction() -> Vector2:
	if not pointer_inside or not window_active or holding or panning or hud.minimap.dragging: return Vector2.ZERO
	var size:=get_viewport().get_visible_rect().size
	var zone:=EDGE_FULLSCREEN if fullscreen() else EDGE
	return Vector2(int(pointer.x>=size.x-zone)-int(pointer.x<zone),int(pointer.y>=size.y-zone)-int(pointer.y<zone))

func update_cursor(dt:float,demolish:bool):
	# CD 0x3EDC and 0x4B54 share a ping-pong counter across the three rows.
	cursor_phase=fmod(cursor_phase+dt*Sim.STEP_HZ,8.0)
	var row:=0
	if battle_active():
		if placing>=0: row=2
		elif demolish: row=1
	cursor.frame_coords=Vector2i(4-absi(4-int(cursor_phase)),row)
	var movie:bool=app.session.movie.visible
	var screen:=get_viewport().get_visible_rect()
	var inside:=pointer_inside and window_active and screen.has_point(pointer)
	var confined:=confines(inside)
	if confined:
		# The border itself may report an exit or a point past the last pixel.
		inside=true
		pointer_inside=true
		pointer=pointer.clamp(Vector2.ZERO,screen.size-Vector2.ONE)
	# DOS draws the bottom row at mouse Y + 23, even for the round pointer.
	cursor.position=pointer.round()+Vector2.DOWN*cursor.scale.y
	cursor.visible=inside and not movie
	# macOS hides the system cursor on the whole screen, not only over the game.
	var mode:=Input.MOUSE_MODE_VISIBLE
	if confined: mode=Input.MOUSE_MODE_CONFINED_HIDDEN
	elif inside or movie: mode=Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode!=mode: Input.mouse_mode=mode

# The map catches up with the fingers instead of jumping on every event.
func glide_map(dt:float):
	var step:=glide if glide.length()<.25 else glide*(1-exp(-SWIPE_RATE*dt))
	glide-=step
	var goal:Vector2=app.focus+step/app.zoom
	app.focus=goal
	app.update_camera()
	# At the edge of the map the rest of the swipe is lost, not saved up.
	if not is_equal_approx(app.focus.x,goal.x): glide.x=0
	if not is_equal_approx(app.focus.y,goal.y): glide.y=0

func _process(dt):
	update_cursor(dt,Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META))
	if not battle_active():
		edge_time=0.0
		glide=Vector2.ZERO
		return
	var dir:=Input.get_vector("camera_left","camera_right","camera_up","camera_down")
	var edge:=edge_direction()
	if edge.is_zero_approx(): edge_time=0.0
	else:
		# The CD moves both axes at full speed in a corner. Arrow keys win here.
		if dir.is_zero_approx(): dir=edge*minf(1+floorf(edge_time/EDGE_STEP+.001),EDGE_STEPS)/EDGE_STEPS
		edge_time+=dt
	if not app.camera.placement.has_area() and not dir.is_zero_approx():
		follow=null
		glide=Vector2.ZERO
		app.focus+=dir*dt*650*app.prefs.values.camera/100.0/app.zoom
		app.update_camera()
	elif app.camera.placement.has_area(): glide=Vector2.ZERO
	elif follow:
		glide=Vector2.ZERO
		if follow not in sim.units or not sim.known_unit(follow): follow=null
		else:
			app.focus=follow.pos
			app.update_camera()
	elif not glide.is_zero_approx(): glide_map(dt)
	app.sector.hover=null if over_hud() else sim.commands.player_unit_at(app.unproject(pointer),12/app.zoom)
	app.sector.refresh()
