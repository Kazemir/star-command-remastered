extends "menu_canvas.gd"

const DEFEAT:=preload("res://assets/textures/CAMPLOSE.png")
const Combat=preload("../combat.gd")
const DEFEAT_SOUNDS:=[Combat.SMALL_LOSS_SOUND,Combat.LOSS_SOUND,Combat.LARGE_LOSS_SOUND]
var defeat_time:=0.0
var defeat_index:=0
const WINNER:=preload("res://assets/textures/WIN2.png")
# CD 0x31C0D chooses one of five tips for the DOS credits screen.
const SECRETS:=["F1 F1 F1 F10","F3 F2 F3 F10","F2 F3 F3 F10","F4 F1 F1 F10","F4 F4 F1 F10"]
# CD 0x32CDC also accepts a sixth model, absent from the victory tips.
const CODES:=SECRETS+["F3 F3 F4 F10"]
var secret:=""
var sequence:=PackedStringArray()
const CREDITS:=preload("res://assets/textures/CREDITS.png")
var app
var result
@onready var name_field:LineEdit=$Commander
var slot_error:=""
var report=preload("campaign_report.gd").new()
var galaxy=preload("galaxy.gd").new()
var page:="home"
var from_pause:=false
@onready var cover:Sprite2D=$Cover
@onready var home=$Home
@onready var settings=$Settings

func setup(parent):
	app=parent
	resized.connect(refresh)

func refresh():
	if not app: return
	if page=="home":
		home.current=current
		home.resume_training=app.basic_started and not app.basic.finished
		home.muted=app.muted
		home.queue_redraw()
	elif page=="settings":
		settings.current=current
		settings.values=app.prefs.values
		settings.save_error=app.prefs.save_error
		settings.queue_redraw()
	queue_redraw()

func open(which:String,selection:=""):
	settings.finish_drag(app)
	var previous:=page
	page=which
	if page=="defeat":
		defeat_time=0.0
		defeat_index=0
	slot_error=""
	name_field.visible=page=="new_campaign"
	if name_field.visible:
		var profile=app.profiles[galaxy.slot]
		name_field.text="" if profile.checkpoint.is_empty() else profile.commander
		name_field.grab_focus()
		name_field.select_all()
	sequence.clear()
	current=selection if selection else items()[0]
	if name_field.visible: current="confirm"
	if page=="home" and not selection and app.started and not app.sim.finished and not app.sim.sector_id: current="play"
	if page=="campaign":
		galaxy.hovered=-1
		if previous not in ["new_campaign","delete_campaign"] or from_pause:
			galaxy.slot=app.active_slot
		galaxy.select(self,app.profiles[galaxy.slot].current,previous!="defeat")
	home.visible=page=="home"
	settings.visible=page=="settings"
	buttons=home.buttons if home.visible else settings.buttons if settings.visible else {}
	visible=true
	refresh()

func items() -> Array:
	match page:
		"settings": return settings.keys
		"report","movie","winner","defeat": return ["continue"]
		"credits": return ["back"]
		"exit","restart","new_campaign","delete_campaign": return ["cancel","confirm"]
	return home.keys

# CD 0x3201A: play the three effects 100 ms apart, then wait another
# 100 ms before accepting input. This clock is independent of battle speed.
func advance_defeat(dt:float):
	defeat_time+=dt
	while defeat_index<DEFEAT_SOUNDS.size() and defeat_time+0.000001>=defeat_index*0.1:
		app.play_sound(DEFEAT_SOUNDS[defeat_index])
		defeat_index+=1

