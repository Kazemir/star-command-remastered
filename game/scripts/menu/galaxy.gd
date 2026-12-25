extends RefCounted

const MAP:=preload("res://assets/textures/CAMPMAP.png")
const LOCK:=Color("ff856f")
const ROUTE:=Color("84cce6")
const STEPS:={KEY_UP:-10,KEY_DOWN:10,KEY_LEFT:-1,KEY_RIGHT:1}
var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))
var slot:=0
var selected:=32
var hovered:=-1
var cells:Dictionary={}
var preview:Texture2D=load("res://assets/textures/HYPER32.png")

func select(menu,id:int,feedback:=true):
	if selected==id: return
	selected=id
	preview=load("res://assets/textures/HYPER%d.png"%id)
	if feedback: menu.app.button_sound()
	menu.queue_redraw()

func choose_slot(menu,index:int,remove:=false):
	if menu.from_pause: return
	slot=index
	var profile=menu.app.profiles[slot]
	select(menu,profile.current)
	menu.queue_redraw()
	if remove and (profile.unreadable or not profile.checkpoint.is_empty()):
		menu.open("delete_campaign")

func launch(menu):
	var profile=menu.app.profiles[slot]
	if profile.unreadable: menu.app.button_sound(false)
	elif profile.checkpoint.is_empty(): menu.open("new_campaign")
	else: menu.app.enter_campaign(false,slot)

func handle(menu,e:InputEvent):
	if e is InputEventKey and e.pressed and not e.echo:
		hovered=-1
		menu.current=""
		if e.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
			launch(menu)
			return
		if e.keycode>=KEY_1 and e.keycode<=KEY_4:
			choose_slot(menu,e.keycode-KEY_1)
		elif e.keycode==KEY_ESCAPE:
			menu.back()
		elif e.keycode in STEPS:
			var dest:int=selected+STEPS[e.keycode]
			if str(dest) in data[str(selected)].exits: select(menu,dest)
		elif e.keycode==KEY_HOME: select(menu,32)
		menu.queue_redraw()
	if not e is InputEventMouse: return
	var click:bool=e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT
	menu.current=""
	for key in menu.buttons:
		if menu.buttons[key].has_point(e.position): menu.current=key
	hovered=-1
	for id in cells:
		if cells[id].has_point(e.position):
			hovered=id
			break
	menu.queue_redraw()
	if not click: return
	if menu.current.begins_with("slot"):
		choose_slot(menu,int(menu.current.trim_prefix("slot")),e.ctrl_pressed or e.meta_pressed)
		return
	match menu.current:
		"back": menu.back()
		"launch": launch(menu)
		"fresh": menu.open("new_campaign")
		_:
			if hovered!=-1: select(menu,hovered)

