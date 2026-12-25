extends Node

const Sim = preload("mission.gd")
const Sector = preload("sector.gd")
const Hud = preload("hud.gd")
var test_view
var sim := Sim.new()
var basic:=sim
const Campaign=preload("campaign.gd")
var profiles:Array[Campaign]=[]
var active_slot:=0
var campaign:Campaign:
	get: return profiles[active_slot]
var campaign_sim:Sim:
	get: return campaign.live
	set(value): campaign.live=value
var movie:VideoStreamPlayer
var movie_id:=""
var basic_started:=false
var sector := Sector.new()
var hud:Hud=preload("res://scenes/hud/hud.tscn").instantiate()
var camera := Camera2D.new()
var sky := ColorRect.new()
var pointer := Vector2.ZERO
var cursor:=Sprite2D.new()
var cursor_phase:=0.0
var press := Vector2.ZERO
var holding := false
var dragging := false
var panning := false
var paused := false
var prefs:=preload("preferences.gd").new()
var menu=preload("res://scenes/menu/title_menu.tscn").instantiate()
var started:=false
var muted:bool:
	get: return not prefs.values.sound
var remembered:={"music":80,"effects":80}
var zoom := 1.8
var focus := Vector2(504,364)
var basic_focus:=focus
var basic_zoom:=zoom
var sounds:Array[AudioStreamPlayer] = []
var ui_sound:=AudioStreamPlayer.new()
var radio:=AudioStreamPlayer.new()
var voices:Dictionary[int,AudioStream]={}
var score := AudioStreamPlayer.new()
var follow: Sim.Unit
var follow_key:=0
var faction:=3
var placing:=-1

func _ready():
	DisplayServer.window_set_min_size(Vector2i(960,600))
	var backdrop := CanvasLayer.new()
	backdrop.layer = -2
	add_child(backdrop)
	backdrop.add_child(sky)
	sky.mouse_filter=Control.MOUSE_FILTER_IGNORE
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.material=ShaderMaterial.new()
	sky.material.shader=preload("space.gdshader")
	add_child(sector)
	sector.setup(sim)
	sector.flagship_model=get_tree().get_meta("flagship_model",0)
	add_child(camera)
	var ui:=CanvasLayer.new()
	add_child(ui)
	ui.add_child(hud)
	hud.setup(self)
	hud.minimap.camera_requested.connect(pan_map)
	hud.minimap.order_requested.connect(func(point:Vector2,shift:bool): sim.order(point,shift))
	hud.minimap.galaxy_requested.connect(func(): show_menu("campaign",true))
	get_window().focus_exited.connect(func(): hud.minimap.dragging=false)
	ui.add_child(menu)
	menu.setup(self)
	movie=menu.get_node("Movie")
	ui.add_child(cursor)
	cursor.texture=preload("res://assets/textures/cursors.png")
	cursor.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	cursor.hframes=5
	cursor.vframes=3
	cursor.centered=false
	cursor.scale=Vector2(2,2)
	pointer=get_viewport().get_mouse_position()
	Input.mouse_mode=Input.MOUSE_MODE_HIDDEN
	movie.finished.connect(advance_movie)
	get_window().focus_exited.connect(release_camera)
	get_viewport().size_changed.connect(update_camera)
	update_camera()
	for key in ["061","062","117","016","064","067","059","101","068","079","090","035","045","047","048","049","115","021","017","018","019","020","030","031","032","033","065","005","007","008","036","037","038","039","040","041","042","043","044","006","029","001","002","003","004","009","011","013","014","023","024","025","026","027","028","015","060","066","022","034","046","114","116"]:
		var player:=AudioStreamPlayer.new()
		player.stream=load("res://assets/sounds/fx-"+key+".wav")
		player.volume_db=-13
		add_child(player)
		sounds.append(player)
	# UI feedback stays audible while gameplay audio is paused.
	ui_sound.volume_db=-13
	add_child(ui_sound)
	# Keep speech intelligible when a second command follows a selection.
	for race in 4:
		for variant in 10:
			var fx:=69+race*11+variant
			voices[fx]=load("res://assets/sounds/fx-%03d.wav"%fx)
	radio.volume_db=-9
	add_child(radio)
	sounds.append(radio)
	sim.voice.connect(play_voice)
	# CD 0x36AFE always goes back to track 02, including in campaign.
	var track:AudioStreamOggVorbis=load("res://assets/music/score.ogg")
	track.loop=true
	score.stream=track
	score.volume_db=-19
	add_child(score)
	sim.notice.connect(hud.toast)
	sim.sound.connect(play_sound)
	hud.toast("ЛКМ — выбор    ·    ПКМ — движение    ·    WASD — камера    ·    Esc — пауза",6.0)
	var testing:="--smoke-test" in OS.get_cmdline_user_args() and ResourceLoader.exists("res://tests/smoke.gd")
	var base:="user://campaign.save"
	if testing:
		prefs.path=""
		base=OS.get_temp_dir().path_join("scr-campaign-%d.save"%OS.get_process_id())
	for i in Campaign.SLOT_COUNT:
		var profile:=Campaign.new(i,base)
		if not testing: profile.read()
		profiles.append(profile)
	prefs.read()
	var restarting:=get_tree().has_meta("restart_training")
	if restarting: get_tree().remove_meta("restart_training")
	if restarting or "--basic" in OS.get_cmdline_user_args(): enter_training()
	else: play_movie("logo")
	if OS.has_feature("web"): prefs.values.fullscreen=false
	elif prefs.values.fullscreen: set_fullscreen(true)
	if testing and not restarting: smoke_test()

