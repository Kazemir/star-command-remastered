@tool
extends Control

const GOLD:=Color("ffd48a")
const PALE:=Color("fff1d7")
const MUTED:=Color("a7b3c5")
const INK:=Color("080e19")
const LINE:=Color("394151")
const LABELS:={
	"play":"Обучение","campaign":"Кампания","settings":"Настройки","credits":"Авторы","exit":"Выход",
	"sound":"Звук","music":"Музыка","effects":"Эффекты","voices":"Голоса","speed":"Скорость игры",
	"camera":"Скорость камеры","fullscreen":"На весь экран","reset":"Сбросить","back":"Назад",
	"cancel":"Отмена","confirm":"Выйти",
}

var buttons:Dictionary={}
var current:=""
var font:Font
var bold:=FontVariation.new()

func _ready():
	font=ThemeDB.fallback_font
	bold.base_font=font
	bold.variation_embolden=.65

# Scene order defines keyboard navigation. Rect changes also update the editor preview.
func row_keys(group:Control) -> Array[String]:
	var keys:Array[String]=[]
	group.item_rect_changed.connect(queue_redraw)
	for row in group.get_children():
		row.item_rect_changed.connect(queue_redraw)
		keys.append(row.name.to_lower())
	return keys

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
