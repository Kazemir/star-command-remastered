extends Node

const Sim=preload("mission.gd")
var app
const Preferences=preload("preferences.gd")
var prefs:Preferences
var muted:bool:
	get: return not prefs.values.sound
var remembered:={"music":80,"effects":80}
var sounds:Array[AudioStreamPlayer] = []
@onready var ui_sound:AudioStreamPlayer=$Interface
@onready var radio:AudioStreamPlayer=$Radio
var voices:Dictionary[int,AudioStream]={}
@onready var score:AudioStreamPlayer=$Score
var model:Sim
var last_sound_frame:Dictionary={}

func setup(host):
	app=host
	prefs=app.prefs
	for key in ["061","062","117","016","064","067","059","101","068","079","090","035","045","047","048","049","115","021","017","018","019","020","030","031","032","033","065","005","007","008","036","037","038","039","040","041","042","043","044","006","029","001","002","003","004","009","011","013","014","023","024","025","026","027","028","015","060","066","022","034","046","114","116","000"]:
		var player:=AudioStreamPlayer.new()
		player.stream=load("res://assets/sounds/fx-"+key+".wav")
		player.volume_db=-13
		add_child(player)
		sounds.append(player)
	# UI feedback stays audible while gameplay audio is paused.
	ui_sound.volume_db=-13
	# Keep speech intelligible when a second command follows a selection.
	for race in 4:
		for variant in 10:
			var fx:=69+race*11+variant
			voices[fx]=load("res://assets/sounds/fx-%03d.wav"%fx)
	radio.volume_db=-9
	sounds.append(radio)
	# CD 0x36AFE always goes back to track 02, including in campaign.
	var track:AudioStreamOggVorbis=load("res://assets/music/score.ogg")
	track.loop=true
	score.stream=track
	score.volume_db=-19

func bind(field:Sim):
	if model:
		model.sound.disconnect(play_sound)
		model.voice.disconnect(play_voice)
	stop_effects()
	last_sound_frame.clear()
	model=field
	model.voice.connect(play_voice)
	model.sound.connect(play_sound)

func stop_effects():
	for player in sounds: player.stop()

func stop_audio():
	score.stop()
	ui_sound.stop()
	stop_effects()

func apply_audio():
	ui_sound.volume_db=prefs.volume("effects",-13)
	if muted or not prefs.values.effects: ui_sound.stop()
	for player in sounds:
		var channel:="voices" if player==radio else "effects"
		player.volume_db=prefs.volume(channel,-9 if player==radio else -13)
		if muted or not prefs.values[channel]: player.stop()
		player.stream_paused=app.session.paused and not app.test_view
	score.volume_db=prefs.volume("music",-19)
	app.session.movie.volume_db=-80.0 if muted else prefs.volume("effects",-6)
	var silent:bool=(app.menu.visible and app.menu.page=="movie") or muted or not prefs.values.music or (app.session.paused and not app.menu.visible and not app.test_view)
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
	if muted or not prefs.values.voices or (app.session.paused and not app.test_view): return
	radio.stream=voices[fx]
	radio.play()

func play_sound(n:int):
	var frame:=Engine.get_process_frames()
	if muted or not prefs.values.effects or last_sound_frame.get(n,-1)==frame: return
	last_sound_frame[n]=frame
	if (n in [Sim.LEARN_SOUND,Sim.LEVEL_SOUND] or n>=11) and sounds[n].playing: return
	sounds[n].play()

func flagship_sound():
	if muted or not prefs.values.effects: return
	ui_sound.stream=sounds[Sim.UNIT_BUILT_SOUND].stream
	ui_sound.play()

func button_sound(accepted:=true):
	if muted or not prefs.values.effects: return
	# CD 0x2F395 and 0x2E9E6. A rejected action replaces the normal click.
	ui_sound.stream=sounds[1 if accepted else 2].stream
	ui_sound.play()