func show_menu(page:="home",from_pause:=false):
	holding=false
	dragging=false
	hud.minimap.dragging=false
	panning=false
	menu.from_pause=from_pause
	menu.open(page)
	hud.hide()
	hud.set_process(false)
	sector.hide()
	sky.material.set_shader_parameter("camera",Vector2.ZERO)
	apply_audio()

func show_training():
	menu.hide()
	hud.show()
	hud.set_process(true)
	sector.show()
	update_camera()
	apply_audio()

func switch_field(model:Sim):
	if sim==basic:
		basic_focus=focus
		basic_zoom=zoom
	if model==basic: zoom=basic_zoom
	for player in sounds: player.stop()
	sim.voice.disconnect(play_voice)
	sim.notice.disconnect(hud.toast)
	sim.sound.disconnect(play_sound)
	sector.hide()
	sector.queue_free()
	sim=model
	sector=Sector.new()
	add_child(sector)
	sector.setup(sim)
	sector.flagship_model=get_tree().get_meta("flagship_model",0)
	hud.sim=sim
	hud.buttons.clear()
	hud.hint_index=-1
	hud.notification.remaining=0
	sim.voice.connect(play_voice)
	sim.notice.connect(hud.toast)
	sim.sound.connect(play_sound)
	follow=null
	placing=-1
	holding=false
	dragging=false
	hud.minimap.dragging=false
	panning=false
	last_sound_frame.clear()
	focus=basic_focus if sim==basic else sim.mother.pos
	started=true
	paused=false
	show_training()
	if sim.sector_id:
		hud.hint_index=0
		hud.toast("Ошибка записи сохранения" if campaign.write_failed else "Сектор %d   ·   ПКМ по радару — галактика"%sim.sector_id)

func erase_campaign(slot:int) -> bool:
	var running:=profiles[slot].live==sim
	if not profiles[slot].erase(): return false
	if running:
		switch_field(basic)
		started=basic_started
		show_menu("campaign")
	return true

func enter_campaign(fresh:=false,slot:=active_slot,player_name:=""):
	if profiles[slot].unreadable: return
	if not fresh and profiles[slot].checkpoint.has("victory"):
		show_winner(profiles[slot])
		return
	active_slot=slot
	var load_field:bool=fresh or not campaign_sim or campaign_sim.finished
	if fresh or campaign.checkpoint.is_empty(): campaign_sim=campaign.begin(player_name)
	elif load_field: campaign_sim=campaign.restore()
	if campaign_sim==sim: resume_match()
	else: switch_field(campaign_sim)
	if load_field: show_report(0,false)

func play_ending():
	campaign.victory(sim)
	for player in sounds: player.stop()
	play_movie("ending")

