extends Node

const Sim=preload("mission.gd")
const Main=preload("main.gd")
var app:Main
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
var paused:=false
var started:=false
var basic_focus:Vector2
var basic_zoom:float

func setup(host:Main,testing:bool):
	app=host
	basic_focus=app.focus
	basic_zoom=app.camera.preferred_zoom
	movie=app.menu.get_node("Movie")
	movie.finished.connect(advance_movie)
	var base:="user://campaign.save"
	if testing:
		app.prefs.path=""
		base=OS.get_temp_dir().path_join("scr-campaign-%d.save"%OS.get_process_id())
	for i in Campaign.SLOT_COUNT:
		var profile:=Campaign.new(i,base)
		if not testing: profile.read()
		profiles.append(profile)

func start():
	if "--basic" in OS.get_cmdline_user_args(): enter_training()
	else: play_movie("logo")

func show_menu(page:="home",from_pause:=false):
	app.controls.cancel_drag()
	app.menu.from_pause=from_pause
	app.menu.open(page)
	app.hud.hide()
	app.hud.set_process(false)
	app.sector.hide()
	app.camera.menu_background()
	app.audio.apply_audio()

func show_training():
	app.menu.hide()
	app.hud.show()
	app.hud.set_process(true)
	app.sector.show()
	app.update_camera()
	app.audio.apply_audio()

func switch_field(model:Sim):
	if sim==basic:
		basic_focus=app.focus
		basic_zoom=app.camera.preferred_zoom
	if model==basic: app.zoom=basic_zoom
	sim.notice.disconnect(app.hud.toast)
	sim=model
	app.replace_field()
	app.hud.sim=sim
	app.hud.buttons.clear()
	app.hud.hint_index=-1
	app.hud.notification.remaining=0
	sim.notice.connect(app.hud.toast)
	app.controls.reset_field()
	app.focus=basic_focus if sim==basic else sim.mother.pos
	started=true
	paused=false
	show_training()
	if sim.sector_id:
		app.hud.hint_index=0
		app.hud.toast("Ошибка записи сохранения" if campaign.write_failed else "Сектор %d   ·   ПКМ по радару — галактика"%sim.sector_id)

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
	app.audio.stop_effects()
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
	app.menu.victory.prepare(profile,app.menu.SECRETS.pick_random())
	show_menu("winner")

func show_report(origin:int,reward:bool):
	app.audio.stop_effects()
	app.menu.report.prepare(sim,campaign,origin,reward)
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
		if basic.finished:
			reset_training()
			return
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
	reset_training()

func reset_training():
	app.audio.stop_effects()
	basic=Sim.new()
	basic_started=true
	basic_focus=app.camera.START_FOCUS
	basic_zoom=app.camera.START_ZOOM
	switch_field(basic)
	show_training_hint()

func show_training_hint():
	app.hud.toast("ЛКМ — выбор    ·    ПКМ — движение    ·    WASD — камера    ·    Esc — пауза",6.0)

func pause_game():
	paused=not paused
	app.controls.cancel_drag()
	app.audio.apply_audio()
	app.hud.queue_redraw()

func advance(dt):
	if app.menu.visible:
		if app.menu.page=="defeat": app.menu.defeat.advance(dt)
		return
	dt*=app.prefs.rate
	if app.test_view:
		app.test_view.advance(dt)
		return
	if paused: return
	if sim.campaign_won: return
	if not sim.finished or sim.finale_pending or sim.battle.fx.destruction.active(): sim.tick(dt)
	elif not sim.sector_id: return
	if sim.campaign_won:
		play_ending()
	elif sim.finished and sim.sector_id and not sim.finale_pending and not sim.battle.fx.destruction.active():
		app.audio.stop_effects()
		show_menu("defeat")
	elif not sim.finished:
		if sim.reward_at>=0 and (sim.time+0.000001>=sim.reward_at or sim.jump_to):
			sim.reward_at=-1
			show_report(sim.sector_id,true)
		elif sim.jump_to: jump()
	if sim.finished: app.sector.refresh()
