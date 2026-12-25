extends RefCounted

# CD 0x36C5E and 0x1A1D8. Keep the single commander row and the original
# 120x90 chart. The 260x140 opening fits the inset of the HYPER briefing.
const PANEL:=preload("res://assets/textures/INTCAMP4.png")
const CHART:=preload("res://assets/textures/CAMPMAP.png")
const GREEN:=Color("69e5ae")
const RED:=Color("ff856f")
var previous:=0
var reward:=false
var art:Texture2D

func prepare(number:int,origin:int,completed:bool):
	previous=origin
	reward=completed
	art=load("res://assets/textures/HYPER%d.png"%number)

func draw_panel(menu,p:Vector2,sim,visited:Array):
	# Remove the unused lieutenant line. All artwork is scaled uniformly by 2.
	menu.draw_texture_rect_region(PANEL,Rect2(p,Vector2(1136,140)),Rect2(18,39,568,70))
	menu.draw_texture_rect_region(PANEL,Rect2(p+Vector2(0,140),Vector2(1136,416)),Rect2(18,145,568,208))
	var row:=p.y+92
	menu.centered("КОМАНДИР",Rect2(p.x+109,row,217,27),18,menu.PALE)
	for i in 5:
		menu.centered("%03d"%sim.campaign_stats[i],Rect2(p.x+413+152*i,row,66,27),19,menu.PALE)
	var map:=p+Vector2(32,180)
	menu.draw_texture_rect(CHART,Rect2(map,Vector2(240,180)),false)
	for id in visited:
		var cell:=Rect2(map+Vector2(id%10,floori(id/10.0))*Vector2(24,18),Vector2(23,17))
		var color:=Color.CYAN if id in sim.completed else Color.GREEN
		if id==sim.sector_id and not reward: color=Color.RED
		menu.draw_rect(cell,color,false,2)
	menu.draw_texture_rect_region(art,Rect2(p+Vector2(386,168),Vector2(520,280)),Rect2(51,19,260,140))
	# Replace the embedded save status with the actual checkpoint state.
	var strip:=Rect2(p+Vector2(50,460),Vector2(614,56))
	menu.draw_rect(strip,Color.BLACK)
	var status:="Прогресс сохранён"
	if reward: status="Сохранение при следующем прыжке"
	elif menu.app.campaign.write_failed: status="Ошибка сохранения на диск"
	elif previous==0: status="Вход в сектор"
	menu.label(status,strip.position+Vector2(12,36),19,RED if menu.app.campaign.write_failed and not reward else GREEN,true)
	var count:="Пройдено   %d / 31"%sim.completed.size()
	menu.centered(count,Rect2(p+Vector2(682,461),Vector2(221,52)),18,menu.PALE)

func render(menu,size:Vector2):
	var sim=menu.app.sim
	var p:=((size-Vector2(1136,800))*.5).round()
	var heading:="КАМПАНИЯ"
	if reward: heading="ЗАДАНИЕ ВЫПОЛНЕНО"
	elif previous: heading="ГИПЕРПЕРЕХОД     %02d   →   %02d"%[previous,sim.sector_id]
	menu.label(heading,p+Vector2(0,24),17,GREEN if reward else menu.GOLD,true)
	menu.label("%02d   /   %s"%[sim.sector_id,sim.briefing.title],p+Vector2(0,73),36,menu.PALE,true)
	draw_panel(menu,p+Vector2(0,103),sim,menu.app.campaign.checkpoint.visited)
	menu.draw_rect(Rect2(p+Vector2(0,684),Vector2(1136,116)),Color("0a1322f5"))
	menu.draw_rect(Rect2(p+Vector2(0,684),Vector2(4,116)),GREEN if reward else menu.GOLD)
	var label:="ЦЕЛЬ СЕКТОРА"
	if reward: label="НАГРАДА" if sim.sector_id not in [21,33,36,38,57] else "РЕЗУЛЬТАТ"
	elif sim.sector_id in sim.completed: label="ЗАДАНИЕ ВЫПОЛНЕНО"
	menu.label(label,p+Vector2(26,715),16,GREEN if reward else menu.GOLD,true)
	menu.draw_multiline_string(menu.font,p+Vector2(26,748),sim.data.hints[0].text,HORIZONTAL_ALIGNMENT_LEFT,780,20,-1,menu.PALE)
	menu.action_button("continue",Rect2(p+Vector2(832,713),Vector2(278,58)),"Продолжить    Enter")
