extends Node

# Volume and mute live on the buses of default_bus_layout.tres. Players only
# hold the mix: the level of each source at the default setting.
const Sim=preload("mission.gd")
const Fx=preload("fx.gd")
const Preferences=preload("preferences.gd")
const BUSES:={"music":&"Music","effects":&"Effects","voices":&"Voices"}
const EFFECTS_DB:=-13.0
# These start over. Other interface effects first play to the end.
const RESTARTED:=[Fx.SELECT,Fx.DENIED]+Fx.TECH
const Main=preload("main.gd")
var app:Main
var prefs:Preferences
var muted:bool:
	get: return not prefs.values.sound
var remembered:={"music":80,"effects":80}
var clips:Dictionary[int,AudioStream]={}
# Interface effects may overlap, so each one gets a player on first use.
var players:Dictionary[int,AudioStreamPlayer]={}
# UI feedback stays audible while gameplay audio is paused.
@onready var ui_sound:AudioStreamPlayer=$Interface
# One voice, so a command following a selection stays intelligible.
@onready var radio:AudioStreamPlayer=$Radio
@onready var score:AudioStreamPlayer=$Score
# CD 0x3656C plays field effects on eight channels and drops the ninth.
@onready var channels:Array=$Field.get_children()
var model:Sim
var last_sound_frame:Dictionary={}
# World pixels from the screen center to the end of the first CD zone.
const REACH:=500.0
# Effects started in this frame, by number: [frame, channel].
var started:Dictionary={}

func setup(host:Main):
	app=host
	prefs=app.prefs
	for fx in Fx.COUNT:
		var path:="res://assets/sounds/fx-%03d.wav"%fx
		if ResourceLoader.exists(path): clips[fx]=load(path)
	# CD 0x36AFE always goes back to track 02, including in campaign.
	var track:AudioStreamOggVorbis=load("res://assets/music/score.ogg")
	track.loop=true
	score.stream=track

func bind(field:Sim):
	if model:
		model.sound.disconnect(play_sound)
		model.voice.disconnect(play_voice)
	stop_effects()
	last_sound_frame.clear()
	started.clear()
	model=field
	model.voice.connect(play_voice)
	model.sound.connect(play_sound)

func field_players() -> Array:
	return channels+players.values()+[radio]

func stop_effects():
	for player in field_players(): player.stop()

func stop_audio():
	score.stop()
	ui_sound.stop()
	stop_effects()

func apply_audio():
	AudioServer.set_bus_mute(0,muted)
	for key in BUSES:
		var bus:=AudioServer.get_bus_index(BUSES[key])
		AudioServer.set_bus_mute(bus,prefs.values[key]==0)
		if prefs.values[key]: AudioServer.set_bus_volume_db(bus,prefs.volume(key))
	var paused:bool=app.session.paused and not app.test_view
	for player in field_players(): player.stream_paused=paused
	# Music that nobody hears waits at its place.
	var silent:bool=(app.menu.visible and app.menu.page=="movie") or muted or not prefs.values.music or (paused and not app.menu.visible)
	score.stream_paused=silent
	if not silent and not score.playing and DisplayServer.get_name()!="headless": score.play()

func audio_channel(key:String):
	# A channel shortcut must never lift the master mute.
	if prefs.values[key]:
		remembered[key]=prefs.values[key]
		app.set_preference(key,0)
	else:
		app.set_preference(key,remembered[key])
	var state:="вкл." if prefs.values[key] else "выкл."
	app.hud.toast(app.menu.LABELS[key]+"  ·  "+state+("    M — включить звук" if muted else ""))

func play_voice(fx:int):
	if app.session.paused and not app.test_view: return
	radio.stream=clips[fx]
	radio.play()

# Distance 1 ends the first CD zone, 2 the second. The levels are the CD's,
# where a click has 90. Its first two zones rise with distance, see combat.md.
static func loudness(distance:float,wave:=false) -> float:
	if wave: return (40.0 if distance<1 else 30.0 if distance<2 else 10.0)/90
	if distance<1: return lerpf(88,25,distance)/90
	return lerpf(25,10,minf(distance-1,1))/90

func level_at(at:Vector2,n:int) -> float:
	# A zoomed out view shows more than the CD screen, so the zones grow.
	var view:Vector2=app.world_rect().size
	var away:Vector2=(at-app.focus).abs()
	return loudness(maxf(away.x,away.y)/maxf(REACH,maxf(view.x,view.y)*.5),n==Fx.LEARN)

func play_at(fx:int,at:Vector2):
	var frame:=Engine.get_process_frames()
	var level:=EFFECTS_DB+linear_to_db(level_at(at,fx))
	var latest:Array=started.get(fx,[-1,0])
	var i:int=latest[1]
	if latest[0]==frame:
		# A volley is one sample. Copies in step would only add up and clip.
		if level<=channels[i].volume_db: return
	else:
		i=channels.find_custom(func(player): return not player.playing)
		if i<0: return
		started[fx]=[frame,i]
		channels[i].stream=clips[fx]
		channels[i].play()
	channels[i].volume_db=level

func play_sound(fx:int,at:=Vector2.INF):
	if at!=Vector2.INF:
		play_at(fx,at)
		return
	var frame:=Engine.get_process_frames()
	if last_sound_frame.get(fx,-1)==frame: return
	last_sound_frame[fx]=frame
	if not players.has(fx):
		var player:=AudioStreamPlayer.new()
		player.stream=clips[fx]
		player.volume_db=EFFECTS_DB
		player.bus=BUSES.effects
		add_child(player)
		players[fx]=player
	if players[fx].playing and fx not in RESTARTED: return
	players[fx].play()

func play_interface(fx:int):
	ui_sound.stream=clips[fx]
	ui_sound.play()

func flagship_sound():
	play_interface(Fx.UNIT_BUILT)

# CD 0x2F395 and 0x2E9E6. A rejected action replaces the normal click.
func button_sound(accepted:=true):
	play_interface(Fx.CLICK if accepted else Fx.DENIED)
