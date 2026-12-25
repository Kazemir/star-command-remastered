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
const COMMANDS := {"0":"Enter  Флагман","2":"X   Стоп","3":"F   Подсказки","4":"E   Следить"}
const FACTION_NAMES:=["Компьютроны","Кочевники","Триум","Земляне"]
const INDUSTRY=preload("res://assets/production.png")
var traits:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/traits.json"))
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
	if sim.sector_id:
		buttons["galaxy"]=Rect2(266,10,150,40)
		panel(buttons.galaxy,PANEL,CYAN if buttons.galaxy.has_point(mouse) else LINE)
		center("Сектор  %d"%sim.sector_id,buttons.galaxy,16,CYAN,true)
	var x := w*.5-172
	for code in range(102,107):
		var src:Rect2=app.sector.mineral_frame(code,2,0)
		draw_texture_rect_region(app.sector.minerals,Rect2(x,14,32,32),src)
		text("%02d"%sim.stock[code],Vector2(x+33,37),18,WHITE,true)
		if Rect2(x,0,66,TOP).has_point(mouse):
			var label:String=["Астероиды","Кристаллы","Газовые аномалии","Плазма","Солинит"][code-102]
			var area:=Rect2(x-60,TOP+4,186,34)
			panel(area,BG)
			center(label,area,15)
		x+=70
	x += 30
	var branch:Sim.Research=sim.research[58+app.faction]
	text("ТЕХНОЛОГИИ   %d / %d"%[branch.completed(),branch.total()],Vector2(x,34),12,DIM,true)
	for i in Sim.Research.WAVES:
		draw_rect(Rect2(x+141+i*10,23,7,14),CYAN if branch.waves>i else LINE)
	if Rect2(x,0,195,TOP).has_point(mouse):
		var area:=Rect2(x-60,TOP+4,258,54+branch.completed()*21)
		panel(area,BG)
		text(FACTION_NAMES[app.faction],area.position+Vector2(12,21),15,CYAN,true)
		var row:=0
		for slot in branch.slots:
			if slot not in Sim.Research.PROJECTS: continue
			row+=1
			text(Sim.Research.PANEL[branch.university][slot],area.position+Vector2(12,23+row*21),14)
		var footer:="Волны   %d / 5"%branch.waves
		if branch.treaty: footer=branch.treaty_title()
		elif branch.completed()==branch.total(): footer="Все технологии открыты"
		elif branch.remaining.is_empty(): footer="%s   %d / 5"%[branch.treaty_title(),branch.waves]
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
	for gate:Vector2i in sim.gates:
		var dot:=mini.position+mini.size*sim.nav.get_point_position(gate)/Sim.WORLD
		draw_circle(dot,3,Color("65ffa1"))
	for u in sim.units:
		if not u.on_minimap or not app.sector.on_radar(u): continue
		var p := mini.position+mini.size*u.pos/Sim.WORLD
		draw_circle(p,2.2 if u.owner==0 else 1.4,CYAN if u.owner==0 else Color("eb937c"))

	var view:Rect2 = app.world_rect().intersection(Rect2(Vector2.ZERO,Sim.WORLD))
	draw_rect(Rect2(mini.position+mini.size*view.position/Sim.WORLD,mini.size*view.size/Sim.WORLD),WHITE,false,1.1)

func draw_portrait(unit, box:Rect2):
	var src:Rect2 = app.sector.art(unit)
	var size := src.size * minf(box.size.x/src.size.x,box.size.y/src.size.y)
	var dest:=Rect2(box.get_center()-size/2,size)
	var sheet:Texture2D=app.sector.sheet_for(unit)
	draw_texture_rect_region(sheet,dest,src)
	app.sector.draw_head(self,sheet,unit.kind,unit.head_dir,src,dest)
	app.sector.draw_deck(self,unit,dest)