# CD 0x3694D -> 0x50980 reads BIOS INT 1Ah, AH=0 (CX:DX since midnight).
func bios_ticks() -> int:
	var now:=Time.get_time_dict_from_system()
	var seconds:=int(now.hour)*3600+int(now.minute)*60+int(now.second)
	var fraction:=fposmod(Time.get_unix_time_from_system(),1.0)
	return floori((seconds+fraction)*0x1800b0/86400.0)

func talk_for_tick(ticks:int) -> String:
	# 0x2BD93 tests the clock before consuming the random draw at 0x2BDD1.
	return "talk%d"%(1+randi()%5) if ticks%7==0 else ""

func play_movie(id:String):
	movie_id=id
	show_menu("movie")
	movie.stream=load("res://assets/videos/%s.ogv"%id)
	movie.show()
	movie.play()
	if not movie.is_playing(): advance_movie()

func advance_movie(skip_intro:=false):
	var previous:=movie_id
	movie_id=""
	movie.stop()
	movie.hide()
	movie.stream=null
	if previous=="ending":
		show_winner()
	elif not skip_intro and previous=="logo":
		play_movie("intro")
	elif not skip_intro and previous=="intro":
		var talk:=talk_for_tick(bios_ticks())
		if talk: play_movie(talk)
		else: show_menu()
	else:
		show_menu()

func show_winner(profile:=campaign):
	menu.victory.prepare(profile,menu.SECRETS.pick_random())
	show_menu("winner")

func show_report(origin:int,reward:bool):
	for player in sounds: player.stop()
	menu.report.prepare(sim,campaign,origin,reward)
	show_menu("report")

func leave_report():
	if sim.jump_to: jump()
	else: show_training()

func jump():
	var origin:=sim.sector_id
	campaign_sim=campaign.jump(sim)
	switch_field(campaign_sim)
	show_report(origin,false)

func resume_match():
	if paused: pause_game()
	show_training()

func enter_training():
	basic_started=true
	if sim.sector_id:
		if basic.finished: basic=Sim.new()
		switch_field(basic)
		return
	if sim.finished:
		restart()
		return
	started=true
	resume_match()

func restart():
	if sim.sector_id:
		campaign_sim=campaign.restore()
		switch_field(campaign_sim)
		return
	# Complete the current input dispatch before replacing the scene.
	get_tree().set_meta("restart_training",true)
	get_tree().reload_current_scene.call_deferred()

func set_fullscreen(enabled:bool):
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED)

func set_preference(key:String,value,save:=true):
	if prefs.values[key]==value: return
	prefs.values[key]=value
	if key=="fullscreen": set_fullscreen(value)
	if key in ["effects","voices","music","sound"]: apply_audio()
	if save: prefs.save()
	menu.refresh()
	hud.queue_redraw()

func reset_preferences():
	if prefs.values.fullscreen: set_fullscreen(false)
	prefs.values=prefs.DEFAULTS.duplicate()
	remembered={"effects":80,"music":80}
	apply_audio()
	prefs.save()
	menu.refresh()

func apply_audio():
	ui_sound.volume_db=prefs.volume("effects",-13)
	if muted or not prefs.values.effects: ui_sound.stop()
	for player in sounds:
		var channel:="voices" if player==radio else "effects"
		player.volume_db=prefs.volume(channel,-9 if player==radio else -13)
		if muted or not prefs.values[channel]: player.stop()
		player.stream_paused=paused and not test_view
	score.volume_db=prefs.volume("music",-19)
	movie.volume_db=-80.0 if muted else prefs.volume("effects",-6)
	var silent:bool=(menu.visible and menu.page=="movie") or muted or not prefs.values.music or (paused and not menu.visible and not test_view)
	score.stream_paused=silent
	if not silent and not score.playing and DisplayServer.get_name()!="headless": score.play()

func audio_channel(key:String):
	# A channel shortcut must never lift the master mute.
	if prefs.values[key]:
		remembered[key]=prefs.values[key]
		set_preference(key,0)
	else:
		set_preference(key,remembered[key])
	var state:="вкл." if prefs.values[key] else "выкл."
	hud.toast(menu.LABELS[key]+"  ·  "+state+("    M — включить звук" if muted else ""))

var last_sound_frame:Dictionary={}

func play_voice(fx:int):
	if muted or not prefs.values.voices or (paused and not test_view): return
	radio.stream=voices[fx]
	radio.play()

