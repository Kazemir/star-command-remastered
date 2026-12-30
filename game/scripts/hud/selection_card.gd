@tool
extends "card_canvas.gd"

const SYSTEMS:=["Щит","Двигатель","Технологии","Управление"]
# The longest name leaves room for a value and its loss, like 88/88 −12.
const NAME_SIZE:=11
@onready var gauges:=[$Shield,$Engine,$Technology,$Control]
var sim:Sim
var sector:Hud.Units
var traits:Array
var hovered_system:=-1
var preview_frame:Rect2
var preview_stats:Array

func _ready():
	super()
	if Engine.is_editor_hint() or get_parent()==get_tree().root:
		var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/basic.json"))
		var frame:Array=data.sprites["6"]
		preview_frame=Rect2(0,frame[0],frame[1],frame[2])
		preview_stats=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/ship_stats.json"))[6][0]
		traits=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/traits.json"))

func present(model:Sim,world:Hud.Units,catalog:Array,pointer:Vector2):
	sim=model
	sector=world
	traits=catalog
	hovered_system=-1
	if sim.selected.size()==1:
		var u:=sim.selected[0]
		if u.is_flagship or u.threshold>0:
			for i in gauges.size():
				if gauges[i].get_rect().has_point(pointer-position):
					hovered_system=i
					break
	queue_redraw()

func unit_traits(kind:int,level:int) -> Array:
	if traits[kind].is_empty(): return []
	return traits[kind][level-1]

func draw_portrait(unit, box:Rect2):
	var src:Rect2 = sector.art(unit)
	var dim := src.size * minf(box.size.x/src.size.x,box.size.y/src.size.y)
	var dest:=Rect2(box.get_center()-dim/2,dim)
	var sheet:Texture2D=sector.sheet_for(unit)
	draw_texture_rect_region(sheet,dest,src)
	sector.draw_head(self,sheet,unit.kind,unit.head_dir,src,dest)
	sector.draw_deck(self,unit,dest)

# The dark red end beyond the limit is the part that ordinary repairs miss.
func meter(p:Vector2,w:float,k:float,col:Color,limit:=1.0):
	draw_rect(Rect2(p,Vector2(w,5)),Hud.Units.LOST)
	draw_rect(Rect2(p,Vector2(w*clampf(limit,0,1),5)),Color("243849"))
	draw_rect(Rect2(p,Vector2(w*clampf(k,0,1),5)),col)

func values_for(now:int,limit:int,whole:int) -> Array:
	return ["%d/%d"%[now,limit]," −%d"%(whole-limit) if whole>limit else ""]

func draw_gauges(hp,maximum,full):
	for i in gauges.size():
		var box:Rect2=gauges[i].get_rect()
		var p:=box.position+Vector2(0,15)
		text(SYSTEMS[i],p,NAME_SIZE,Hud.DIM)
		var parts:=values_for(hp[i],maximum[i],full[i])
		var right:=box.size.x
		for part in [1,0]:
			var width:=bold.get_string_size(parts[part],HORIZONTAL_ALIGNMENT_LEFT,-1,12).x
			right-=width
			text(parts[part],p+Vector2(right,0),12,Color("ff6865") if part else Hud.WHITE,true)
		var whole:=float(maxi(1,full[i]))
		meter(p+Vector2(0,6),box.size.x,hp[i]/whole,Hud.TINTS[i],maximum[i]/whole if full[i] else 1.0)

func tooltip(u:Sim.Unit,i:int) -> String:
	var tips:=["При нуле корабль погибает.",
		"Шанс шага   ~%d%%"%roundi(100.0/u.divisor(Sim.State.System.ENGINE)),
		"Готовность шаттла" if u.is_flagship else "Готовность действия",
		"При нуле флагман погибает." if u.is_flagship else "При нуле возможен захват."]
	if i==2:
		tips[2]+="   ·   ~%d%% за такт"%roundi(100.0/u.divisor(Sim.State.System.TECH))
	return tips[i]

func status_for(u:Sim.Unit) -> String:
	var status:="На позиции" if u.mobile else "Станция"
	if u.owner!=0: status="Другая фракция"
	elif u.under_way:
		status="В колонне" if u.convoy else "В пути"
		if not u.moving and u.waiting!=0: status="Ждёт прохода"
	elif sim.training.can_train(u):
		status="Обучение"
		if u==sim.mother:
			for school in sim.schools:
				if sim.training.eligible(u,school):
					status="Исследование   ·   %d / 5"%sim.research[school.kind].waves
					break
	elif u.kind==Kind.TELEPORTAL: status="ПКМ по своему кораблю"
	elif u.kind in Sim.REPAIRS: status="ПКМ · Починить"
	elif u.kind==Kind.DROID_LAUNCHER: status="ПКМ · Высадить дроида" if u.payload else "ПКМ · Принять дроида"
	elif u.kind==Kind.SWITCHER: status="ПКМ · Обменять"
	elif u.is_building: status="Ctrl + ЛКМ · Снести"
	elif u==sim.mother and (sim.bay_goal==Sim.BAY_LAUNCH or not sim.shuttles.is_empty()):
		status="Возврат с грузом" if not sim.shuttles.is_empty() and sim.shuttles[0].cargo else "Сбор ресурсов"
		if sim.shuttles.size()>1: status="Шаттлов в полёте — %d"%sim.shuttles.size()
	return status