const RANKS := ["I","II","III","IV","V","VI","VII"]
const SYSTEMS := ["Щит","Двигатель","Технологии","Управление"]
const TINTS := [Color("ff6865"),Color("f7c454"),Color("d187ef"),CYAN]

func gauges(u:Sim.Unit,y:float):
	for i in 4:
		var x:=368.0+(i%2)*148
		var line:=y+117+floori(i/2.0)*30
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
	var pic:=Rect2(224,y+(10 if sim.selected.size()==1 else 22),122,122)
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
		text("УДАРНАЯ ГРУППА",Vector2(368,y+39),13,CYAN,true)
		text(title,Vector2(368,y+71),22,WHITE,true)
		for i in mini(5,sim.selected.size()):
			var unit:=sim.selected[i]
			draw_portrait(unit,Rect2(368+i*56,y+86,37,37))
			if unit.threshold>0:
				text(RANKS[unit.level-1],Vector2(403+i*56,y+129),12,AMBER,true)
		return
	if u.kind==Sim.PACK:
		text(title,Vector2(368,y+40),19,WHITE,true)
		text("Прочность   %d / %d"%[u.hp[0],u.maximum[0]],Vector2(368,y+75),15,AMBER,true)
		meter(Vector2(368,y+85),280,float(u.hp[0])/u.maximum[0],AMBER)
		text("ПКМ — атаковать разведчиками",Vector2(368,y+124),15,DIM)
		return
	var status:="На позиции" if u.mobile else "Станция"
	if u.owner!=0: status="Другая фракция"
	elif not u.course.is_empty():
		status="В колонне" if u.convoy else "В пути"
		if not u.moving and u.waiting!=0: status="Ждёт прохода"
	elif sim.can_train(u):
		status="Обучение"
		if u==sim.mother:
			for school in sim.schools:
				if sim.eligible(u,school):
					status="Исследование   ·   %d / 5"%sim.research[school.kind].waves
					break
	elif u.kind==54: status="ПКМ по своему кораблю"
	elif u.kind in Sim.REPAIRS: status="ПКМ · Починить"
	elif u.kind==13: status="ПКМ · Высадить дроида" if u.payload else "ПКМ · Принять дроида"
	elif u.kind==35: status="ПКМ · Обменять"
	elif u.kind>=50: status="Ctrl + ЛКМ · Снести"
	elif u==sim.mother and (sim.bay_goal==Sim.BAY_LAUNCH or not sim.shuttles.is_empty()):
		status="Возврат с грузом" if not sim.shuttles.is_empty() and sim.shuttles[0].cargo else "Сбор ресурсов"
		if sim.shuttles.size()>1: status="Шаттлов в полёте — %d"%sim.shuttles.size()
	if u.threshold>0:
		var rank:String=RANKS[u.level-1]
		if u.level<Sim.State.MAX_LEVEL:
			var limit:=Sim.State.SCHOOL_XP if sim.can_train(u) else u.threshold
			rank+="    %d/%d XP"%[u.xp,limit]
		text(rank,Vector2(528,y+26),13,AMBER,true,124,HORIZONTAL_ALIGNMENT_RIGHT)
	text(title,Vector2(368,y+27),19,WHITE,true)
	center(status,Rect2(207,y+134,159,23),13,CYAN,true)
	var lines:=unit_traits(u.kind,u.level)
	if u.armed_flagship: lines=lines+["Две самонаводящиеся ракеты"]
	bullets(lines,Vector2(368,y+67-9.5*(lines.size()-1)),14,19)
	gauges(u,y)