func play_sound(n:int):
	var frame:=Engine.get_process_frames()
	if muted or not prefs.values.effects or last_sound_frame.get(n,-1)==frame: return
	last_sound_frame[n]=frame
	if (n in [Sim.LEARN_SOUND,Sim.LEVEL_SOUND] or n>=11) and sounds[n].playing: return
	sounds[n].play()

func quit_game(code:=0):
	paused=true
	stop_audio()
	# Let the audio mixer release active playbacks before the tree exits.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(code)

func _exit_tree():
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	stop_audio()

func stop_audio():
	score.stop()
	for player in sounds: player.stop()

func view_center() -> Vector2:
	return (get_viewport().get_visible_rect().size+Vector2(0,Hud.TOP-Hud.BASE))*.5

func world_rect() -> Rect2:
	var s:Vector2=(get_viewport().get_visible_rect().size-Vector2(0,Hud.TOP+Hud.BASE))/zoom
	return Rect2(focus-s*.5,s)

func update_camera():
	var edge:=world_rect().size*.5
	focus=focus.clamp(edge,Sim.WORLD-edge)
	camera.zoom=Vector2.ONE*zoom
	camera.position=focus+Vector2(0,(Hud.BASE-Hud.TOP)*.5/zoom)
	camera.force_update_scroll()
	sector.zoom=zoom
	sky.material.set_shader_parameter("camera",focus)

func project(point:Vector2) -> Vector2:
	return view_center()+(point-focus)*zoom

func unproject(point:Vector2) -> Vector2:
	return focus+(point-view_center())/zoom

func box() -> Rect2:
	var size:=get_viewport().get_visible_rect().size
	var corner:=pointer.clamp(Vector2(0,Hud.TOP),size-Vector2(0,Hud.BASE))
	return Rect2(press,corner-press).abs()

func pan_map(point:Vector2):
	follow=null
	focus=point
	update_camera()

func change_zoom(amount:float):
	var old := unproject(pointer)
	var size:=get_viewport().get_visible_rect().size
	var minimum:=maxf(size.x/Sim.WORLD.x,(size.y-Hud.BASE-Hud.TOP)/Sim.WORLD.y)
	zoom=clampf(zoom*amount,maxf(.53,minimum),3.7)
	focus+=old-unproject(pointer)
	follow=null
	update_camera()

func pause_game():
	paused=not paused
	holding=false
	dragging=false
	hud.minimap.dragging=false
	panning=false
	apply_audio()
	hud.queue_redraw()

func choose_flagship(model:int):
	# A BASIC restart reloads the scene. The choice lasts for the game session.
	get_tree().set_meta("flagship_model",model)
	sector.flagship_model=model
	if model and not muted and prefs.values.effects:
		ui_sound.stream=sounds[Sim.UNIT_BUILT_SOUND].stream
		ui_sound.play()

func button_sound(accepted:=true):
	if muted or not prefs.values.effects: return
	# CD 0x2F395 and 0x2E9E6. A rejected action replaces the normal click.
	ui_sound.stream=sounds[1 if accepted else 2].stream
	ui_sound.play()

func button(action:String):
	if action.begins_with("race"):
		button_sound()
		faction=int(action.trim_prefix("race"))
		placing=-1
		return
	if action.begins_with("make"):
		var id:=int(action.trim_prefix("make"))
		var problem:=sim.restriction(id)
		placing=-1
		if not problem.is_empty():
			hud.toast(problem)
			button_sound(false)
		elif Sim.is_unit_order(id):
			# Instant orders already play the production effect.
			if not sim.build(id): button_sound(false)
		else:
			button_sound()
			placing=id
			hud.notification.remaining=0
			follow=null
		return
	if action in ["0","2","4"]: placing=-1
	match action:
		"pause","resume": pause_game()
		"restart":
			if sim.finished: restart()
			else: show_menu("restart",true)
		"home": show_menu()
		"galaxy": show_menu("campaign",true)
		"settings": show_menu("settings",true)
		"quit": quit_game()
		"audio": set_preference("sound",muted)
		"0":
			var same:=sim.selected==[sim.mother]
			sim.group(false)
			if same: center_selected()
		"2": sim.halt()
		"3": hud.hint_index=(hud.hint_index+1)%sim.data.hints.size()
		"mission": hud.hint_index=-1
		"4":
			if sim.selected.is_empty():
				hud.toast("Сначала выбери объект")
				button_sound(false)
				return
			center_selected()
	button_sound()

