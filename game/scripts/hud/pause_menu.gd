@tool
extends "card_canvas.gd"

const HELP:=[
	"ЛКМ или рамка — выбор    ·    ПКМ — приказ",
	"1–4 — группы    ·    Shift + 1–4 — добавить",
	"Ctrl или Cmd + 1–4 — записать выделение",
	"Enter — флагман    ·    X — стоп",
	"WASD — камера    ·    Колесо — масштаб",
	"Пробел — следить    ·    M — звук    ·    Esc — пауза",
]
@export var defeated:=false:
	set(value):
		defeated=value
		queue_redraw()
var sector_id:=0
var buttons:Dictionary={}
var pointer:=Vector2(-1,-1)

func present(sim:Sim,mouse:Vector2):
	defeated=sim.finished
	sector_id=sim.sector_id
	pointer=mouse-global_position
	buttons.clear()
	buttons.restart=$Restart.get_global_rect()
	buttons["quit" if defeated else "resume"]=$Resume.get_global_rect()
	buttons.settings=$Settings.get_global_rect()
	buttons.home=$Home.get_global_rect()
	show()
	queue_redraw()

func draw_button(control:Control,title:String,primary:=false):
	var box:=control.get_rect()
	var hot:=box.has_point(pointer)
	if primary: panel(box,Hud.CYAN.lightened(.2) if hot else Hud.CYAN)
	else: panel(box,Hud.PANEL,Hud.CYAN if hot else Hud.LINE)
	center(title,box,17,Hud.BG if primary else Hud.WHITE,true)

func _draw():
	if not is_node_ready(): return
	draw_rect(Rect2(Vector2.ZERO,size),Color("030918ce"))
	panel($Panel.get_rect(),Hud.BG)
	var header:="STAR COMMAND     /     СЕКТОР %d"%sector_id if sector_id else "STAR COMMAND     /     BASIC"
	text(header,$Heading.position+Vector2(0,17),15,Hud.CYAN,true)
	text("Флагман потерян" if defeated else "Пауза",$Title.position+Vector2(0,34),34,Hud.WHITE,true)
	var rows:=["Материнский корабль уничтожен."] if defeated else HELP
	for i in rows.size(): text(rows[i],$Controls.position+Vector2(0,17+31*i),17,Hud.DIM)
	draw_button($Restart,"К началу сектора" if sector_id else "Начать заново")
	draw_button($Resume,"Выйти" if defeated else "Продолжить",true)
	draw_button($Settings,"Настройки")
	draw_button($Home,"Главное меню")
