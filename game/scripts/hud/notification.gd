@tool
extends "card_canvas.gd"

var message:=""
var remaining:=0.0
var caption:="Сектор 32   ·   ПКМ по радару — галактика"
var color:=Hud.AMBER

func notify_player(value:String,duration:=3.0):
	message=value
	remaining=duration

func present(hover,blocked:bool):
	visible=not blocked and (remaining>0 or hover!=null)
	if not visible: return
	caption=message if remaining>0 else str(hover.title)
	color=Hud.AMBER if remaining>0 else Hud.WHITE
	var half:=ThemeDB.fallback_font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x*.5+18
	offset_left=-half
	offset_right=half
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	panel(Rect2(Vector2.ZERO,size),Color("08131ff5"))
	center(caption,$Caption.get_rect(),16,color)