func commands(w:float,y:float):
	var width:=minf(810,w-686)
	var start:=w-width-16
	var x:=start
	var step:=(width-268)/COMMANDS.size()
	for key:String in COMMANDS:
		var a:=Rect2(x,y+9,step-5,30)
		x+=step
		buttons[key]=a
		var active:=key=="0" and sim.selected==[sim.mother]
		var col:=CYAN if active or a.has_point(mouse) else DIM
		panel(a,Color("143238") if active else PANEL,col if a.has_point(mouse) else LINE)
		center("F   Задание" if sim.sector_id and key=="3" else COMMANDS[key],a,14,col,true)
	for slot in Sim.GROUP_COUNT:
		var ships:=sim.control_groups[slot]
		var rect:=Rect2(x+8+slot*65,y+9,60,30)
		buttons["group%d"%slot]=rect
		var active:=not ships.is_empty() and sim.selected==ships
		var hover:=rect.has_point(mouse)
		var edge:=CYAN if active or hover else LINE
		panel(rect,Color("143238") if active else PANEL,edge)
		center(str(slot+1),Rect2(rect.position,Vector2(22,30)),14,CYAN,true)
		var count:="+" if ships.is_empty() else str(ships.size())
		center(count,Rect2(rect.position+Vector2(21,0),Vector2(38,30)),12 if count.length()>3 else 14,DIM if ships.is_empty() else WHITE)
		if hover:
			var tip:=Rect2(w-502,y-48,480,38)
			panel(tip,BG)
			var hint:="ЛКМ — выбрать   ·   Shift — добавить   ·   Ctrl / ⌘ — заменить"
			if ships.is_empty(): hint="ЛКМ — записать выделение   ·   Ctrl / ⌘ + %d"%(slot+1)
			center(hint,tip,14,WHITE)
	production_panel(start,y+46,width)

func production_panel(x:float,y:float,width:float):
	var lamp:=Rect2(x+4,y,92,92)
	var level:=sim.production
	draw_texture_rect_region(INDUSTRY,lamp,Rect2((level%4)*100,448+floori(level/4.0)*100,100,100))
	var ready:=level==Sim.CAPACITY
	var caption:="ГОТОВО" if ready else "%.1f с"%sim.cooldown()
	center(caption,Rect2(x,y+94,100,21),14,CYAN if ready else AMBER,true)
	var race:int=app.faction
	var race_hover:=-1
	for i in 4:
		var index:int=[0,1,3,2][i]
		var key:="race"+str(index)
		var box:=Rect2(x+110+i%2*47,y+5+floori(i/2.0)*44,44,40)
		buttons[key]=box
		var state:=2 if index==race else (1 if box.has_point(mouse) else 0)
		draw_texture_rect_region(INDUSTRY,box,Rect2(state*36,index*32,36,32))
		if box.has_point(mouse):
			race_hover=index
			draw_rect(box,CYAN,false,2)
	center(FACTION_NAMES[race],Rect2(x+99,y+94,112,21),13,WHITE,true)
	var step:=(width-212)/8
	var hovered:=-1
	for slot in 16:
		var id:=race*16+slot
		var rect:=Rect2(x+210+(slot%8)*step,y+floori(slot/8.0)*56,step-4,52)
		buttons["make"+str(id)]=rect
		var hot:=rect.has_point(mouse)
		if hot: hovered=id
		var known:=sim.unlocked(id)
		var col:=Color.WHITE if known else Color("8896a7" if hot else "39495b")
		panel(rect,PANEL)
		var size:=Vector2(1,.8)*minf(65,rect.size.x)
		draw_texture_rect_region(INDUSTRY,Rect2(rect.get_center()-size/2,size),Rect2(slot%8*50,128+floori(id/8.0)*40,50,40),col)
		if known and sim.restriction(id).is_empty():
			draw_rect(Rect2(rect.position.x,rect.end.y-3,rect.size.x,3),CYAN)
		if hot or app.placing==id: draw_rect(rect,AMBER if hot else CYAN,false,2)
	if hovered>=0:
		build_card(hovered,Vector2(x+width-6,y-57))
	elif race_hover>=0:
		var box:=Rect2(x+40,y-105,250,42)
		panel(box,BG)
		center(FACTION_NAMES[race_hover],box,16,CYAN,true)
	elif lamp.has_point(mouse):
		var box:=Rect2(x-55,y-105,342,42)
		panel(box,BG)
		center("Производство   %d / 15     +1 за %.2f с"%[level,sim.charge_period()*Sim.STEP_DT],box,16,CYAN,true)
	elif app.placing>=0 and not app.over_hud(): preview(y-46)

