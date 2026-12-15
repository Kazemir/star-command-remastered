extends Node2D
const Sim = preload("mission.gd")
const BG := Color("08131f")
const PANEL := Color("101f30")
const LINE := Color("2a4256")
const WHITE := Color("f1f7fc")
const DIM := Color("98afc4")
const CYAN := Color("65f2da")
const AMBER := Color("ffc071")
const SKY := Color("76d5ff")
const TOP := 60
const BASE := 166
const ACTIONS := ["Флагман","Разведчики","Стоп","Подсказки","Действие"]
const KEYS := ["1","2","X","F","E"]
var app
var sim: Sim
var regular: Font
var bold: FontVariation
var buttons := {}
var mini := Rect2()
var msg := ""
var left := 0.0
var hint_index:=-1
var card := Rect2()
var clock := 0.0
var mouse := Vector2.ZERO

func setup(parent):
	app=parent
	sim=app.sim
	regular=ThemeDB.fallback_font
	bold=FontVariation.new()
	bold.base_font=regular
	bold.variation_embolden=.65

func toast(s:String):
	msg=s
	left=3.0

func text(s:String,pos:Vector2,sz:int,c:Color=WHITE,heavy:=false,width:float=-1,align:=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(bold if heavy else regular,pos,s,align,width,sz,c)

func center(s:String,area:Rect2,sz:int,c:Color=WHITE,heavy:=false):
	text(s,Vector2(area.position.x,area.get_center().y+sz*.34),sz,c,heavy,area.size.x,HORIZONTAL_ALIGNMENT_CENTER)

func panel(r:Rect2,fill:Color,edge:Color=LINE):
	draw_rect(r,fill)
	draw_rect(r,edge,false,1)

func meter(p:Vector2,w:float,k:float,col:Color):
	draw_rect(Rect2(p,Vector2(w,5)),Color("243849"))
	draw_rect(Rect2(p,Vector2(w*clampf(k,0,1),5)),col)

func poly(points:Array, col:Color):
	draw_polyline(PackedVector2Array(points),col,2,true)

func chevron(p:Vector2,s:float,c:Color):
	var pts:=PackedVector2Array([p+Vector2(0,-s),p+Vector2(s*.82,s*.64),p+Vector2(0,s*.24),p+Vector2(-s*.82,s*.64)])
	draw_colored_polygon(pts,c)
	poly([p+Vector2(-s*.48,s*.85),p+Vector2(0,s*.59),p+Vector2(s*.48,s*.85)],c)

func icon(id:String,p:Vector2,c:Color):
	match id:
		"0": chevron(p,13,c)
		"1":
			chevron(p+Vector2(0,-6),7,c)
			chevron(p+Vector2(-10,6),7,c)
			chevron(p+Vector2(10,6),7,c)
		"2": draw_rect(Rect2(p-Vector2(9,9),Vector2(18,18)),c,false,2.4)
		"3":
			draw_arc(p,10,0,TAU,32,c,2,true)
			for i in 4:
				var v:=Vector2.RIGHT.rotated(i*PI/2)
				draw_line(p+v*7,p+v*15,c,2)
			draw_circle(p,2,c)
		"4":
			for i in 3: draw_arc(p,12-i*4,PI*.33*i,PI*.33*i+TAU*.79,21,c,2,true)
		"audio":
			draw_colored_polygon(PackedVector2Array([p+Vector2(-11,-4),p+Vector2(-6,-4),p+Vector2(0,-9),p+Vector2(0,9),p+Vector2(-6,4),p+Vector2(-11,4)]),c)
			if not app.muted:
				for i in 2: draw_arc(p,6+i*4,-.92,.92,12,c,1.8,true)
			else:
				draw_line(p+Vector2(4,4),p+Vector2(11,-4),c,2)
				draw_line(p+Vector2(4,-4),p+Vector2(11,4),c,2)
		"pause":
			for i in [-1,1]: draw_rect(Rect2(p+Vector2(i*4-2,-8),Vector2(4,16)),c)

func hint():
	card=Rect2()
	if hint_index<0: return
	var entry:Dictionary=sim.data.hints[hint_index]
	var lines:Array[String]=[""]
	for word in entry.text.split(" "):
		var line: String=(lines[-1]+" "+word).strip_edges()
		if regular.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x>330:
			lines.append(word)
		else: lines[-1]=line
	card=Rect2(22,TOP+22,366,80+21*lines.size())
	buttons["mission"]=card
	panel(card,Color("081725f5"),LINE)
	var p:=card.position+Vector2(18,30)
	text(entry.title,p,19,WHITE,true)
	for i in lines.size(): text(lines[i],p+Vector2(0,29+i*21),15,DIM)
	text("F — дальше     ·     ЛКМ — скрыть",p+Vector2(0,33+21*lines.size()),13,AMBER,true)

func topbar(w:float):
	draw_rect(Rect2(0,0,w,TOP),BG)
	draw_line(Vector2(0,TOP),Vector2(w,TOP),LINE,2)
	chevron(Vector2(39,30),17,CYAN)
	text("STAR COMMAND",Vector2(70,37),20,WHITE,true)
	draw_line(Vector2(256,17),Vector2(256,43),LINE,1)
	buttons["duel"]=Rect2(273,12,154,36)
	panel(buttons["duel"],PANEL,CYAN if buttons["duel"].has_point(mouse) else LINE)
	center("F2   Учебный бой",buttons["duel"],14,CYAN,true)
	var x := w*.5-172
	for code in range(102,107):
		var src:Rect2=app.sector.mineral_frame(code,2,0)
		draw_texture_rect_region(app.sector.minerals,Rect2(x,14,32,32),src)
		text("%02d"%sim.stock[code],Vector2(x+33,37),18,WHITE,true)
		if Rect2(x,0,66,TOP).has_point(mouse):
			var label:String=["Астероиды","Кристаллы","Плазма","Газовые аномалии","Солинит"][code-102]
			var area:=Rect2(x-60,TOP+4,186,34)
			panel(area,BG)
			center(label,area,15)
		x+=70
	x += 30
	var branch:=sim.computron if sim.find_type(58) else sim.terran
	text("ТЕХНОЛОГИИ   %d / %d"%[branch.completed(),branch.total()],Vector2(x,34),12,DIM,true)
	for i in Sim.Research.WAVES:
		draw_rect(Rect2(x+141+i*10,23,7,14),CYAN if branch.waves>i else LINE)
	if Rect2(x,0,195,TOP).has_point(mouse):
		var area:=Rect2(x-60,TOP+4,258,54+branch.completed()*21)
		panel(area,BG)
		text("Компьютроны" if branch==sim.computron else "Земляне",area.position+Vector2(12,21),15,CYAN,true)
		var row:=0
		for slot in branch.slots:
			if slot not in Sim.Research.PROJECTS: continue
			row+=1
			text(Sim.Research.PANEL[branch.university][slot],area.position+Vector2(12,23+row*21),14)
		var footer:="Договор с компьютронами" if branch.treaty else "Волны   %d / 5"%branch.waves
		text(footer,area.position+Vector2(12,area.size.y-10),14,AMBER)
	text("%02d:%02d"%[floori(sim.time/60),int(sim.time)%60],Vector2(w-204,36),17,WHITE,true)
	for i in 2:
		var key := ["audio","pause"][i] as String
		var area :=Rect2(w-112+i*48,10,40,40)
		buttons[key]=area
		panel(area,PANEL.lightened(.1) if area.has_point(mouse) else PANEL)
		icon(key,area.get_center(),CYAN if area.has_point(mouse) else WHITE)

func minimap(y:float):
	mini=Rect2(18,y+14,184,138)
	panel(mini.grow(3),BG,LINE)
	draw_texture_rect(app.sector.mini,mini,false)
	for u in sim.units:
		var p := mini.position+mini.size*u.pos/Sim.WORLD
		draw_circle(p,2.2 if u.owner==0 else 1.4,CYAN if u.owner==0 else Color("eb937c"))

	var view:Rect2 = app.world_rect().intersection(Rect2(Vector2.ZERO,Sim.WORLD))
	draw_rect(Rect2(mini.position+mini.size*view.position/Sim.WORLD,mini.size*view.size/Sim.WORLD),WHITE,false,1.1)

func draw_portrait(unit, box:Rect2):
	var src:Rect2 = app.sector.art(unit)
	var size := src.size * minf(box.size.x/src.size.x,box.size.y/src.size.y)
	draw_texture_rect_region(app.sector.atlas,Rect2(box.get_center()-size/2,size),src)

const RANKS := ["I","II","III","IV","V","VI","VII"]
const SYSTEMS := ["Щит","Двигатель","Технологии","Управление"]
const TINTS := [Color("ff6865"),Color("f7c454"),Color("d187ef"),CYAN]

func gauges(u:Sim.Unit,y:float):
	for i in 4:
		var x:=368.0+(i%2)*148
		var line:=y+102+floori(i/2.0)*32
		var fraction:=float(u.hp[i])/maxi(1,u.maximum[i])
		text(SYSTEMS[i],Vector2(x,line),12,DIM)
		text("%d/%d"%[u.hp[i],u.maximum[i]],Vector2(x+79,line),12,WHITE,true,55,HORIZONTAL_ALIGNMENT_RIGHT)
		meter(Vector2(x,line+6),134,fraction,TINTS[i])
		if (u.is_flagship or u.threshold>0) and Rect2(x,line-15,134,29).has_point(mouse):
			var tips:=["При нуле корабль погибает.",
				"Шанс шага   ~%d%%"%roundi(100.0/u.divisor(Sim.State.System.ENGINE)),
				"Готовность шаттла" if u.is_flagship else "Готовность действия",
				"При нуле флагман погибает." if u.is_flagship else "При нуле возможен захват."]
			if i==2:
				tips[2]+="   ·   ~%d%% за такт"%roundi(100.0/u.divisor(Sim.State.System.TECH))
			var area:=Rect2(350,y-52,333,37)
			panel(area,BG)
			center(tips[i],area,14,TINTS[i],true)

func selected_panel(y:float):
	var pic:=Rect2(224,y+22,122,122)
	panel(pic,Color("071120"))
	for i in 7:
		var pos:=pic.position+Vector2.ONE*(i*16+12)
		draw_line(Vector2(pos.x,pic.position.y),Vector2(pos.x,pic.end.y),Color("102436"))
		draw_line(Vector2(pic.position.x,pos.y),Vector2(pic.end.x,pos.y),Color("102436"))
	if sim.selected.is_empty():
		icon("3",pic.get_center(),DIM)
		text("Выбери корабль",Vector2(368,y+67),22,WHITE,true)
		text("ЛКМ или рамка выделения",Vector2(368,y+98),16,DIM)
		return
	var u:=sim.selected[0]
	draw_portrait(u,pic.grow(-11))
	var many := sim.selected.size()>1
	var title:= "Группа  × %d"%sim.selected.size() if many else u.title
	if many:
		text("ЗЕМЛЯНЕ   /   ФЛОТ",Vector2(368,y+39),13,CYAN,true)
		text(title,Vector2(368,y+71),22,WHITE,true)
		for i in sim.selected.size():
			var unit:=sim.selected[i]
			draw_portrait(unit,Rect2(368+i*56,y+86,37,37))
			if unit.threshold>0:
				text(RANKS[unit.level-1],Vector2(403+i*56,y+129),12,AMBER,true)
		return
	var status:="На позиции" if u.mobile else "Станция"
	if u.owner!=0: status="Другая фракция"
	elif not u.course.is_empty():
		status="В колонне" if u.convoy else "В пути"
		if not u.moving and u.waiting!=0: status="Ждёт прохода"
	elif sim.can_train(u):
		status="Обучение"
		if u==sim.mother:
			var branch:=sim.computron if sim.find_type(58) else sim.terran
			status="Исследование   ·   %d / 5"%branch.waves
	elif u==sim.mother and sim.sample!=Vector2.ZERO:
		status="Возврат с грузом" if sim.cargo else "Сбор ресурсов"
	if u.threshold>0:
		var rank:String=RANKS[u.level-1]
		if u.level<Sim.State.MAX_LEVEL:
			var limit:=Sim.State.SCHOOL_XP if sim.can_train(u) else u.threshold
			rank+="    %d/%d XP"%[u.xp,limit]
		text(rank,Vector2(510,y+73),13,AMBER,true,140,HORIZONTAL_ALIGNMENT_RIGHT)
	text(title,Vector2(368,y+44),20,WHITE,true)
	text(status,Vector2(368,y+73),13,CYAN,true)
	gauges(u,y)

func commands(w:float,y:float):
	var space:=minf(134.0,(w-686)/5)
	for i in 5:
		var key:=str(i)
		var a:=Rect2(w-16-(5-i)*space,y+22,space-9,122)
		buttons[key]=a
		var hot:=a.has_point(mouse)
		var enable:=i!=4 or not sim.selected.is_empty()
		var active:= (i==0 and sim.selected==[sim.mother]) or (i==1 and sim.selected==sim.explorers)
		var c:=AMBER if i==3 else (CYAN if active or i==4 else WHITE)
		if not enable: c=Color("657e93")
		panel(a,Color("143238") if active else (Color("1e3247") if hot else PANEL),c if hot or active else LINE)
		text(KEYS[i],a.position+Vector2(10,21),13,c,true)
		icon(key,a.get_center()+Vector2(0,-9),c)
		var s:String=ACTIONS[i]
		if i==4: s=["Следить","Демонтаж","Построить","Перенос"][sim.context_action()]
		center(s,Rect2(a.position+Vector2(0,80),Vector2(a.size.x,27)),15,c,true)

func dialog(sz:Vector2):
	var done:=sim.finished
	draw_rect(Rect2(Vector2.ZERO,sz),Color("030918ce"))
	var box:=Rect2(sz/2-Vector2(276,194),Vector2(552,388))
	panel(box,BG,LINE)
	var p:=box.position
	text("STAR COMMAND     /     BASIC",p+Vector2(34,42),15,CYAN,true)
	var title:="Флагман потерян" if done else "Пауза"
	text(title,p+Vector2(32,92),34,WHITE,true)
	var rows:=["ЛКМ или рамка     Выбрать корабли","ПКМ     Переместить    ·    Shift     Добавить","WASD или средняя кнопка мыши     Камера","Колесо     Масштаб    ·    Пробел     Следить","M     Звук    ·    Esc     Пауза"]
	if done: rows=["Материнский корабль уничтожен."]
	for i in rows.size(): text(rows[i],p+Vector2(34,141+31*i),17,DIM)
	var a:=Rect2(p+Vector2(32,309),Vector2(232,49))
	var b:=Rect2(p+Vector2(284,309),Vector2(232,49))
	buttons["restart"]=a
	panel(a,PANEL,CYAN if a.has_point(mouse) else LINE)
	center("Начать заново",a,17,WHITE,true)
	buttons["quit" if done else "resume"]=b
	panel(b,CYAN.lightened(.2) if b.has_point(mouse) else CYAN)
	center("Выйти" if done else "Продолжить",b,17,BG,true)

func _draw():
	if not app: return
	buttons.clear()
	var sz:=get_viewport_rect().size
	mouse=app.pointer
	var y:=sz.y-BASE
	topbar(sz.x)
	if not sim.finished: hint()
	draw_rect(Rect2(0,y,sz.x,BASE),BG)
	draw_line(Vector2(0,y),Vector2(sz.x,y),LINE,2)
	minimap(y)
	selected_panel(y)
	commands(sz.x,y)
	if app.dragging:
		draw_rect(app.box(),Color("00ff30"),false,1.0)
	if (left>0 or app.sector.hover) and not sim.finished and not app.paused:
		var s:= msg if left>0 else str(app.sector.hover.title)
		var w:=regular.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+36
		var area:=Rect2((sz.x-w)/2,y-54,w,38)
		panel(area,Color("08131ff5"))
		center(s,area,16,AMBER if left>0 else WHITE)
	if app.paused or sim.finished:
		buttons.clear()
		dialog(sz)

func button_at(pos:Vector2) -> String:
	for k in buttons:
		if buttons[k].has_point(pos): return k
	return ""

func _process(dt):
	clock+=dt
	left=maxf(0,left-dt)
	queue_redraw()