func winner():
	var k:=minf((size.y-70.0)/480.0,size.x/640.0)
	var p:=((size-Vector2(640,480)*k)*.5-Vector2(0,35)).round()
	draw_rect(Rect2(Vector2.ZERO,size),Color.BLACK)
	draw_texture_rect(WINNER,Rect2(p,Vector2(640,480)*k),false)
	var stats:PackedInt32Array=result.checkpoint.victory
	centered(result.commander,Rect2(p+Vector2(86,231)*k,Vector2(112,14)*k),roundi(10*k),PALE)
	for i in 5:
		var value:="%03d"%stats[i]
		var x:float=[260,336,412,487,562][i]
		centered(value,Rect2(p+Vector2(x-16,231)*k,Vector2(32,14)*k),roundi(minf(10,48.0/value.length())*k),PALE)
	centered("Секретный флагман   ·   Экран авторов   ·   "+secret,Rect2(p+Vector2(0,389)*k,Vector2(640,29)*k),roundi(11*k),GOLD)
	var hint:="Кампания завершена" if not result.write_failed else "Не удалось сохранить результат"
	label(hint,Vector2(p.x,size.y-32),20,PALE,true)
	action_button("continue",Rect2(p.x+640*k-300,size.y-60,300,46),"В главное меню    Enter")

func _draw():
	if not app: return
	if page not in ["home","settings"]: buttons.clear()
	var scale_factor:=minf(size.y/454.0,size.x*.76/640.0)
	cover.scale=Vector2.ONE*scale_factor
	cover.position=Vector2(size.x*.685,size.y*.51)
	cover.visible=page not in ["credits","campaign","report","movie","winner","defeat"]
	if page=="movie":
		draw_rect(Rect2(Vector2.ZERO,size),Color.BLACK)
		app.movie.size=Vector2(320,200)*minf(size.x/320,size.y/200)
		app.movie.position=(size-app.movie.size)*.5
		return
	if page=="defeat":
		draw_rect(Rect2(Vector2.ZERO,size),Color.BLACK)
		var dim:=Vector2(640,480)*minf(size.x/640,size.y/480)
		draw_texture_rect(DEFEAT,Rect2((size-dim)*.5,dim),false)
		return
	if page=="winner":
		winner()
		return
	if page=="report":
		report.render(self,size)
		return
	if page=="campaign":
		galaxy.render(self,size)
		return
	if page=="home":
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("03070dbf"))
	if page in ["new_campaign","delete_campaign"]:
		slot_dialog()
	elif page=="settings":
		return
	elif page=="credits":
		var dim:=Vector2(640,480)*minf((size.y-124)/480,(size.x-60)/640)
		draw_texture_rect(CREDITS,Rect2((size-dim)*.5-Vector2(0,34),dim),false)
		var model:int=app.sector.flagship_model
		if model:
			draw_texture_rect_region(app.sector.SECRET_HULLS,Rect2(size.x*.5-176,size.y-81,46,46),Rect2(0,46*(model-1),46,46))
		action_button("back",Rect2(size.x*.5-110,size.y-82,220,48),"Назад    Esc")
	else:
		var box:=Rect2(size*.5-Vector2(272,120),Vector2(544,240))
		draw_rect(box,INK)
		draw_rect(box,LINE,false,1)
		var restart:=page=="restart"
		label("Начать заново?" if restart else "Выйти из игры?",box.position+Vector2(32,61),30,PALE,true)
		label("Текущая партия будет потеряна.",box.position+Vector2(32,107),19,MUTED)
		for i in 2:
			var key:=["cancel","confirm"][i] as String
			action_button(key,Rect2(box.position+Vector2(32+i*248,154),Vector2(232,52)),"Начать заново" if i and restart else LABELS[key])

