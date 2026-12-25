extends Node2D

const GOLD:=Color("ffd48a")
const PALE:=Color("fff1d7")
const MUTED:=Color("a7b3c5")
const INK:=Color("080e19")
const LINE:=Color("394151")
const HOME:=["campaign","play","settings","credits","exit"]
const OPTIONS:=["sound","music","effects","voices","speed","camera","fullscreen","reset","back"]
const LABELS:={
	"play":"Обучение","campaign":"Кампания","settings":"Настройки","credits":"Авторы","exit":"Выход",
	"sound":"Звук","music":"Музыка","effects":"Эффекты","voices":"Голоса","speed":"Скорость игры",
	"camera":"Скорость камеры","fullscreen":"На весь экран","reset":"Сбросить","back":"Назад",
	"cancel":"Отмена","confirm":"Выйти",
}
const SHORTCUTS:={"sound":"M","effects":"F9","music":"F10","speed":"F5","fullscreen":"F11"}
const SPEEDS:=["Медленно","Обычно","Быстро"]
const DEFEAT:=preload("res://assets/textures/CAMPLOSE.png")
const Combat=preload("combat.gd")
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
const COVER:=preload("res://assets/textures/BACK.png")
const CREDITS:=preload("res://assets/textures/CREDITS.png")
var app
var result
var name_field:=LineEdit.new()
var slot_error:=""
var report=preload("campaign_report.gd").new()
var galaxy=preload("galaxy.gd").new()
var page:="home"
var from_pause:=false
var buttons:Dictionary={}
var tracks:Dictionary={}
var current:="play"
var drag:=""
var cover:=Sprite2D.new()
var font:Font
var bold:=FontVariation.new()

func setup(parent):
	app=parent
	font=ThemeDB.fallback_font
	bold.base_font=font
	bold.variation_embolden=.65
	cover.texture=COVER
	cover.show_behind_parent=true
	cover.material=ShaderMaterial.new()
	cover.material.shader=preload("title.gdshader")
	add_child(cover)
	name_field.hide()
	name_field.max_length=16
	name_field.placeholder_text="Командир"
	name_field.add_theme_font_size_override("font_size",22)
	name_field.mouse_default_cursor_shape=Control.CURSOR_ARROW
	add_child(name_field)
	get_viewport().size_changed.connect(queue_redraw)

func open(which:String,selection:=""):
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
	drag=""
	buttons.clear()
	tracks.clear()
	visible=true
	queue_redraw()

func items() -> Array:
	match page:
		"settings": return OPTIONS
		"report","movie","winner","defeat": return ["continue"]
		"credits": return ["back"]
		"exit","restart","new_campaign","delete_campaign": return ["cancel","confirm"]
	return HOME

