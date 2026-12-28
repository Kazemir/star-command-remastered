@tool
extends "card_canvas.gd"

@onready var actions:={"0":$Flagship,"2":$Stop,"3":$Hint,"4":$Follow}
@onready var groups:=[$Group1,$Group2,$Group3,$Group4]
var buttons:Dictionary={}
var sim:Sim
var pointer:=Vector2(-1,-1)
var hovered_group:=-1

func present(model:Sim,mouse:Vector2):
	sim=model
	pointer=mouse-global_position
	for key in actions:
		buttons[key]=actions[key].get_global_rect()
	hovered_group=-1
	for slot in groups.size():
		var box:Rect2=groups[slot].get_global_rect()
		buttons["group%d"%slot]=box
		if box.has_point(mouse): hovered_group=slot
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	for key in actions:
		var area:Rect2=actions[key].get_rect()
		var active:bool=key=="0" and sim!=null and sim.selected==[sim.mother]
		var hover:=area.has_point(pointer)
		var col:=Hud.CYAN if active or hover else Hud.DIM
		panel(area,Color("143238") if active else Hud.PANEL,col if hover else Hud.LINE)
		var title:String="F   Задание" if key=="3" and sim and sim.sector_id else Hud.COMMANDS[key]
		center(title,area,14,col,true)
	for slot in groups.size():
		var ships:Array=sim.control_groups[slot] if sim else []
		var rect:Rect2=groups[slot].get_rect()
		var active:bool=not ships.is_empty() and sim.selected==ships
		var hover:=slot==hovered_group
		panel(rect,Color("143238") if active else Hud.PANEL,Hud.CYAN if active or hover else Hud.LINE)
		center(str(slot+1),Rect2(rect.position,Vector2(22,rect.size.y)),14,Hud.CYAN,true)
		var count:="+" if ships.is_empty() else str(ships.size())
		center(count,Rect2(rect.position+Vector2(21,0),rect.size-Vector2(22,0)),12 if count.length()>3 else 14,Hud.DIM if ships.is_empty() else Hud.WHITE)
		if hover:
			var tip:Rect2=$GroupTip.get_rect()
			panel(tip,Hud.BG)
			var hint:="ЛКМ — выбрать   ·   Shift — добавить   ·   Ctrl / Cmd — заменить"
			if ships.is_empty(): hint="ЛКМ — записать выделение   ·   Ctrl / Cmd + %d"%(slot+1)
			center(hint,tip,14,Hud.WHITE)
