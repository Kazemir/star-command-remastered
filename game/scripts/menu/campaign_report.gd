@tool
extends "menu_canvas.gd"

# CD 0x36C5E and 0x1A1D8. Keep the single commander row and the original
# 120x90 chart. The 260x140 opening fits the inset of the HYPER briefing.
const PANEL:=preload("res://assets/textures/INTCAMP4.png")
const CHART:=preload("res://assets/textures/CAMPMAP.png")
const GREEN:=Color("69e5ae")
const RED:=Color("ff856f")
var previous:=0
var reward:=false
var art:Texture2D=preload("res://assets/textures/HYPER32.png")
var sector_id:=32
var title:=""
var message:=""
var stats:=PackedInt32Array([0,0,0,0,0])
var completed:Array=[]
var visited:Array=[]
var write_failed:=false

func _ready():
	super()
	current="continue"
	for control in get_children():
		control.item_rect_changed.connect(queue_redraw)
	if Engine.is_editor_hint():
		var hq:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/galaxy.json"))["32"]
		title=hq.title
		message=hq.goal

func prepare(sim,campaign,origin:int,is_reward:bool):
	previous=origin
	reward=is_reward
	sector_id=sim.sector_id
	title=sim.briefing.title
	message=sim.data.hints[0].text
	stats=sim.campaign_stats
	completed=sim.completed
	visited=campaign.checkpoint.visited
	write_failed=campaign.write_failed
	art=load("res://assets/textures/HYPER%d.png"%sector_id)
	queue_redraw()

func draw_panel(p:Vector2):
	# Remove the unused lieutenant line. All artwork is scaled uniformly by 2.
	draw_texture_rect_region(PANEL,Rect2(p,Vector2(1136,140)),Rect2(18,39,568,70))
	draw_texture_rect_region(PANEL,Rect2(p+Vector2(0,140),Vector2(1136,416)),Rect2(18,145,568,208))
	var row:=p.y+92
	centered("КОМАНДИР",Rect2(p.x+109,row,217,27),18,PALE)
	for i in 5:
		centered("%03d"%stats[i],Rect2(p.x+413+152*i,row,66,27),19,PALE)
	var map:=p+Vector2(32,180)
	draw_texture_rect(CHART,Rect2(map,Vector2(240,180)),false)
	for id in visited:
		var cell:=Rect2(map+Vector2(id%10,floori(id/10.0))*Vector2(24,18),Vector2(23,17))
		var color:=Color.CYAN if id in completed else Color.GREEN
		if id==sector_id and not reward: color=Color.RED
		draw_rect(cell,color,false,2)
	draw_texture_rect_region(art,Rect2(p+Vector2(386,168),Vector2(520,280)),Rect2(51,19,260,140))
	# Replace the embedded save status with the actual checkpoint state.
	var strip:=Rect2(p+Vector2(50,460),Vector2(614,56))
	draw_rect(strip,Color.BLACK)
	var status:="Прогресс сохранён"
	if reward: status="Сохранение при следующем прыжке"
	elif write_failed: status="Ошибка сохранения на диск"
	elif previous==0: status="Вход в сектор"
	label(status,strip.position+Vector2(12,36),19,RED if write_failed and not reward else GREEN,true)
	var count:="Пройдено   %d / 31"%completed.size()
	centered(count,Rect2(p+Vector2(682,461),Vector2(221,52)),18,PALE)

func _draw():
	if not is_node_ready(): return
	var p:Vector2=$Heading.position.round()
	var heading:="КАМПАНИЯ"
	if reward: heading="ЗАДАНИЕ ВЫПОЛНЕНО"
	elif previous: heading="ГИПЕРПЕРЕХОД     %02d   —   %02d"%[previous,sector_id]
	label(heading,p+Vector2(0,24),17,GREEN if reward else GOLD,true)
	label("%02d   /   %s"%[sector_id,title],p+Vector2(0,73),36,PALE,true)
	draw_panel($Panel.position.round())
	var box:Rect2=$Message.get_rect()
	draw_rect(box,Color("0a1322f5"))
	draw_rect(Rect2(box.position,Vector2(4,box.size.y)),GREEN if reward else GOLD)
	var caption:="ЦЕЛЬ СЕКТОРА"
	if reward: caption="НАГРАДА" if sector_id not in [21,33,36,38,57] else "РЕЗУЛЬТАТ"
	elif sector_id in completed: caption="ЗАДАНИЕ ВЫПОЛНЕНО"
	label(caption,box.position+Vector2(26,31),16,GREEN if reward else GOLD,true)
	draw_multiline_string(font,box.position+Vector2(26,64),message,HORIZONTAL_ALIGNMENT_LEFT,780,20,-1,PALE)
	action_button("continue",$Continue.get_rect(),"Продолжить    Enter")
