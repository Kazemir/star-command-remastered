@tool
extends Control

const Hud=preload("../hud.gd")
const Sim=preload("../mission.gd")
const INDUSTRY=Hud.INDUSTRY
# Battle screen art of the CD, columns 0..616 and rows 384..479.
const CONSOLE:=preload("res://assets/textures/console.png")

@export_enum("Компьютроны","Кочевники","Триум","Земляне") var faction:=3:
	set(value):
		faction=value
		queue_redraw()
@export_range(0,15) var charge:=15:
	set(value):
		charge=value
		queue_redraw()

@onready var races:=[$Race0,$Race1,$Race2,$Race3]
@onready var orders:Control=$Orders
var buttons:Dictionary={}
var hovered:=-1
var race_hover:=-1
var charge_hover:=false
var placing:=-1
var cooldown:=0.0
var period:=0.0
var unlocked:=0xffff
var available:=0xffff
var open_races:=0xf
var blocked:=0
var grid:ImageTexture
var bold:=FontVariation.new()

func _ready():
	bold.base_font=ThemeDB.fallback_font
	bold.variation_embolden=.65
	# CD 0x35632 covers an icon with a checkerboard. Two units keep it even
	# in a scaled window.
	var pattern:=Image.create(4,4,false,Image.FORMAT_RGBA8)
	for y in 4:
		for x in 4: pattern.set_pixel(x,y,Color("08131f",.85 if (x>>1)+(y>>1)&1 else .25))
	grid=ImageTexture.create_from_image(pattern)
	texture_repeat=CanvasItem.TEXTURE_REPEAT_ENABLED
	for control in get_children()+orders.get_children():
		control.item_rect_changed.connect(queue_redraw)

func order_rect(slot:int) -> Rect2:
	var rect:Rect2=orders.get_child(slot).get_rect()
	rect.position+=orders.position
	return rect

# The HUD routes clicks in viewport coordinates, including when a modal blocks play.
func update_state(sim:Sim,race:int,order:int,pointer:Vector2):
	faction=race
	charge=sim.production
	cooldown=sim.construction.cooldown()
	period=sim.construction.charge_period()*Sim.STEP_DT
	placing=order
	hovered=-1
	race_hover=-1
	charge_hover=$Charge.get_rect().has_point(pointer-position)
	buttons.clear()
	for i in races.size():
		var box:Rect2=races[i].get_rect()
		box.position+=position
		buttons["race"+str(i)]=box
		if box.has_point(pointer): race_hover=i
	open_races=0
	for i in 4: open_races|=int(sim.construction.unlocked(i*16))<<i
	unlocked=0
	available=0
	blocked=0
	for slot in 16:
		var id:=race*16+slot
		var rect:=order_rect(slot)
		rect.position+=position
		buttons["make"+str(id)]=rect
		if rect.has_point(pointer): hovered=id
		if sim.construction.unlocked(id):
			unlocked|=1<<slot
			if not sim.construction.requirement(id).is_empty(): blocked|=1<<slot
			if sim.construction.restriction(id).is_empty(): available|=1<<slot
	queue_redraw()

func caption(value:String,area:Rect2,px:int,color:Color,outline:=0):
	var baseline:=Vector2(area.position.x,area.get_center().y+px*.34)
	if outline: draw_string_outline(bold,baseline,value,HORIZONTAL_ALIGNMENT_CENTER,area.size.x,px,outline,Color("08131f"))
	draw_string(bold,baseline,value,HORIZONTAL_ALIGNMENT_CENTER,area.size.x,px,color)

# CD 0x6071..0x60EB: the chosen race is bright, a race whose base may be
# built is coloured, a closed one is grey.
func race_look(i:int) -> int:
	return 2 if i==faction else open_races>>i&1

func _draw():
	if not is_node_ready(): return
	draw_texture_rect(CONSOLE,Rect2(Vector2.ZERO,size),false)
	# The top four rows of the lamp frame lie under the gauges on the CD.
	var frame:=Rect2((charge%4)*100,452+floori(charge/4.0)*100,100,96)
	draw_texture_rect_region(INDUSTRY,$Charge.get_rect(),frame)
	# Close the edge that continues into those gauges in the original art.
	draw_line(Vector2(size.x*.03,.6),Vector2(size.x*.22,.6),Color("c4c4c4"),1.2)
	var ready:=charge==Sim.CAPACITY
	caption("ГОТОВО" if ready else "%.1f с"%cooldown,$Cooldown.get_rect(),15,Hud.WHITE,5)
	for i in races.size():
		var box:Rect2=races[i].get_rect()
		draw_texture_rect_region(INDUSTRY,box,Rect2(race_look(i)*36,i*32,36,32))
		if i==race_hover: draw_rect(box,Hud.CYAN,false,2)
	for slot in 16:
		var id:=faction*16+slot
		var rect:=order_rect(slot)
		var hot:=hovered==id
		var known:=unlocked & (1<<slot)
		var src:=Rect2(slot%8*50,128+floori(id/8.0)*40,50,40)
		# The CD leaves a closed slot empty. The port shows what will be there.
		draw_texture_rect_region(INDUSTRY,rect,src,Color.WHITE if known else Color(.62,.66,.72,.75 if hot else .45))
		if blocked & (1<<slot): draw_texture_rect(grid,rect.grow(-1),true)
		if available & (1<<slot):
			draw_rect(Rect2(rect.position.x,rect.end.y-3,rect.size.x,3),Hud.CYAN)
		if hot or placing==id: draw_rect(rect,Hud.AMBER if hot else Hud.CYAN,false,2)
	if race_hover>=0:
		draw_tip($FactionTip.get_rect(),Hud.FACTION_NAMES[race_hover])
	elif charge_hover:
		draw_tip($ChargeTip.get_rect(),"Производство   %d / 15     +1 за %.2f с"%[charge,period])

func draw_tip(area:Rect2,value:String):
	draw_rect(area,Hud.BG)
	draw_rect(area,Hud.LINE,false,1)
	caption(value,area,16,Hud.CYAN)
