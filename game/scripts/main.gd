extends Node

const Sim = preload("mission.gd")
const FieldCamera=preload("world/field_camera.gd")
const Sector = preload("sector.gd")
const Hud = preload("hud.gd")
const TitleMenu=preload("menu/title_menu.gd")
# Preloading the sector scene here would close a loading loop through the HUD.
@export var field_scene:PackedScene
# The test arena. Its script is not exported, so it has no type here.
var test_view
const Session=preload("game_session.gd")
const Controls=preload("player_input.gd")
const Audio=preload("game_audio.gd")
@onready var session:Session=$Session
@onready var controls:Controls=$PlayerInput
@onready var audio:Audio=$Audio
var sim:Sim:
	get: return session.sim
var sector:Sector
@onready var hud:Hud=$Interface/HUD
@onready var camera:FieldCamera=$FieldCamera
var prefs:=preload("preferences.gd").new()
@onready var menu:TitleMenu=$Interface/Menu
var zoom:float:
	get: return camera.magnification
	set(value): camera.magnification=value
var focus:Vector2:
	get: return camera.focus
	set(value): camera.focus=value

func _ready():
	DisplayServer.window_set_min_size(Vector2i(960,600))
	var testing:="--smoke-test" in OS.get_cmdline_user_args() and ResourceLoader.exists("res://tests/smoke.gd")
	session.setup(self,testing)
	prefs.read()
	audio.setup(self)
	replace_field()
	hud.setup(self)
	menu.setup(self)
	controls.setup(self,$Interface/Cursor)
	get_viewport().size_changed.connect(update_camera)
	update_camera()
	sim.notice.connect(hud.toast)
	session.show_training_hint()
	session.start()
	if OS.has_feature("web"): prefs.values.fullscreen=false
	elif prefs.values.fullscreen: set_fullscreen(true)
	if testing: smoke_test()

func replace_field():
	if sector:
		sector.hide()
		sector.queue_free()
	sector=field_scene.instantiate()
	add_child(sector)
	sector.setup(sim)
	sector.units.flagship_model=get_tree().get_meta("flagship_model",0)
	audio.bind(sim)

func _physics_process(dt):
	session.advance(dt)

func set_fullscreen(enabled:bool):
	controls.free_pointer()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED)

func set_preference(key:String,value,save:=true):
	if prefs.values[key]==value: return
	prefs.values[key]=value
	if key=="fullscreen": set_fullscreen(value)
	if key in ["effects","voices","music","sound"]: audio.apply_audio()
	if save: prefs.save()
	menu.refresh()
	hud.queue_redraw()

func reset_preferences():
	if prefs.values.fullscreen: set_fullscreen(false)
	prefs.values=prefs.DEFAULTS.duplicate()
	audio.remembered={"effects":80,"music":80}
	audio.apply_audio()
	prefs.save()
	menu.refresh()

func quit_game(code:=0):
	if OS.has_feature("web"):
		session.show_menu()
		return
	session.paused=true
	audio.stop_audio()
	# Let the audio mixer release active playbacks before the tree exits.
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(code)

func _exit_tree():
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	audio.stop_audio()

func view_center() -> Vector2:
	return camera.view_center()

func world_rect() -> Rect2:
	return camera.world_rect()

func update_camera():
	camera.update_camera()
	sector.effects.zoom=zoom

func project(point:Vector2) -> Vector2:
	return camera.project(point)

func unproject(point:Vector2) -> Vector2:
	return camera.unproject(point)

func choose_flagship(model:int):
	# A BASIC restart reloads the scene. The choice lasts for the game session.
	get_tree().set_meta("flagship_model",model)
	sector.units.flagship_model=model
	if model: audio.flagship_sound()

func smoke_test():
	var tester=load("res://tests/smoke.gd").new()
	add_child(tester)
	tester.run(self)