func render(menu,size:Vector2):
	var p:=(size-Vector2(1344,630))*.5
	var campaign=menu.app.profiles[slot]
	var saved:bool=not campaign.checkpoint.is_empty()
	var completed:Array=campaign.live.completed if campaign.live else campaign.checkpoint.get("completed",[])
	var visited:Array=campaign.checkpoint.visited if saved else []
	menu.label("КАМПАНИЯ",p+Vector2(0,-74),16,menu.GOLD,true)
	menu.label("Карта галактики",p+Vector2(0,-29),36,menu.PALE,true)
	if not menu.from_pause:
		for i in menu.app.profiles.size():
			var profile=menu.app.profiles[i]
			var key:="slot%d"%i
			var box:=Rect2(p+Vector2(342+200*i,-95),Vector2(190,64))
			menu.buttons[key]=box
			var hot:bool=menu.current==key
			menu.draw_rect(box,Color("263344") if hot or slot==i else menu.INK)
			menu.draw_rect(box,menu.GOLD if slot==i else (menu.PALE if hot else menu.LINE),false,2)
			var subtitle:="Пусто"
			if profile.unreadable: subtitle="Ошибка чтения"
			elif not profile.checkpoint.is_empty():
				subtitle="Победа" if profile.checkpoint.has("victory") else "Сектор %d"%profile.current
			var name_text:String=profile.commander if not profile.checkpoint.is_empty() else "Новая кампания"
			if profile.unreadable: name_text="Недоступно"
			menu.label("%d   ·   %s"%[i+1,subtitle],box.position+Vector2(12,23),15,menu.GOLD if slot==i else menu.MUTED,true)
			menu.label(name_text,box.position+Vector2(12,48),17,menu.PALE,false,166)
		menu.label("1–4   Выбор слота      Ctrl или ⌘ + ЛКМ   Удалить",p+Vector2(342,-9),15,menu.MUTED)
	menu.action_button("back",Rect2(p+Vector2(1152,-82),Vector2(192,48)),"Назад    Esc")
	var area:=Rect2(p,Vector2(840,630))
	menu.draw_texture_rect(MAP,area,false,Color(.8,.8,.85))
	menu.draw_rect(area,Color("08112655"))
	menu.draw_rect(area,menu.LINE,false)
	# CD 0x1A2B4: 10x10 grid of 12x9 cells. Only draw actual edge gates.
	cells.clear()
	for key in data:
		var id:=int(key)
		var grid:=Vector2(id%10,floori(id/10.0))
		cells[id]=Rect2(p+grid*Vector2(84,63)+Vector2(13,3),Vector2(58,57))
	for id in cells:
		for key in data[str(id)].exits:
			var other:=int(key)
			if id>other: continue
			var a:Vector2=cells[id].get_center()
			var b:Vector2=cells[other].get_center()
			var locked:bool=data[str(id)].exits[key] or data[key].exits[str(id)]
			if locked and (id in completed or other in completed): locked=false
			var color:Color=menu.GOLD if selected in [id,other] else ROUTE
			menu.draw_line(a,b,Color("030916"),6)
			menu.draw_line(a,b,LOCK if locked else color,3)
			if locked: draw_lock(menu,(a+b)*.5)
	for id in cells:
		var c:Vector2=cells[id].get_center()
		var active:bool=id==selected
		var tint:Color=menu.GOLD if active else (menu.PALE if id==hovered else ROUTE)
		if id in visited: tint=Color("69e5ae") if not active else tint
		if id in completed:
			menu.draw_circle(c+Vector2(16,-16),9,menu.INK)
			menu.draw_polyline(PackedVector2Array([c+Vector2(11,-16),c+Vector2(15,-12),c+Vector2(21,-20)]),Color("69e5ae"),2,true)
		if id==campaign.current:
			menu.draw_colored_polygon(PackedVector2Array([c+Vector2(-6,-32),c+Vector2(6,-32),c+Vector2(0,-25)]),menu.GOLD)
		menu.draw_circle(c,22,menu.INK)
		menu.draw_circle(c,20,tint if active else Color("102138"))
		menu.draw_arc(c,20,0,TAU,48,tint,2,true)
		if active or id==hovered: menu.draw_arc(c,25,0,TAU,48,tint,1.5,true)
		menu.centered(str(id),cells[id],18,menu.INK if active else menu.PALE)
	var foot:=p+Vector2(26,596)
	menu.draw_line(foot,foot+Vector2(32,0),ROUTE,3)
	menu.label("Гиперпереход",foot+Vector2(44,6),17,menu.PALE)
	draw_lock(menu,foot+Vector2(236,0))
	menu.label("Гиперзамок",foot+Vector2(256,6),17,menu.PALE)
	if saved:
		menu.draw_circle(foot+Vector2(430,0),6,Color("69e5ae"))
		menu.label("Посещено   %d / 31"%visited.size(),foot+Vector2(446,6),17,menu.PALE)
	else: menu.label("31 сектор",foot+Vector2(694,6),17,menu.MUTED)
	details(menu,p+Vector2(864,0),selected in completed)
	menu.label("← ↑ ↓ →    Переходы       ЛКМ    Обзор сектора       Enter    Играть",p+Vector2(0,690),18,menu.MUTED)
	var title:="Начать кампанию" if not saved else "Продолжить"
	if campaign.unreadable: title="Ошибка чтения"
	elif campaign.checkpoint.has("victory"): title="Итоги"
	elif campaign.live and campaign.live.finished: title="Повторить"
	if saved and not menu.from_pause:
		menu.action_button("fresh",Rect2(p+Vector2(864,658),Vector2(158,52)),"Заново")
	if menu.current=="": menu.current="launch"
	menu.action_button("launch",Rect2(p+Vector2(1036,658),Vector2(308,52)),title+"   ·   %d"%campaign.current)

func draw_lock(menu,p:Vector2):
	menu.draw_circle(p,11,menu.INK)
	menu.draw_arc(p+Vector2(0,-2),4,PI,TAU,16,LOCK,2,true)
	menu.draw_rect(Rect2(p-Vector2(6,2),Vector2(12,9)),LOCK)

func details(menu,p:Vector2,done:bool):
	var sector:Dictionary=data[str(selected)]
	menu.draw_rect(Rect2(p,Vector2(480,630)),Color("0a1322f5"))
	menu.draw_rect(Rect2(p,Vector2(480,630)),menu.LINE,false)
	menu.draw_rect(Rect2(p,Vector2(80,4)),menu.GOLD)
	menu.label("СЕКТОР  %d"%selected,p+Vector2(24,41),17,menu.GOLD,true)
	menu.label(sector.title,p+Vector2(24,80),26,menu.PALE,true)
	# Use the briefing window only, without the DOS save confirmation.
	menu.draw_texture_rect_region(preview,Rect2(p+Vector2(6,105),Vector2(468,261)),Rect2(51,14,260,145))
	for i in 2:
		var pos:=p+Vector2(24,405+108*i)
		menu.label("ЦЕЛЬ" if i==0 else ("ПОЛУЧЕНО" if done else "РЕЗУЛЬТАТ"),pos,16,Color("69e5ae") if done and i==1 else menu.GOLD,true)
		menu.draw_multiline_string(menu.font,pos+Vector2(0,32),sector.goal if i==0 else sector.reward,HORIZONTAL_ALIGNMENT_LEFT,432,19,-1,menu.PALE)