func control_group(slot:int,save:bool,add:bool):
	if save:
		var ok:=sim.save_group(slot)
		button_sound(ok)
		if not ok: hud.toast("Выбери свои корабли")
		elif sim.control_groups[slot].is_empty(): hud.toast("Группа %d очищена"%(slot+1))
		else: hud.toast("Группа %d сохранена   ·   %d"%[slot+1,sim.control_groups[slot].size()])
	elif sim.recall_group(slot,add):
		placing=-1
		follow=null
	else:
		hud.toast("Выбери корабли и нажми Ctrl или ⌘ + %d"%(slot+1))

func release_camera():
	if follow_key:
		follow=null
		follow_key=0

func center_selected(held_key:=0):
	if not sim.selected.is_empty():
		follow_key=held_key
		follow=sim.selected[0]
		focus=follow.pos
		update_camera()

func _input(e:InputEvent):
	if not is_node_ready(): return
	if e is InputEventMouse: pointer=e.position
	if menu.visible and menu.page=="new_campaign" and e is InputEventKey:
		# Leave text, shortcuts and IME input to the name field.
		if e.pressed and not e.echo and e.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER]:
			get_viewport().set_input_as_handled()
			menu.activate("cancel" if e.keycode==KEY_ESCAPE else "confirm")
		return
	var code:=0
	if e is InputEventKey:
		code=e.physical_keycode if e.physical_keycode else e.keycode
		if not e.pressed and code==follow_key: release_camera()
	if e is InputEventKey and e.pressed and not e.echo:
		if menu.visible and menu.page=="credits" and code>=KEY_F1 and code<=KEY_F10:
			menu.credits_key(code)
			return
		match code:
			KEY_M:
				button("audio")
				return
			KEY_F5:
				set_preference("speed",(prefs.values.speed+1)%3)
				hud.toast("Скорость игры  ·  "+menu.settings.SPEEDS[prefs.values.speed])
				return
			KEY_F9,KEY_F10:
				audio_channel("effects" if code==KEY_F9 else "music")
				return
			KEY_F11:
				set_preference("fullscreen",not prefs.values.fullscreen)
				return
	if menu.visible:
		menu.handle(e)
		return
	if test_view:
		test_view.handle(e)
		return
	var complete:=sim.finished
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_ESCAPE and not complete:
			if placing>=0 and not paused: placing=-1
			else: pause_game()
			return
		if paused or complete: return
		if code in [KEY_1,KEY_2,KEY_3,KEY_4,KEY_F1,KEY_F2,KEY_F3,KEY_F4]:
			var slot:=code-KEY_F1 if code>=KEY_F1 else code-KEY_1
			control_group(slot,e.ctrl_pressed or e.meta_pressed,e.shift_pressed)
			return
		match code:
			KEY_X,KEY_H: button("2")
			KEY_ENTER:
				button("0")
				center_selected(code)
			KEY_L:
				if sim.last_built in sim.units and sim.last_built.owner==0:
					placing=-1
					sim.select_unit(sim.last_built)
					center_selected(code)
			KEY_F: button("3")
			KEY_E: button("4")
			KEY_SPACE: center_selected(code)
			KEY_EQUAL,KEY_KP_ADD: change_zoom(1.2)
			KEY_MINUS,KEY_KP_SUBTRACT: change_zoom(1/1.2)
	if paused or complete:
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			var action:=hud.button_at(pointer)
			if action in ["resume","restart","quit","home","settings"]: button(action)
		return
	if e is InputEventPanGesture:
		follow=null
		focus+=e.delta*24*prefs.values.camera/100.0/zoom
		update_camera()
	if e is InputEventMagnifyGesture:
		pointer=e.position
		change_zoom(e.factor)
	if e is InputEventMouseMotion:
		if hud.minimap.dragging: hud.minimap.drag(pointer)
		elif panning:
			focus-=e.relative/zoom
			follow=null
			update_camera()
		elif holding and pointer.distance_to(press)>3: dragging=true
	if not e is InputEventMouseButton: return
	var id:int=e.button_index
	if not e.pressed:
		if id==MOUSE_BUTTON_MIDDLE: panning=false
		if id==MOUSE_BUTTON_LEFT:
			if holding:
				if dragging or pointer.distance_to(press)>3:
					sim.select_box(Rect2(unproject(box().position),box().size/zoom),e.shift_pressed)
				else:
					sim.select_unit(sim.player_unit_at(unproject(pointer),12/zoom),e.shift_pressed)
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
	if hud.minimap.press(e,sim.sector_id!=0): return
	if over_hud(): return
	var point:=unproject(pointer)
	match id:
		MOUSE_BUTTON_WHEEL_UP: change_zoom(1.14)
		MOUSE_BUTTON_WHEEL_DOWN: change_zoom(1/1.14)
		MOUSE_BUTTON_MIDDLE: panning=true
		MOUSE_BUTTON_LEFT:
			if placing>=0:
				if sim.build(placing,point): placing=-1
				else: button_sound(false)
			elif e.ctrl_pressed or e.meta_pressed:
				sim.destroy(sim.player_unit_at(point,0))
			elif e.double_click and sim.player_unit_at(point,12/zoom) in sim.explorers:
				sim.group(true)
			else:
				press=pointer
				holding=true
		MOUSE_BUTTON_RIGHT:
			sim.order(point,e.shift_pressed)

