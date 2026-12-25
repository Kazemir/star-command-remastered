@tool
extends "menu_canvas.gd"

@onready var name_field:LineEdit=$Commander
var deleting:=false
var replacing:=false
var summary:="Слот 1"
var error:=""

func _ready():
	super()
	for control in get_children():
		control.item_rect_changed.connect(queue_redraw)

func present(profile,index:int,remove:bool):
	deleting=remove
	replacing=not profile.checkpoint.is_empty()
	error=""
	summary="Слот %d"%(index+1)
	if replacing: summary+="   ·   %s   ·   Сектор %d"%[profile.commander,profile.current]
	name_field.visible=not deleting
	if not deleting:
		name_field.text=profile.commander if replacing else ""
		name_field.grab_focus()
		name_field.select_all()
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	buttons.clear()
	var panel:Rect2=$Panel.get_rect()
	var p:=panel.position
	var title:="Удалить кампанию?" if deleting else "Имя командира"
	draw_rect(panel,INK)
	draw_rect(panel,LINE,false)
	label(title,p+Vector2(32,58),30,PALE,true)
	label(summary,p+Vector2(32,100),19,GOLD)
	if deleting:
		label(error if error else "Весь прогресс в этом слоте будет удалён.",p+Vector2(32,163),19,PALE)
	else:
		label("Прежнее сохранение будет заменено." if replacing else "Автосохранение при переходе между секторами.",p+Vector2(32,195),17,MUTED)
	action_button("cancel",$Cancel.get_rect(),"Отмена    Esc")
	var accept:="Заменить" if replacing else "Начать"
	action_button("confirm",$Confirm.get_rect(),"Удалить" if deleting else accept+"    Enter")
