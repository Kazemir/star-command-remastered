extends "menu_canvas.gd"

# CD 0x31C0D chooses one of five tips for the DOS credits screen.
const SECRETS:=["F1 F1 F1 F10","F3 F2 F3 F10","F2 F3 F3 F10","F4 F1 F1 F10","F4 F4 F1 F10"]
# CD 0x32CDC also accepts a sixth model, absent from the victory tips.
const CODES:=SECRETS+["F3 F3 F4 F10"]
var sequence:=PackedStringArray()
const CREDITS:=preload("res://assets/textures/CREDITS.png")
const Main=preload("../main.gd")
var app:Main
@onready var dialog=$SlotDialog
@onready var report=$Report
@onready var victory=$Victory
@onready var defeat=$Defeat
@onready var galaxy=$Galaxy
var page:="home"
var from_pause:=false
@onready var cover:Sprite2D=$Cover
@onready var home=$Home
@onready var settings=$Settings

@onready var pages:={
	"home":home,"settings":settings,"campaign":galaxy,
	"new_campaign":dialog,"delete_campaign":dialog,
	"report":report,"winner":victory,"defeat":defeat,
}
const MenuCanvas=preload("menu_canvas.gd")
@onready var active_view:Control=home

func setup(parent:Main):
	app=parent
	resized.connect(refresh)
	defeat.sound_requested.connect(app.audio.play_sound)
	defeat.confirmed.connect(return_after_defeat)
	galaxy.back_requested.connect(back)
	galaxy.dialog_requested.connect(open)
	galaxy.feedback.connect(app.audio.button_sound)
	galaxy.launch_requested.connect(func(index:int): app.session.enter_campaign(false,index))

func refresh():
	if not app: return
	if page=="home":
		home.current=current
		home.resume_training=app.session.basic_started and not app.session.basic.finished
		home.muted=app.audio.muted
		home.queue_redraw()
	elif page=="settings":
		settings.current=current
		settings.values=app.prefs.values
		settings.save_error=app.prefs.save_error
		settings.queue_redraw()
	elif dialog.visible:
		dialog.current=current
		dialog.queue_redraw()
	queue_redraw()

func open(which:String,selection:=""):
	settings.finish_drag(app)
	var previous:=page
	page=which
	visible=true
	if active_view: active_view.hide()
	active_view=pages.get(page)
	if active_view: active_view.show()
	if page=="defeat": defeat.start()
	if dialog.visible:
		dialog.present(app.session.profiles[galaxy.slot],galaxy.slot,page=="delete_campaign")
	sequence.clear()
	current=selection if selection else items()[0]
	if page=="new_campaign": current="confirm"
	if page=="home" and not selection and app.session.started and not app.sim.finished and not app.sim.sector_id: current="play"
	if page=="campaign":
		var keep_slot:=previous in ["new_campaign","delete_campaign"] and not from_pause
		galaxy.present(app.session.profiles,galaxy.slot if keep_slot else app.session.active_slot,from_pause,previous!="defeat")
	buttons=active_view.buttons if active_view is MenuCanvas else {}
	refresh()

func items() -> Array:
	match page:
		"settings": return settings.keys
		"report","movie","winner","defeat": return ["continue"]
		"credits": return ["back"]
		"exit","restart","new_campaign","delete_campaign": return ["cancel","confirm"]
	return home.keys

func return_after_defeat():
	app.session.show_menu("campaign")
	app.audio.button_sound()