func slot_dialog():
	var p:=(size-Vector2(608,298))*.5
	var profile=app.profiles[galaxy.slot]
	var deleting:=page=="delete_campaign"
	var replacing:bool=not profile.checkpoint.is_empty()
	var title:="Удалить кампанию?" if deleting else "Имя командира"
	draw_rect(Rect2(p,Vector2(608,298)),INK)
	draw_rect(Rect2(p,Vector2(608,298)),LINE,false)
	label(title,p+Vector2(32,58),30,PALE,true)
	var summary:="Слот %d"%(galaxy.slot+1)
	if replacing: summary+="   ·   %s   ·   Сектор %d"%[profile.commander,profile.current]
	label(summary,p+Vector2(32,100),19,GOLD)
	if deleting:
		label(slot_error if slot_error else "Весь прогресс в этом слоте будет удалён.",p+Vector2(32,163),19,PALE)
	else:
		name_field.position=p+Vector2(32,119)
		name_field.size=Vector2(544,48)
		label("Прежнее сохранение будет заменено." if replacing else "Автосохранение при переходе между секторами.",p+Vector2(32,195),17,MUTED)
	action_button("cancel",Rect2(p+Vector2(32,220),Vector2(260,50)),"Отмена    Esc")
	var accept:="Заменить" if replacing else "Начать"
	action_button("confirm",Rect2(p+Vector2(316,220),Vector2(260,50)),"Удалить" if deleting else accept+"    Enter")

func back():
	settings.finish_drag(app)
	app.button_sound()
	if page=="winner":
		app.show_menu()
	elif page=="report":
		app.leave_report()
	elif page in ["new_campaign","delete_campaign"]:
		open("campaign")
	elif from_pause:
		app.show_training()
	elif page!="home":
		open("home",page)
	elif app.started and not app.sim.finished:
		app.resume_match()

func activate(key:String):
	match key:
		"back","cancel","continue":
			back()
			return
		"settings","credits": open(key)
		"audio":
			app.button("audio")
			return
		"play": app.enter_training()
		"campaign": open(key)
		"exit":
			if app.started and not app.sim.finished: open("exit")
			else: app.quit_game()
		"confirm":
			if page=="new_campaign":
				var player_name:=name_field.text
				name_field.hide()
				app.enter_campaign(true,galaxy.slot,player_name)
			elif page=="delete_campaign":
				if app.erase_campaign(galaxy.slot): open("campaign")
				else:
					slot_error="Не удалось удалить файл"
					queue_redraw()
					app.button_sound(false)
					return
			elif page=="restart": app.restart()
			else: app.quit_game()
		"reset": app.reset_preferences()
		_: settings.change(app,key,1)
	app.button_sound()

# CD 0x32BC6..0x32D35. F10 commits exactly three keys or restores the default.
func credits_key(code:int):
	if code==KEY_F10:
		app.choose_flagship(CODES.find(" ".join(sequence)+" F10")+1)
		sequence.clear()
		refresh()
	elif sequence.size()<10:
		sequence.append("F%d"%(code-KEY_F1+1))

func handle(e:InputEvent):
	if page=="defeat":
		if defeat_time+0.000001<0.3: return
		var key_down:bool=e is InputEventKey and e.pressed and not e.echo
		var click:bool=e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]
		if key_down or click:
			app.show_menu("campaign")
			app.button_sound()
		return
	if page=="movie":
		if e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
			app.advance_movie(e.keycode==KEY_ESCAPE)
		elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			app.advance_movie()
		return
	if page=="winner":
		if (e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]) or (e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT):
			back()
		return
	if page=="campaign":
		galaxy.handle(self,e)
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var list:=items()
		match e.keycode:
			KEY_ESCAPE: back()
			KEY_UP,KEY_DOWN,KEY_TAB:
				var step:=-1 if e.keycode==KEY_UP or (e.keycode==KEY_TAB and e.shift_pressed) else 1
				current=list[posmod(list.find(current)+step,list.size())]
			KEY_LEFT,KEY_RIGHT:
				if page=="settings" and settings.values.has(current): settings.change(app,current,1 if e.keycode==KEY_RIGHT else -1)
				elif page in ["exit","restart","new_campaign","delete_campaign"] or current in ["reset","back"] and page=="settings":
					current=list[-2] if e.keycode==KEY_LEFT else list[-1]
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: activate(current)
		refresh()
		return
	if not e is InputEventMouse: return
	if settings.drag:
		settings.handle_drag(app,e)
		return
	for key in buttons:
		if not buttons[key].has_point(e.position): continue
		current=key
		refresh()
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			if page=="settings" and settings.press(app,key,e.position): return
			activate(key)
		return
