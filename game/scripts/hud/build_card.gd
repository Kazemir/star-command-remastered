@tool
extends Control

const Hud=preload("../hud.gd")
const Sim=preload("../mission.gd")
const MINERALS=preload("res://assets/textures/resources.png")

@export_range(0,63) var preview_order:=57:
	set(value):
		preview_order=value
		if Engine.is_editor_hint() and is_node_ready(): preview()

var order:=-1
var rank:=1
var lines:Array=[]
var stats:Dictionary={}
var cost:Array=[]
var stock:Dictionary={}
var recharge:=""
var restriction:=""
var bold:=FontVariation.new()

func _ready():
	bold.base_font=ThemeDB.fallback_font
	bold.variation_embolden=.65
	for control in get_children():
		control.item_rect_changed.connect(queue_redraw)
	if Engine.is_editor_hint() or get_parent()==get_tree().root: preview()

# No running battle or campaign is needed to inspect an order in the editor.
func preview():
	var catalog:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/traits.json"))
	var rows:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/ship_stats.json"))
	var basic:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/basic.json"))
	fill(preview_order,1,catalog,rows,[],basic.costs)
	queue_redraw()

func present(id:int,sim:Sim,catalog:Array,anchor:Vector2):
	var level:=sim.recruit_level(Sim.Research.kind_for(id))
	fill(id,level,catalog,sim.ship_stats,sim.completed,sim.data.costs)
	stock=sim.stock
	recharge="    ·    Пауза   %.1f с"%sim.recharge_after(id)
	restriction=sim.restriction(id)
	position=anchor-size
	show()
	queue_redraw()

func fill(id:int,level:int,catalog:Array,rows:Array,completed:Array,costs:Array):
	order=id
	rank=level
	var kind:=Sim.Research.kind_for(id)
	lines=catalog[kind][6 if id%16==15 else level-1]
	stats=build_stats(id,rows[kind][level-1],completed)
	cost=costs[id]
	size.y=168+lines.size()*22+(0 if stats.is_empty() else 58)

func build_stats(id:int,row:Array,completed:Array) -> Dictionary:
	var slot:=id%16
	var kind:=Sim.Research.kind_for(id)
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
		stats["Дальность"]="∞" if kind==13 and 20 in completed else "%d пкс"%int(row[10])
		if row[13]>0:
			var low:=int(row[13])
			var high:=low+maxi(1,int(row[12]))-1
			stats["Урон щиту"]=str(low) if low==high else "%d–%d"%[low,high]
	return stats

func text(value:String,point:Vector2,px:int,color:Color,heavy:=false):
	draw_string(bold if heavy else ThemeDB.fallback_font,point,value,HORIZONTAL_ALIGNMENT_LEFT,-1,px,color)

func _draw():
	if order<0 or not is_node_ready(): return
	var race:=floori(order/16.0)
	var slot:=order%16
	var box:=Rect2(Vector2.ZERO,size)
	draw_rect(Rect2(Vector2(3,5),size),Color("00000055"))
	draw_rect(box,Color("081522fc"))
	draw_rect(box,Color("38556c"),false,1)
	var src:=Rect2(slot%8*50,128+floori(order/8.0)*40,50,40)
	draw_texture_rect_region(Hud.INDUSTRY,$Icon.get_rect(),src)
	var level:="IV" if rank==4 else "I"
	var category:="Станция"
	if slot in [1,2,3,4,5,6,7]: category="Корабль   ·   %s уровень"%level
	elif slot in [12,13]: category="Дроид   ·   %s уровень"%level
	elif slot==15: category="Способность"
	var heading:Vector2=$Heading.position
	text(Hud.FACTION_NAMES[race]+"    /    "+category,heading+Vector2(0,14),13,Hud.CYAN,true)
	text(Sim.Research.PANEL[58+race][slot],heading+Vector2(0,42),22,Hud.WHITE,true)
	var point:Vector2=$Traits.position+Vector2(0,13)
	for line in lines:
		draw_circle(point+Vector2(4,-16*.34),2.6,Hud.AMBER)
		text(line,point+Vector2(15,0),16,Hud.WHITE)
		point.y+=22
	if not stats.is_empty():
		var bar:Rect2=$Stats.get_rect()
		draw_rect(bar,Hud.PANEL)
		var x:=bar.position.x
		for label in stats:
			text(label,Vector2(x+12,bar.position.y+18),13,Hud.DIM)
			text(stats[label],Vector2(x+12,bar.position.y+41),16,Hud.WHITE,true)
			x+=bar.size.x/stats.size()
	draw_cost()
	var note:=restriction
	var available:=note.is_empty()
	if available:
		if slot==15: note="ЛКМ — выбрать цель "+Sim.Research.PANEL[58+race][slot]
		elif slot in [12,13]: note="ЛКМ — выпустить дроида из "+Sim.Research.PANEL[58+race][11]
		elif Sim.is_unit_order(order): note="ЛКМ — заказать корабль"
		else: note="ЛКМ — выбрать место постройки"
	text(note,$Action.position+Vector2(0,25),15,Hud.CYAN if available else Hud.AMBER,true)

func draw_cost():
	var area:Rect2=$Cost.get_rect()
	var p:=area.position
	var dx:=0
	for i in Sim.MATERIALS.size():
		if cost[i]==0: continue
		var code:int=Sim.MATERIALS[i]
		var src:=Hud.Sector.mineral_frame(code,2,0)
		draw_texture_rect_region(MINERALS,Rect2(p+Vector2(dx,6),Vector2(26,26)),src)
		var missing:bool=stock.has(code) and stock[code]<cost[i]
		text(str(int(cost[i])),p+Vector2(dx+30,25),16,Hud.TINTS[0] if missing else Hud.WHITE,true)
		dx+=64
	var drain:=mini(Sim.CAPACITY,int(cost[5]))
	text("Заряд   %d / 15"%drain+recharge,p+Vector2(137,24),15,Hud.DIM)
	draw_line(Vector2(p.x,area.end.y),area.end,Hud.LINE)