func _draw():
	if not app: return
	if not active_view: buttons.clear()
	var scale_factor:=minf(size.y/454.0,size.x*.76/640.0)
	cover.scale=Vector2.ONE*scale_factor
	cover.position=Vector2(size.x*.685,size.y*.51)
	cover.visible=page not in ["credits","campaign","report","movie","winner","defeat"]
	if page=="movie":
		draw_rect(Rect2(Vector2.ZERO,size),Color.BLACK)
		app.session.movie.size=Vector2(320,200)*minf(size.x/320,size.y/200)
		app.session.movie.position=(size-app.session.movie.size)*.5
		return
	if active_view and not (dialog.visible or settings.visible):
		return
	draw_rect(Rect2(Vector2.ZERO,size),Color("03070dbf"))
	if dialog.visible or settings.visible:
		return
	elif page=="credits":
		var dim:=Vector2(640,480)*minf((size.y-124)/480,(size.x-60)/640)
		draw_texture_rect(CREDITS,Rect2((size-dim)*.5-Vector2(0,34),dim),false)
		var model:int=app.sector.units.flagship_model
		if model:
			draw_texture_rect_region(app.sector.units.SECRET_HULLS,Rect2(size.x*.5-176,size.y-81,46,46),Rect2(0,46*(model-1),46,46))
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

func back():
	settings.finish_drag(app)
	app.audio.button_sound()
	if page=="winner":
		app.session.show_menu()
	elif page=="report":
		app.session.leave_report()
	elif page in ["new_campaign","delete_campaign"]:
		open("campaign")
	elif from_pause:
		app.session.show_training()
	elif page!="home":
		open("home",page)
	elif app.session.started and not app.sim.finished:
		app.session.resume_match()

func activate(key:String):
	match key:
		"back","cancel","continue":
			back()
			return
		"settings","credits": open(key)
		"audio":
			app.controls.button("audio")
			return
		"play": app.session.enter_training()
		"campaign": open(key)
		"exit":
			if app.session.started and not app.sim.finished: open("exit")
			else: app.quit_game()
		"confirm":
			if page=="new_campaign":
				var player_name:String=dialog.name_field.text
				dialog.name_field.hide()
				app.session.enter_campaign(true,galaxy.slot,player_name)
			elif page=="delete_campaign":
				if app.session.erase_campaign(galaxy.slot): open("campaign")
				else:
					dialog.error="Не удалось удалить файл"
					dialog.queue_redraw()
					app.audio.button_sound(false)
					return
			elif page=="restart": app.session.restart()
			else: app.quit_game()
		"reset": app.reset_preferences()
		_: settings.change(app,key,1)
	app.audio.button_sound()

# CD 0x32BC6..0x32D35. F10 commits exactly three keys or restores the default.
func credits_key(code:int):
	if code==KEY_F10:
		app.choose_flagship(CODES.find(" ".join(sequence)+" F10")+1)
		sequence.clear()
		refresh()
	elif sequence.size()<10:
		sequence.append("F%d"%(code-KEY_F1+1))

func dismisses(e:InputEventKey) -> bool:
	return e.is_action("ui_accept") or e.is_action("ui_cancel")

func handle(e:InputEvent):
	if page=="defeat":
		defeat.handle(e)
		return
	if page=="movie":
		if e is InputEventKey and e.pressed and not e.echo and dismisses(e):
			app.session.advance_movie(e.is_action("ui_cancel"))
		elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			app.session.advance_movie()
		return
	if page=="winner":
		if (e is InputEventKey and e.pressed and not e.echo and dismisses(e)) or (e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT):
			back()
		return
	if page=="campaign":
		galaxy.handle(e)
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var list:=items()
		# Shift + Tab also matches Tab, so ask for it first.
		var back_tab:=e.is_action("ui_focus_prev",true)
		if e.is_action("ui_cancel"): back()
		elif e.is_action("ui_accept"): activate(current)
		elif back_tab or e.is_action("ui_up") or e.is_action("ui_down") or e.is_action("ui_focus_next"):
			var step:=-1 if back_tab or e.is_action("ui_up") else 1
			current=list[posmod(list.find(current)+step,list.size())]
		elif e.is_action("ui_left") or e.is_action("ui_right"):
			var right:=e.is_action("ui_right")
			if page=="settings" and settings.values.has(current): settings.change(app,current,1 if right else -1)
			elif page in ["exit","restart","new_campaign","delete_campaign"] or current in ["reset","back"] and page=="settings":
				current=list[-1] if right else list[-2]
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
