@tool
extends "menu_canvas.gd"

const Main=preload("../main.gd")

@onready var keys:=row_keys($Panel)
const SHORTCUTS:={"sound":"M","effects":"F9","music":"F10","speed":"F5","fullscreen":"F11"}
const SPEEDS:=["Медленно","Обычно","Быстро"]

var values:Dictionary=preload("../preferences.gd").DEFAULTS.duplicate()
var save_error:=false
var tracks:Dictionary={}
var drag:=""

func _draw():
	if not is_node_ready(): return
	buttons.clear()
	tracks.clear()
	var panel:Rect2=$Panel.get_rect()
	var p:=panel.position
	draw_rect(panel,Color("080f1bf9"))
	draw_rect(panel,LINE,false,1)
	draw_rect(Rect2(p,Vector2(112,4)),GOLD)
	label("Настройки",p+Vector2(36,61),33,PALE,true)
	for row in $Panel.get_children():
		var key:String=row.name.to_lower()
		var r:Rect2=row.get_rect()
		r.position+=p
		if key in ["reset","back"]:
			action_button(key,r,LABELS.reset if key=="reset" else "Назад    Esc")
			continue
		var y:=r.get_center().y
		var x:=r.position.x
		buttons[key]=r
		if key==current:
			draw_rect(r,Color("202836"))
			draw_rect(Rect2(x,r.position.y,3,r.size.y),GOLD)
		label(LABELS[key],Vector2(x+16,y+7),20,PALE,true)
		if key in SHORTCUTS: label(SHORTCUTS[key],Vector2(x+222,y+6),16,MUTED)
		var track:=Rect2(x+289,y-20,r.size.x-304,40)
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
			track.size.x-=88
			tracks[key]=track
			var start:=Vector2(track.position.x,y)
			var end:=start+Vector2(track.size.x,0)
			var thumb:=start.lerp(end,k)
			draw_line(start,end,LINE,6)
			draw_line(start,thumb,GOLD,6)
			draw_rect(Rect2(thumb-Vector2(4,11),Vector2(8,22)),PALE)
			label("%d%%"%percent,Vector2(end.x+14,y+6),18,PALE,true,68,HORIZONTAL_ALIGNMENT_RIGHT)
	var hint:="Изменения сохраняются автоматически" if values.sound else "Звук выключен. Нажми M, чтобы включить."
	if save_error: hint="Не удалось записать настройки на диск."
	label(hint,p+Vector2(40,567),16,MUTED)

func change(app:Main,key:String,direction:int):
	var value=app.prefs.values[key]
	match key:
		"speed": value=posmod(int(value)+direction,3)
		"fullscreen","sound": value=not value
		"camera": value=clampi(value+10*direction,50,200)
		_: value=clampi(value+5*direction,0,100)
	app.set_preference(key,value)

func slide(app:Main,x:float):
	var track:Rect2=tracks[drag]
	var k:=clampf((x-track.position.x)/track.size.x,0,1)
	app.set_preference(drag,roundi(50+k*150) if drag=="camera" else roundi(k*100),false)

func press(app:Main,key:String,point:Vector2):
	if not tracks.has(key):
		return false
	var track:Rect2=tracks[key]
	if key in ["sound","fullscreen","speed"]:
		if not track.has_point(point): return false
		var k:float=(point.x-track.position.x)/track.size.x
		app.set_preference(key,floori(k*3) if key=="speed" else k>=.5)
		app.audio.button_sound()
	elif track.has_point(point):
		drag=key
		slide(app,point.x)
	return true

func finish_drag(app:Main):
	if drag:
		app.prefs.save()
		drag=""
		queue_redraw()

func handle_drag(app:Main,e:InputEventMouse):
	if e is InputEventMouseMotion: slide(app,e.position.x)
	if e is InputEventMouseButton and not e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
		finish_drag(app)
		app.audio.button_sound()