func label(s:String,p:Vector2,sz:int,col:Color,heavy:=false,width:=-1.0,align:=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(bold if heavy else font,p,s,align,width,sz,col)

func centered(s:String,area:Rect2,sz:int,col:Color):
	label(s,Vector2(area.position.x,area.get_center().y+sz*.34),sz,col,true,area.size.x,HORIZONTAL_ALIGNMENT_CENTER)

func action_button(key:String,r:Rect2,title:String):
	buttons[key]=r
	var active:=current==key
	draw_rect(r,GOLD if active else Color("111c2c"))
	draw_rect(r,PALE if active else LINE,false,1)
	centered(title,r,19,INK if active else PALE)

func home(size:Vector2):
	var x:=maxf(54,size.x*.071)
	var w:=clampf(size.x*.274,350,460)
	var top:=size.y*.5-211
	var edge:=x+w
	# Small gold instrument marks echo the bevels on the DOS title screen.
	draw_line(Vector2(x,top),Vector2(edge,top),Color("785539"),1)
	draw_rect(Rect2(x,top-2,52,5),GOLD)
	for i in 5: draw_rect(Rect2(edge-i*8-3,top-5,3,10),GOLD.darkened(.13*i))
	label("ГЛАВНОЕ МЕНЮ",Vector2(x,top+47),22,GOLD,true)
	for i in HOME.size():
		var key:String=HOME[i]
		var r:=Rect2(x,top+80+71*i,w,60)
		buttons[key]=r
		var hot:=key==current
		var c:=r.get_center()
		var points:=PackedVector2Array([r.position,Vector2(r.end.x-14,r.position.y),Vector2(r.end.x,r.position.y+14),r.end,Vector2(x+14,r.end.y),Vector2(x,r.end.y-14),r.position])
		draw_colored_polygon(points,GOLD if hot else Color("0d1726ed"))
		draw_polyline(points,PALE if hot else LINE,1.3,true)
		var title:String=LABELS[key]
		if key=="play" and app.basic_started and not app.basic.finished: title="Продолжить обучение"
		label(title,Vector2(x+29,c.y+8),24,INK if hot else PALE,true)
		var arrow:=Vector2(edge-32,c.y)
		draw_polyline(PackedVector2Array([arrow+Vector2(-6,-7),arrow+Vector2(1,0),arrow+Vector2(-6,7)]),INK if hot else MUTED,2,true)
	label("↑ ↓   Выбор       Enter   Открыть",Vector2(x,size.y-52),16,MUTED)
	var audio:="Звук выключен" if app.muted else "Звук включён"
	buttons["audio"]=Rect2(size.x-260,size.y-80,210,44)
	label("M    "+audio,Vector2(size.x-315,size.y-52),16,GOLD if current=="audio" else MUTED,false,250,HORIZONTAL_ALIGNMENT_RIGHT)

func settings(size:Vector2):
	var p:=(size-Vector2(746,666))*.5
	draw_rect(Rect2(p,Vector2(746,666)),Color("080f1bf9"))
	draw_rect(Rect2(p,Vector2(746,666)),LINE,false,1)
	draw_rect(Rect2(p,Vector2(112,4)),GOLD)
	label("Настройки",p+Vector2(36,61),33,PALE,true)
	var values:Dictionary=app.prefs.values
	for i in 7:
		var key:String=OPTIONS[i]
		var r:=Rect2(p+Vector2(26,91+i*65),Vector2(694,58))
		var y:=r.get_center().y
		var x:=r.position.x
		buttons[key]=r
		if key==current:
			draw_rect(r,Color("202836"))
			draw_rect(Rect2(x,r.position.y,3,58),GOLD)
		label(LABELS[key],Vector2(x+16,y+7),20,PALE,true)
		if key in SHORTCUTS: label(SHORTCUTS[key],Vector2(x+222,y+6),16,MUTED)
		var track:=Rect2(x+289,y-20,390,40)
		tracks[key]=track
		if key in ["sound","fullscreen","speed"]:
			var options:=SPEEDS if key=="speed" else ["Выкл.","Вкл."]
			var width:=track.size.x/options.size()
			for j in options.size():
				var box:=Rect2(track.position+Vector2(j*width,0),Vector2(width-3,40))
				var active:=int(values[key])==j
				draw_rect(box,GOLD if active else Color("162130"))
				centered(options[j],box,16,INK if active else MUTED)
		else:
			var percent:int=values[key]
			var k:float=(percent-50)/150.0 if key=="camera" else percent/100.0
			track.size.x=302
			tracks[key]=track
			var start:=Vector2(track.position.x,y)
			var end:=start+Vector2(track.size.x,0)
			var thumb:=start.lerp(end,k)
			draw_line(start,end,LINE,6)
			draw_line(start,thumb,GOLD,6)
			draw_rect(Rect2(thumb-Vector2(4,11),Vector2(8,22)),PALE)
			label("%d%%"%percent,Vector2(end.x+14,y+6),18,PALE,true,68,HORIZONTAL_ALIGNMENT_RIGHT)
	var hint:="Изменения сохраняются автоматически" if values.sound else "Звук выключен. Нажми M, чтобы включить."
	if app.prefs.save_error: hint="Не удалось записать настройки на диск."
	label(hint,p+Vector2(40,567),16,MUTED)
	action_button("reset",Rect2(p+Vector2(40,588),Vector2(201,48)),LABELS.reset)
	action_button("back",Rect2(p+Vector2(500,588),Vector2(206,48)),"Назад    Esc")

# CD 0x3201A: play the three effects 100 ms apart, then wait another
# 100 ms before accepting input. This clock is independent of battle speed.
func advance_defeat(dt:float):
	defeat_time+=dt
	while defeat_index<DEFEAT_SOUNDS.size() and defeat_time+0.000001>=defeat_index*0.1:
		app.play_sound(DEFEAT_SOUNDS[defeat_index])
		defeat_index+=1

func winner(size:Vector2):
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
	buttons.clear()
	tracks.clear()
	var size:=get_viewport_rect().size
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
		winner(size)
		return
	if page=="report":
		report.render(self,size)
		return
	if page=="campaign":
		galaxy.render(self,size)
		return
	if page=="home":
		home(size)
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("03070dbf"))
	if page in ["new_campaign","delete_campaign"]:
		slot_dialog(size)
	elif page=="settings":
		settings(size)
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

func slot_dialog(size:Vector2):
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
	if drag:
		app.prefs.save()
		drag=""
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
		_: change(key,1)
	app.button_sound()

func change(key:String,direction:int):
	var value=app.prefs.values[key]
	match key:
		"speed": value=posmod(int(value)+direction,3)
		"fullscreen","sound": value=not value
		"camera": value=clampi(value+10*direction,50,200)
		_: value=clampi(value+5*direction,0,100)
	app.set_preference(key,value)

func slide(x:float):
	var track:Rect2=tracks[drag]
	var k:=clampf((x-track.position.x)/track.size.x,0,1)
	app.set_preference(drag,roundi(50+k*150) if drag=="camera" else roundi(k*100),false)

# CD 0x32BC6..0x32D35. F10 commits exactly three keys or restores the default.
func credits_key(code:int):
	if code==KEY_F10:
		app.choose_flagship(CODES.find(" ".join(sequence)+" F10")+1)
		sequence.clear()
		queue_redraw()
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
				if current in OPTIONS.slice(0,7): change(current,1 if e.keycode==KEY_RIGHT else -1)
				elif page in ["exit","restart","new_campaign","delete_campaign"] or current in ["reset","back"] and page=="settings":
					current=list[-2] if e.keycode==KEY_LEFT else list[-1]
			KEY_ENTER,KEY_KP_ENTER,KEY_SPACE: activate(current)
		queue_redraw()
		return
	if not e is InputEventMouse: return
	if drag:
		if e is InputEventMouseMotion: slide(e.position.x)
		if e is InputEventMouseButton and not e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			app.prefs.save()
			drag=""
			app.button_sound()
		return
	for key in buttons:
		if not buttons[key].has_point(e.position): continue
		current=key
		queue_redraw()
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			if key in tracks and tracks[key].has_point(e.position):
				if key in ["sound","fullscreen","speed"]:
					var k:float=(e.position.x-tracks[key].position.x)/tracks[key].size.x
					app.set_preference(key,floori(k*3) if key=="speed" else k>=.5)
					app.button_sound()
				else:
					drag=key
					slide(e.position.x)
			elif not key in tracks or key in ["sound","fullscreen","speed"]: activate(key)
		return
