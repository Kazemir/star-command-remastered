@tool
extends "menu_canvas.gd"

@onready var keys:=row_keys($Actions)

var resume_training:=false
var muted:=true

func _ready():
	super()
	if OS.has_feature("web"):
		# A page cannot close itself. Quitting would leave a frozen picture.
		$Actions/Exit.free()
		keys.erase("exit")
	current=keys[0]
	$Audio.item_rect_changed.connect(queue_redraw)
	resized.connect(layout_actions)
	layout_actions()

func layout_actions():
	$Actions.position.x=maxf(54,size.x*.071)
	$Actions.size.x=clampf(size.x*.274,350,460)
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	buttons.clear()
	var x:float=$Actions.position.x
	var top:float=$Actions.position.y
	var edge:float=x+$Actions.size.x
	# Small gold instrument marks echo the bevels on the DOS title screen.
	draw_line(Vector2(x,top),Vector2(edge,top),Color("785539"),1)
	draw_rect(Rect2(x,top-2,52,5),GOLD)
	for i in 5: draw_rect(Rect2(edge-i*8-3,top-5,3,10),GOLD.darkened(.13*i))
	label("ГЛАВНОЕ МЕНЮ",Vector2(x,top+47),22,GOLD,true)
	for row in $Actions.get_children():
		var key:String=row.name.to_lower()
		var r:Rect2=row.get_rect()
		r.position+=$Actions.position
		buttons[key]=r
		var hot:=key==current
		var c:=r.get_center()
		var points:=PackedVector2Array([r.position,Vector2(r.end.x-14,r.position.y),Vector2(r.end.x,r.position.y+14),r.end,Vector2(r.position.x+14,r.end.y),Vector2(r.position.x,r.end.y-14),r.position])
		draw_colored_polygon(points,GOLD if hot else Color("0d1726ed"))
		draw_polyline(points,PALE if hot else LINE,1.3,true)
		var title:String=LABELS[key]
		if key=="play" and resume_training: title="Продолжить обучение"
		label(title,Vector2(r.position.x+29,c.y+8),24,INK if hot else PALE,true)
		var arrow:=Vector2(r.end.x-32,c.y)
		draw_polyline(PackedVector2Array([arrow+Vector2(-6,-7),arrow+Vector2(1,0),arrow+Vector2(-6,7)]),INK if hot else MUTED,2,true)
	label("Стрелки   Выбор       Enter   Открыть",Vector2(x,size.y-52),16,MUTED)
	var audio:="Звук выключен" if muted else "Звук включён"
	buttons["audio"]=$Audio.get_rect()
	label("M    "+audio,buttons.audio.position+Vector2(-55,28),16,GOLD if current=="audio" else MUTED,false,250,HORIZONTAL_ALIGNMENT_RIGHT)
