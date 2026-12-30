@tool
extends "menu_canvas.gd"

signal back_requested
signal dialog_requested(page:String)
signal launch_requested(index:int)
signal feedback(success:bool)

# Empty profiles let the editor preview the layout without reading user saves.
const EMPTY:={"current":32,"checkpoint":{},"live":null,"unreadable":false}
var profiles:Array=[EMPTY,EMPTY,EMPTY,EMPTY]
var from_pause:=false
@onready var slots:=[$Slot0,$Slot1,$Slot2,$Slot3]

const MAP:=preload("res://assets/textures/CAMPMAP.png")
const LOCK:=Color("ff856f")
const ROUTE:=Color("84cce6")
const STEPS:={"ui_up":-10,"ui_down":10,"ui_left":-1,"ui_right":1}
var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))
var slot:=0
var selected:=32
var hovered:=-1
var cells:Dictionary={}
var preview:Texture2D=load("res://assets/textures/HYPER32.png")

func _ready():
	super()
	for control in get_children():
		control.item_rect_changed.connect(queue_redraw)

func present(saves:Array,index:int,paused:bool,play_sound:bool):
	profiles=saves
	slot=index
	from_pause=paused
	hovered=-1
	current="launch"
	select(profiles[slot].current,play_sound)
	queue_redraw()

func select(id:int,play_sound:=true):
	if selected==id: return
	selected=id
	preview=load("res://assets/textures/HYPER%d.png"%id)
	if play_sound: feedback.emit(true)
	queue_redraw()

func choose_slot(index:int,remove:=false):
	if from_pause: return
	slot=index
	var profile=profiles[slot]
	select(profile.current)
	queue_redraw()
	if remove and (profile.unreadable or not profile.checkpoint.is_empty()):
		dialog_requested.emit("delete_campaign")

func launch():
	var profile=profiles[slot]
	if profile.unreadable: feedback.emit(false)
	elif profile.checkpoint.is_empty(): dialog_requested.emit("new_campaign")
	else: launch_requested.emit(slot)

func handle(e:InputEvent):
	if e is InputEventKey and e.pressed and not e.echo:
		hovered=-1
		current=""
		if e.is_action("ui_accept"):
			launch()
			return
		if e.keycode>=KEY_1 and e.keycode<=KEY_4:
			choose_slot(e.keycode-KEY_1)
		elif e.is_action("ui_cancel"):
			back_requested.emit()
		elif e.is_action("ui_home"): select(32)
		for action in STEPS:
			var dest:int=selected+STEPS[action]
			if e.is_action(action) and str(dest) in data[str(selected)].exits:
				select(dest)
				break
		queue_redraw()
	if not e is InputEventMouse: return
	var click:bool=e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT
	current=""
	for key in buttons:
		if buttons[key].has_point(e.position): current=key
	hovered=-1
	for id in cells:
		if cells[id].has_point(e.position):
			hovered=id
			break
	queue_redraw()
	if not click: return
	if current.begins_with("slot"):
		choose_slot(int(current.trim_prefix("slot")),e.ctrl_pressed or e.meta_pressed)
		return
	match current:
		"back": back_requested.emit()
		"launch": launch()
		"fresh": dialog_requested.emit("new_campaign")
		_:
			if hovered!=-1: select(hovered)

