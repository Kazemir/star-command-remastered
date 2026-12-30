@tool
extends Control

const Hud=preload("../hud.gd")
const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
var bold:=FontVariation.new()

func _ready():
	bold.base_font=ThemeDB.fallback_font
	bold.variation_embolden=.65
	for control in get_children():
		control.item_rect_changed.connect(queue_redraw)

func text(value:String,point:Vector2,px:int,color:Color,heavy:=false,width:float=-1,align:=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(bold if heavy else ThemeDB.fallback_font,point,value,align,width,px,color)

func bullets(lines:Array,point:Vector2,px:int,spacing:int):
	for line in lines:
		draw_circle(point+Vector2(4,-px*.34),2.6,Hud.AMBER)
		text(line,point+Vector2(15,0),px,Hud.WHITE)
		point.y+=spacing

func panel(box:Rect2,fill:Color,edge:=Hud.LINE):
	draw_rect(box,fill)
	draw_rect(box,edge,false,1)

func center(value:String,box:Rect2,px:int,color:Color,heavy:=false):
	text(value,box.position+Vector2(0,box.size.y*.5+px*.34),px,color,heavy,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)