func unit_traits(kind:int,level:int) -> Array:
	if traits[kind].is_empty(): return []
	return traits[kind][level-1]

func build_traits(id:int) -> Array:
	var kind:=Sim.Research.kind_for(id)
	return unit_traits(kind,7 if id%16==15 else sim.recruit_level(kind))

func bullets(lines:Array,p:Vector2,size:int,spacing:int):
	for line in lines:
		draw_circle(p+Vector2(4,-size*.34),2.6,AMBER)
		text(line,p+Vector2(15,0),size,WHITE)
		p.y+=spacing

func build_stats(id:int) -> Dictionary:
	var slot:=id%16
	var kind:=Sim.Research.kind_for(id)
	var row:Array=sim.ship_stats[kind][sim.recruit_level(kind)-1]
	if slot==15: return {}
	var stats:={"Щит":str(int(row[0]))}
	if slot==8:
		stats["Обучение"]="до IV уровня"
		stats["Технология"]="%d волн"%Sim.Research.WAVES
	elif slot==0:
		stats["Зарядка"]="−%.1f с за деление"%(4*Sim.STEP_DT)
	elif slot in [10,11,14]:
		stats["Технологии"]=str(int(row[2]))
		stats["Управление"]=str(int(row[3]))
	else:
		if row[9]>0: stats["Скорость"]="%d пкс/с"%int(row[9]*Sim.STEP_HZ)
		stats["Дальность"]="∞" if kind==13 and 20 in sim.completed else "%d пкс"%int(row[10])
		if row[13]>0:
			var low:=int(row[13])
			var high:=low+maxi(1,int(row[12]))-1
			stats["Урон щиту"]=str(low) if low==high else "%d–%d"%[low,high]
	return stats

func build_card(id:int,anchor:Vector2):
	var race:=floori(id/16.0)
	var slot:=id%16
	var lines:=build_traits(id)
	var stats:=build_stats(id)
	var height:=168+lines.size()*22+(0 if stats.is_empty() else 58)
	var box:=Rect2(anchor-Vector2(440,height),Vector2(440,height))
	draw_rect(Rect2(box.position+Vector2(3,5),box.size),Color("00000055"))
	panel(box,Color("081522fc"),Color("38556c"))
	var p:=box.position+Vector2(18,15)
	draw_texture_rect_region(INDUSTRY,Rect2(p,Vector2(60,48)),Rect2(slot%8*50,128+floori(id/8.0)*40,50,40))
	var rank:="IV" if sim.recruit_level(Sim.Research.kind_for(id))==4 else "I"
	var category:="Станция"
	if slot in [1,2,3,4,5,6,7]: category="Корабль   ·   %s уровень"%rank
	elif slot in [12,13]: category="Дроид   ·   %s уровень"%rank
	elif slot==15: category="Способность"
	text(FACTION_NAMES[race]+"    /    "+category,p+Vector2(76,14),13,CYAN,true)
	text(Sim.Research.PANEL[58+race][slot],p+Vector2(76,42),22,WHITE,true)
	bullets(lines,p+Vector2(0,74),16,22)
	p.y+=86+22*(lines.size()-1)
	if not stats.is_empty():
		draw_rect(Rect2(p,Vector2(404,52)),PANEL)
		var step:=404.0/stats.size()
		var x:=p.x
		for label in stats:
			text(label,Vector2(x+12,p.y+18),13,DIM)
			text(stats[label],Vector2(x+12,p.y+41),16,WHITE,true)
			x+=step
		p.y+=58
	var cost:Array=sim.data.costs[id]
	var dx:=0
	for i in Sim.MATERIALS.size():
		if cost[i]==0: continue
		var code:int=Sim.MATERIALS[i]
		draw_texture_rect_region(app.sector.minerals,Rect2(p+Vector2(dx,6),Vector2(26,26)),app.sector.mineral_frame(code,2,0))
		text(str(int(cost[i])),p+Vector2(dx+30,25),16,WHITE if sim.stock[code]>=cost[i] else TINTS[0],true)
		dx+=64
	var drain:=mini(Sim.CAPACITY,int(cost[5]))
	text("Заряд   %d / 15    ·    Пауза   %.1f с"%[drain,sim.recharge_after(id)],p+Vector2(137,24),15,DIM)
	draw_line(p+Vector2(0,39),p+Vector2(404,39),LINE)
	var note:=sim.restriction(id)
	var available:=note.is_empty()
	if available:
		if slot==15: note="ЛКМ — выбрать цель "+Sim.Research.PANEL[58+race][slot]
		elif slot in [12,13]: note="ЛКМ — выпустить дроида из "+Sim.Research.PANEL[58+race][11]
		elif Sim.is_unit_order(id): note="ЛКМ — заказать корабль"
		else: note="ЛКМ — выбрать место постройки"
	text(note,p+Vector2(0,65),15,CYAN if available else AMBER,true)