func rank_for(u:Sim.Unit) -> String:
	if u.threshold>0:
		var rank:String=Hud.RANKS[u.level-1]
		if u.level<Sim.State.MAX_LEVEL:
			var limit:=Sim.State.SCHOOL_XP if sim.training.can_train(u) else u.threshold
			rank+="    %d/%d XP"%[u.xp,limit]
		return rank
	return ""

static func display_title(u:Sim.Unit) -> String:
	return "ALIEN SHIP" if u.alien else u.title

func draw_single(title:String,status:String,rank:String,lines:Array):
	text(title,$Title.position+Vector2(0,19),19,Hud.WHITE,true)
	var box:Rect2=$Status.get_rect()
	text(status,box.position+Vector2(0,box.size.y*.5+13*.34),13,Hud.CYAN,true,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)
	if rank:
		text(rank,$Rank.position+Vector2(0,16),13,Hud.AMBER,true,$Rank.size.x,HORIZONTAL_ALIGNMENT_RIGHT)
	bullets(lines,$Traits.position+Vector2(0,33-9.5*(lines.size()-1)),14,19)

func draw_group():
	var p:Vector2=$Group.position
	text("УДАРНАЯ ГРУППА",p+Vector2(0,19),13,Hud.CYAN,true)
	text("Группа  × %d"%sim.selected.size(),p+Vector2(0,51),22,Hud.WHITE,true)
	for i in mini(5,sim.selected.size()):
		var unit:=sim.selected[i]
		draw_portrait(unit,Rect2(p+Vector2(i*56,66),Vector2(37,37)))
		if unit.threshold>0:
			text(Hud.RANKS[unit.level-1],p+Vector2(35+i*56,109),12,Hud.AMBER,true)

func draw_solinite(u:Sim.Unit):
	var p:Vector2=$Solinite.position
	text(u.title,p+Vector2(0,20),19,Hud.WHITE,true)
	text("Прочность   %d / %d"%[u.hp[0],u.maximum[0]],p+Vector2(0,55),15,Hud.AMBER,true)
	meter(p+Vector2(0,65),$Solinite.size.x,float(u.hp[0])/u.maximum[0],Hud.AMBER)
	text("ПКМ — атаковать разведчиками",p+Vector2(0,104),15,Hud.DIM)

func _draw():
	if not is_node_ready(): return
	var pic:Rect2=$Portrait.get_rect()
	if sim and sim.selected.size()!=1: pic.position.y+=12
	draw_rect(pic,Color("071120"))
	draw_rect(pic,Hud.LINE,false,1)
	for i in 7:
		var pos:=pic.position+Vector2.ONE*(i*16+12)
		draw_line(Vector2(pos.x,pic.position.y),Vector2(pos.x,pic.end.y),Color("102436"))
		draw_line(Vector2(pic.position.x,pos.y),Vector2(pic.end.x,pos.y),Color("102436"))
	if not sim:
		if preview_stats.is_empty(): return
		draw_texture_rect_region(preload("res://assets/textures/basic-units.png"),pic.grow(-11),preview_frame)
		draw_single(Sim.NAMES[6],"На позиции","",unit_traits(6,1))
		draw_gauges(preview_stats,preview_stats,preview_stats)
		return
	if sim.selected.is_empty():
		var p:=pic.get_center()
		var c:=Hud.DIM
		draw_arc(p,10,0,TAU,32,c,2,true)
		for i in 4:
			var v:=Vector2.RIGHT.rotated(i*PI/2)
			draw_line(p+v*7,p+v*15,c,2)
		draw_circle(p,2,c)
		text("Выбери корабль",$Title.position+Vector2(0,59),22,Hud.WHITE,true)
		text("ЛКМ или рамка выделения",$Title.position+Vector2(0,90),16,Hud.DIM)
		return
	if not is_instance_valid(sector): return
	var u:=sim.selected[0]
	draw_portrait(u,pic.grow(-11))
	if sim.selected.size()>1:
		draw_group()
	elif u.kind==Kind.PACK:
		draw_solinite(u)
	else:
		var lines:=unit_traits(u.kind,u.level)
		if u.armed_flagship: lines=lines+["Две самонаводящиеся ракеты"]
		draw_single(display_title(u),status_for(u),rank_for(u),lines)
		draw_gauges(u.hp,u.maximum,u.full)
		if hovered_system>=0:
			var area:Rect2=$Tooltip.get_rect()
			draw_rect(area,Hud.BG)
			draw_rect(area,Hud.LINE,false,1)
			text(tooltip(u,hovered_system),area.position+Vector2(0,area.size.y*.5+14*.34),14,Hud.TINTS[hovered_system],true,area.size.x,HORIZONTAL_ALIGNMENT_CENTER)