func over_hud() -> bool:
	return pointer.y<Hud.TOP or pointer.y>get_viewport().get_visible_rect().size.y-Hud.BASE or hud.card.has_point(pointer)

func axis(a:Key,b:Key) -> int:
	return int(Input.is_physical_key_pressed(a) or Input.is_key_pressed(b))

func _physics_process(dt):
	if menu.visible:
		if menu.page=="defeat": menu.defeat.advance(dt)
		return
	dt*=prefs.rate
	if test_view:
		test_view.advance(dt)
		return
	if paused: return
	if sim.campaign_won: return
	if not sim.finished or sim.battle.destruction.active(): sim.tick(dt)
	elif not sim.sector_id: return
	if sim.campaign_won:
		play_ending()
	elif sim.finished and sim.sector_id and not sim.battle.destruction.active():
		for player in sounds: player.stop()
		show_menu("defeat")
	elif not sim.finished:
		if sim.reward_at>=0 and (sim.time+0.000001>=sim.reward_at or sim.jump_to):
			sim.reward_at=-1
			show_report(sim.sector_id,true)
		elif sim.jump_to: jump()
	if sim.finished: sector.queue_redraw()

func update_cursor(dt:float,demolish:bool):
	# CD 0x3EDC and 0x4B54 share a ping-pong counter across the three rows.
	cursor_phase=fmod(cursor_phase+dt*Sim.STEP_HZ,8.0)
	var row:=0
	if not menu.visible and not test_view and not paused and not sim.finished:
		if placing>=0: row=2
		elif demolish: row=1
	cursor.frame_coords=Vector2i(4-absi(4-int(cursor_phase)),row)
	# DOS draws the bottom row at mouse Y + 23, even for the round pointer.
	cursor.position=pointer.round()+Vector2.DOWN*cursor.scale.y
	cursor.visible=not movie.visible and get_viewport().get_visible_rect().has_point(pointer)

func _process(dt):
	update_cursor(dt,Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META))
	if menu.visible or test_view or paused or sim.finished: return
	var dir:=Vector2(axis(KEY_D,KEY_RIGHT)-axis(KEY_A,KEY_LEFT),axis(KEY_S,KEY_DOWN)-axis(KEY_W,KEY_UP))
	if not dir.is_zero_approx():
		follow=null
		focus+=dir.normalized()*dt*650*prefs.values.camera/100.0/zoom
		update_camera()
	elif follow:
		if follow not in sim.units or not sim.known_unit(follow): follow=null
		else:
			focus=follow.pos
			update_camera()
	sector.hover=null if over_hud() else sim.player_unit_at(unproject(pointer),12/zoom)
	sector.queue_redraw()

func smoke_test():
	var tester=load("res://tests/smoke.gd").new()
	add_child(tester)
	tester.run(self)