func preview(y:float):
	var id:int=app.placing
	if id%16==15 and id!=15:
		var ability:String=Sim.Research.PANEL[58+floori(id/16.0)][15]
		var reach:float=50*app.zoom
		draw_rect(Rect2(mouse-Vector2.ONE*reach,Vector2.ONE*reach*2),CYAN if id==47 else AMBER,false,2)
		center(ability+" · ЛКМ — запуск    ПКМ — отмена",Rect2(0,y-54,get_viewport_rect().size.x,38),16,AMBER,true)
		return
	var area:=sim.site(id,app.unproject(mouse))
	var problem:=sim.restriction(id)
	if problem.is_empty(): problem=sim.site_issue(area,id)
	var col:=CYAN if problem.is_empty() else TINTS[0]
	var rect:=Rect2(app.project(area.position),area.size*app.zoom)
	var bounds:=Rect2(0,TOP,get_viewport_rect().size.x,y-TOP)
	var reach:float=sim.mother.stats[10]*app.zoom
	var zone:=Rect2(app.project(sim.mother.pos)-Vector2.ONE*reach,Vector2.ONE*2*reach)
	if id==15: zone=Rect2()
	if zone.intersects(bounds): draw_rect(zone.intersection(bounds),Color(CYAN,.05))
	for edge in [zone.position,zone.end]:
		if not zone.intersects(bounds): break
		if edge.x>=0 and edge.x<=bounds.end.x:
			draw_line(Vector2(edge.x,maxf(TOP,zone.position.y)),Vector2(edge.x,minf(y,zone.end.y)),Color(CYAN,.45))
		if edge.y>=TOP and edge.y<=y:
			draw_line(Vector2(zone.position.x,edge.y),Vector2(zone.end.x,edge.y),Color(CYAN,.45))
	var sprite:Array=sim.data.sprites[str(Sim.Research.kind_for(id))]
	var src:=Rect2(0,sprite[0],sprite[1],sprite[2])
	var sheet:Texture2D=app.sector.atlas
	var kind:int=Sim.Research.kind_for(id)
	if kind in Sim.PADS: sheet=app.sector.carriers
	if kind in Sim.HEAD_OFFSETS: sheet=app.sector.swivels
	if kind>=50 and kind<=53: sheet=app.sector.turrets
	if Sim.is_facility(kind): sheet=app.sector.facilities
	if kind in Sim.STATION_FRAMES:
		sheet=app.sector.stations
		src.position.x=46*(roundi(sim.time*Sim.STEP_HZ)%Sim.STATION_FRAMES[kind])
	var hull:=src
	var clip:=rect.intersection(bounds)
	src.position+=(clip.position-rect.position)/app.zoom
	src.size=clip.size/app.zoom
	draw_texture_rect_region(sheet,clip,src,Color(col,.8))
	app.sector.draw_head(self,sheet,kind,0,hull,rect,bounds,Color(col,.8))
	draw_rect(clip,Color(col,.12))
	draw_rect(clip,col,false,2)
	var tip:=Rect2((bounds.size.x-550)/2,y-54,550,38)
	panel(tip,BG)
	var action:="ЛКМ — переместить Foldspacer" if id==15 else "ЛКМ — построить"
	center((problem if problem else action)+"    ·    ПКМ или Esc — отмена",tip,16,col,true)