func _draw():
	if not is_node_ready(): return
	buttons.clear()
	var area:Rect2=$Map.get_rect()
	var p:=area.position
	var campaign=profiles[slot]
	var saved:bool=not campaign.checkpoint.is_empty()
	var completed:Array=campaign.live.completed if campaign.live else campaign.checkpoint.get("completed",[])
	var visited:Array=campaign.checkpoint.visited if saved else []
	label("КАМПАНИЯ",p+Vector2(0,-74),16,GOLD,true)
	label("Карта галактики",p+Vector2(0,-29),36,PALE,true)
	if not from_pause:
		for i in slots.size():
			var profile=profiles[i]
			var key:="slot%d"%i
			var box:Rect2=slots[i].get_rect()
			buttons[key]=box
			var hot:bool=current==key
			draw_rect(box,Color("263344") if hot or slot==i else INK)
			draw_rect(box,GOLD if slot==i else (PALE if hot else LINE),false,2)
			var subtitle:="Пусто"
			if profile.unreadable: subtitle="Ошибка чтения"
			elif not profile.checkpoint.is_empty():
				subtitle="Победа" if profile.checkpoint.has("victory") else "Сектор %d"%profile.current
			var name_text:String=profile.commander if not profile.checkpoint.is_empty() else "Новая кампания"
			if profile.unreadable: name_text="Недоступно"
			label("%d   ·   %s"%[i+1,subtitle],box.position+Vector2(12,23),15,GOLD if slot==i else MUTED,true)
			label(name_text,box.position+Vector2(12,48),17,PALE,false,166)
		label("1–4   Выбор слота      Ctrl или Cmd + ЛКМ   Удалить",p+Vector2(342,-9),15,MUTED)
	action_button("back",$Back.get_rect(),"Назад    Esc")
	draw_texture_rect(MAP,area,false,Color(.8,.8,.85))
	draw_rect(area,Color("08112655"))
	draw_rect(area,LINE,false)
	# CD 0x1A2B4: 10x10 grid of 12x9 cells. Only draw actual edge gates.
	cells.clear()
	for key in data:
		var id:=int(key)
		var grid:=Vector2(id%10,floori(id/10.0))
		cells[id]=Rect2(p+(grid+Vector2(.5,.5))*area.size/10-Vector2(29,28.5),Vector2(58,57))
	for id in cells:
		for key in data[str(id)].exits:
			var other:=int(key)
			if id>other: continue
			var a:Vector2=cells[id].get_center()
			var b:Vector2=cells[other].get_center()
			var locked:bool=data[str(id)].exits[key] or data[key].exits[str(id)]
			if locked and (id in completed or other in completed): locked=false
			var color:Color=GOLD if selected in [id,other] else ROUTE
			draw_line(a,b,Color("030916"),6)
			draw_line(a,b,LOCK if locked else color,3)
			if locked: draw_lock((a+b)*.5)
	for id in cells:
		var c:Vector2=cells[id].get_center()
		var active:bool=id==selected
		var tint:Color=GOLD if active else (PALE if id==hovered else ROUTE)
		if id in visited: tint=Color("69e5ae") if not active else tint
		if id in completed:
			draw_circle(c+Vector2(16,-16),9,INK)
			draw_polyline(PackedVector2Array([c+Vector2(11,-16),c+Vector2(15,-12),c+Vector2(21,-20)]),Color("69e5ae"),2,true)
		if id==campaign.current:
			draw_colored_polygon(PackedVector2Array([c+Vector2(-6,-32),c+Vector2(6,-32),c+Vector2(0,-25)]),GOLD)
		draw_circle(c,22,INK)
		draw_circle(c,20,tint if active else Color("102138"))
		draw_arc(c,20,0,TAU,48,tint,2,true)
		if active or id==hovered: draw_arc(c,25,0,TAU,48,tint,1.5,true)
		centered(str(id),cells[id],18,INK if active else PALE)
	var foot:=p+Vector2(26,area.size.y-34)
	draw_line(foot,foot+Vector2(32,0),ROUTE,3)
	label("Гиперпереход",foot+Vector2(44,6),17,PALE)
	draw_lock(foot+Vector2(236,0))
	label("Гиперзамок",foot+Vector2(256,6),17,PALE)
	if saved:
		draw_circle(foot+Vector2(430,0),6,Color("69e5ae"))
		label("Посещено   %d / 31"%visited.size(),foot+Vector2(446,6),17,PALE)
	else: label("31 сектор",foot+Vector2(694,6),17,MUTED)
	details($Details.get_rect(),selected in completed)
	label("Стрелки    Переходы       ЛКМ    Обзор сектора       Enter    Играть",p+Vector2(0,690),18,MUTED)
	var title:="Начать кампанию" if not saved else "Продолжить"
	if campaign.unreadable: title="Ошибка чтения"
	elif campaign.checkpoint.has("victory"): title="Итоги"
	elif campaign.live and campaign.live.finished: title="Повторить"
	if saved and not from_pause:
		action_button("fresh",$Fresh.get_rect(),"Заново")
	if current=="": current="launch"
	action_button("launch",$Launch.get_rect(),title+"   ·   %d"%campaign.current)

func draw_lock(p:Vector2):
	draw_circle(p,11,INK)
	draw_arc(p+Vector2(0,-2),4,PI,TAU,16,LOCK,2,true)
	draw_rect(Rect2(p-Vector2(6,2),Vector2(12,9)),LOCK)

func details(panel:Rect2,done:bool):
	var p:=panel.position
	var sector:Dictionary=data[str(selected)]
	draw_rect(panel,Color("0a1322f5"))
	draw_rect(panel,LINE,false)
	draw_rect(Rect2(p,Vector2(80,4)),GOLD)
	label("СЕКТОР  %d"%selected,p+Vector2(24,41),17,GOLD,true)
	label(sector.title,p+Vector2(24,80),26,PALE,true)
	# Use the briefing window only, without the DOS save confirmation.
	draw_texture_rect_region(preview,Rect2(p+Vector2(6,105),Vector2(468,261)),Rect2(51,14,260,145))
	for i in 2:
		var pos:=p+Vector2(24,405+108*i)
		label("ЦЕЛЬ" if i==0 else ("ПОЛУЧЕНО" if done else "РЕЗУЛЬТАТ"),pos,16,Color("69e5ae") if done and i==1 else GOLD,true)
		draw_multiline_string(font,pos+Vector2(0,32),sector.goal if i==0 else sector.reward,HORIZONTAL_ALIGNMENT_LEFT,432,19,-1,PALE)
