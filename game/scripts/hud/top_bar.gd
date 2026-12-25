@tool
extends "card_canvas.gd"

const MINERALS=preload("res://assets/textures/resources.png")
const LABELS:=["Астероиды","Кристаллы","Газовые аномалии","Плазма","Солинит"]

@export_range(0,77) var preview_sector:=32:
	set(value):
		preview_sector=value
		queue_redraw()
@export_range(0,5) var preview_waves:=3:
	set(value):
		preview_waves=value
		queue_redraw()

@onready var resources:=[$Asteroids,$Crystals,$Gas,$Plasma,$Solinite]
var buttons:Dictionary={}
var branch:Sim.Research
var stock:Dictionary={}
var sector_id:=0
var faction:=3
var seconds:=0
var muted:=true
var pointer:=Vector2(-1,-1)
var hovered_resource:=-1
var technology_hover:=false

func present(sim:Sim,race:int,silent:bool,mouse:Vector2):
	sector_id=sim.sector_id
	faction=race
	branch=sim.research[58+race]
	stock=sim.stock
	seconds=int(sim.time)
	muted=silent
	pointer=mouse-global_position
	buttons.audio=$Audio.get_global_rect()
	buttons.pause=$Pause.get_global_rect()
	if sector_id: buttons.galaxy=$Galaxy.get_global_rect()
	else: buttons.erase("galaxy")
	hovered_resource=-1
	for i in resources.size():
		if resources[i].get_rect().has_point(pointer): hovered_resource=i
	technology_hover=$Technology.get_rect().has_point(pointer)
	queue_redraw()

func panel(box:Rect2,fill:Color,edge:=Hud.LINE):
	draw_rect(box,fill)
	draw_rect(box,edge,false,1)

func center(value:String,box:Rect2,px:int,color:Color,heavy:=false):
	text(value,box.position+Vector2(0,box.size.y*.5+px*.34),px,color,heavy,box.size.x,HORIZONTAL_ALIGNMENT_CENTER)

func poly(points:Array, col:Color):
	draw_polyline(PackedVector2Array(points),col,2,true)

func chevron(p:Vector2,s:float,c:Color):
	var pts:=PackedVector2Array([p+Vector2(0,-s),p+Vector2(s*.82,s*.64),p+Vector2(0,s*.24),p+Vector2(-s*.82,s*.64)])
	draw_colored_polygon(pts,c)
	poly([p+Vector2(-s*.48,s*.85),p+Vector2(0,s*.59),p+Vector2(s*.48,s*.85)],c)

func icon(id:String,p:Vector2,c:Color):
	match id:
		"audio":
			draw_colored_polygon(PackedVector2Array([p+Vector2(-11,-4),p+Vector2(-6,-4),p+Vector2(0,-9),p+Vector2(0,9),p+Vector2(-6,4),p+Vector2(-11,4)]),c)
			if not muted:
				for i in 2: draw_arc(p,6+i*4,-.92,.92,12,c,1.8,true)
			else:
				draw_line(p+Vector2(4,4),p+Vector2(11,-4),c,2)
				draw_line(p+Vector2(4,-4),p+Vector2(11,4),c,2)
		"pause":
			for i in [-1,1]: draw_rect(Rect2(p+Vector2(i*4-2,-8),Vector2(4,16)),c)

func resource_count(index:int) -> String:
	return "%02d"%stock.get(102+index,0)

func draw_resources():
	for i in resources.size():
		var code:=102+i
		var p:Vector2=resources[i].position
		var src:=Hud.Sector.mineral_frame(code,2,0)
		draw_texture_rect_region(MINERALS,Rect2(p+Vector2(0,14),Vector2(32,32)),src)
		text(resource_count(i),p+Vector2(33,37),18,Hud.WHITE,true)
		if hovered_resource==i:
			var tip:=Rect2(p+Vector2(-60,size.y+4),Vector2(186,34))
			panel(tip,Hud.BG)
			center(LABELS[i],tip,15,Hud.WHITE)

func draw_technology():
	var p:Vector2=$Technology.position
	var completed:=branch.completed() if branch else 0
	var total:=branch.total() if branch else Sim.Research.PROJECTS.size()+1
	var waves:=branch.waves if branch else preview_waves
	text("ТЕХНОЛОГИИ   %d / %d"%[completed,total],p+Vector2(0,34),12,Hud.DIM,true)
	for i in Sim.Research.WAVES:
		draw_rect(Rect2(p+Vector2(141+i*10,23),Vector2(7,14)),Hud.CYAN if waves>i else Hud.LINE)
	if not technology_hover or not branch: return
	var area:=Rect2(p+Vector2(-60,size.y+4),Vector2(258,54+completed*21))
	panel(area,Hud.BG)
	text(Hud.FACTION_NAMES[faction],area.position+Vector2(12,21),15,Hud.CYAN,true)
	var row:=0
	for slot in branch.slots:
		if slot not in Sim.Research.PROJECTS: continue
		row+=1
		text(Sim.Research.PANEL[branch.university][slot],area.position+Vector2(12,23+row*21),14,Hud.WHITE)
	var progress:="%d / %d"%[waves,Sim.Research.WAVES]
	var footer:="Волны   "+progress
	if branch.treaty: footer=branch.treaty_title()
	elif completed==total: footer="Все технологии открыты"
	elif branch.remaining.is_empty(): footer=branch.treaty_title()+"   "+progress
	text(footer,area.position+Vector2(12,area.size.y-10),14,Hud.AMBER)

func draw_button(key:String,area:Rect2):
	var hot:=area.has_point(pointer)
	panel(area,Hud.PANEL.lightened(.1) if hot else Hud.PANEL)
	icon(key,area.get_center(),Hud.CYAN if hot else Hud.WHITE)

func _draw():
	if not is_node_ready(): return
	draw_rect(Rect2(Vector2.ZERO,size),Hud.BG)
	draw_line(Vector2(0,size.y),size,Hud.LINE,2)
	chevron($Emblem.get_rect().get_center(),$Emblem.size.y*.5,Hud.CYAN)
	text("STAR COMMAND",$Title.position+Vector2(0,37),20,Hud.WHITE,true)
	var number:=sector_id if branch else preview_sector
	if number:
		var area:Rect2=$Galaxy.get_rect()
		panel(area,Hud.PANEL,Hud.CYAN if area.has_point(pointer) else Hud.LINE)
		center("Сектор  %d"%number,area,16,Hud.CYAN,true)
	draw_resources()
	draw_technology()
	text("%02d:%02d"%[floori(seconds/60.0),seconds%60],$Clock.position+Vector2(0,36),17,Hud.WHITE,true)
	draw_button("audio",$Audio.get_rect())
	draw_button("pause",$Pause.get_rect())