func dialog(sz:Vector2):
	var done:=sim.finished
	draw_rect(Rect2(Vector2.ZERO,sz),Color("030918ce"))
	var box:=Rect2(sz/2-Vector2(276,226),Vector2(552,452))
	panel(box,BG,LINE)
	var p:=box.position
	text("STAR COMMAND     /     СЕКТОР %d"%sim.sector_id if sim.sector_id else "STAR COMMAND     /     BASIC",p+Vector2(34,42),15,CYAN,true)
	var title:="Флагман потерян" if done else "Пауза"
	text(title,p+Vector2(32,92),34,WHITE,true)
	var rows:=["ЛКМ или рамка — выбор    ·    ПКМ — приказ","1–4 — группы    ·    Shift + 1–4 — добавить","Ctrl или ⌘ + 1–4 — записать выделение","Enter — флагман    ·    R — разведчики    ·    X — стоп","WASD — камера    ·    Колесо — масштаб","Пробел — следить    ·    M — звук    ·    Esc — пауза"]
	if done: rows=["Материнский корабль уничтожен."]
	for i in rows.size(): text(rows[i],p+Vector2(34,141+31*i),17,DIM)
	var a:=Rect2(p+Vector2(32,309),Vector2(232,49))
	var b:=Rect2(p+Vector2(284,309),Vector2(232,49))
	buttons["restart"]=a
	panel(a,PANEL,CYAN if a.has_point(mouse) else LINE)
	center("К началу сектора" if sim.sector_id else "Начать заново",a,17,WHITE,true)
	buttons["quit" if done else "resume"]=b
	panel(b,CYAN.lightened(.2) if b.has_point(mouse) else CYAN)
	center("Выйти" if done else "Продолжить",b,17,BG,true)
	for key in ["settings","home"]:
		var r:Rect2=(a if key=="settings" else b)
		r.position.y+=62
		buttons[key]=r
		panel(r,PANEL,CYAN if r.has_point(mouse) else LINE)
		center("Настройки" if key=="settings" else "Главное меню",r,17,WHITE,true)

func draw_marquee(area:Rect2):
	# A single physical pixel, even at fractional viewport scales.
	draw_rect(area,Color("ff0065"),false,-1.0)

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
		draw_marquee(app.box())
	if (left>0 or app.sector.hover) and not app.dragging and not sim.finished and not app.paused and app.placing<0 and mouse.y<y:
		var s:= msg if left>0 else str(app.sector.hover.title)
		var w:=regular.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+36
		var area:=Rect2((sz.x-w)/2,y-54,w,38)
		panel(area,Color("08131ff5"))
		center(s,area,16,AMBER if left>0 else WHITE)
	if app.paused or sim.finished:
		buttons.clear()
		if not sim.finished or not sim.battle.destruction.active(): dialog(sz)

func button_at(pos:Vector2) -> String:
	for k in buttons:
		if buttons[k].has_point(pos): return k
	return ""

func _process(dt):
	clock+=dt
	left=maxf(0,left-dt)
	queue_redraw()
