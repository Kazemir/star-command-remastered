@tool
extends "menu_canvas.gd"

@export var artwork:Texture2D
var commander:="Командир"
var stats:=PackedInt32Array([0,0,0,0,0])
var secret:=""
var write_failed:=false

func _ready():
	super()
	current="continue"
	$Footer.item_rect_changed.connect(queue_redraw)
	$Artwork.item_rect_changed.connect(queue_redraw)

func prepare(profile,tip:String):
	commander=profile.commander
	stats=profile.checkpoint.victory
	secret=tip
	write_failed=profile.write_failed
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	var area:Rect2=$Artwork.get_rect()
	var k:=minf(area.size.y/480.0,area.size.x/640.0)
	var p:=(area.get_center()-Vector2(320,240)*k).round()
	# Keep the fractional scale of WIN2 and its statistics on the same origin.
	draw_texture_rect(artwork,Rect2(p,Vector2(640,480)*k),false)
	centered(commander,Rect2(p+Vector2(86,231)*k,Vector2(112,14)*k),roundi(10*k),PALE)
	for i in 5:
		var value:="%03d"%stats[i]
		var x:float=[260,336,412,487,562][i]
		centered(value,Rect2(p+Vector2(x-16,231)*k,Vector2(32,14)*k),roundi(minf(10,48.0/value.length())*k),PALE)
	centered("Секретный флагман   ·   Экран авторов   ·   "+secret,Rect2(p+Vector2(0,389)*k,Vector2(640,29)*k),roundi(11*k),GOLD)
	var foot:Rect2=$Footer.get_rect()
	var hint:="Кампания завершена" if not write_failed else "Не удалось сохранить результат"
	label(hint,Vector2(p.x,foot.end.y-32),20,PALE,true)
	action_button("continue",Rect2(p.x+640*k-300,foot.position.y+10,300,46),"В главное меню    Enter")
