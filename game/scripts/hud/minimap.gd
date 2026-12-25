@tool
extends Control

signal camera_requested(point:Vector2)
signal order_requested(point:Vector2,shift:bool)
signal galaxy_requested

const Sim=preload("../mission.gd")
const Hud=preload("../hud.gd")
const RADAR_SIZE:=Vector2i(120,90)
const UNKNOWN:=Color("000066")
const SPACE:=Color("071523")

@onready var radar:Control=$Radar
var sim:Sim
var image:=Image.create(RADAR_SIZE.x,RADAR_SIZE.y,false,Image.FORMAT_RGB8)
var texture:ImageTexture
var known:=PackedByteArray()
var displayed:=0
var view:=Rect2()
var dragging:=false

func _ready():
	radar.item_rect_changed.connect(queue_redraw)
	known.resize(RADAR_SIZE.x*RADAR_SIZE.y)
	image.fill(UNKNOWN)
	if Engine.is_editor_hint() or get_parent()==get_tree().root:
		# Preview BASIC terrain without starting a mission or reading saves.
		var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/basic.json"))
		image.fill(SPACE)
		for xy in data.blocked:
			var cell:=Vector2i(xy[0],xy[1])
			image.set_pixelv(radar_cell(cell),terrain_color(data,cell))
		view=Rect2(160,160,800,400)
	texture=ImageTexture.create_from_image(image)

func world_at(pointer:Vector2) -> Vector2:
	var bounds:=radar.get_global_rect()
	return (pointer-bounds.position)/bounds.size*Sim.WORLD

func press(e:InputEventMouseButton,campaign:bool) -> bool:
	if not radar.get_global_rect().has_point(e.position): return false
	if e.button_index==MOUSE_BUTTON_LEFT:
		dragging=true
		camera_requested.emit(world_at(e.position))
	elif e.button_index==MOUSE_BUTTON_RIGHT:
		if campaign: galaxy_requested.emit()
		else: order_requested.emit(world_at(e.position),e.shift_pressed)
	return true

func drag(pointer:Vector2):
	if dragging: camera_requested.emit(world_at(pointer))

# CD 0x18B23 and 0x1A6D7 truncate both coordinates onto a 120x90 radar.
func radar_cell(cell:Vector2i) -> Vector2i:
	return Vector2i((Vector2(cell)*0.75).floor()).clamp(Vector2i.ZERO,RADAR_SIZE-Vector2i.ONE)

func on_radar(u:Sim.Unit) -> bool:
	if u.owner==0: return true
	var anchor:=Vector2(u.bounds.position.x,u.bounds.end.y-1)
	var pixel:=radar_cell(Vector2i((anchor/Sim.CELL).floor()))
	return known[pixel.y*RADAR_SIZE.x+pixel.x]!=0

func terrain_color(data:Dictionary,cell:Vector2i) -> Color:
	var id:=int(data.terrain[cell.y][cell.x])
	if id<0 or id>=6000: return SPACE
	var banks:Array=data.get("banks",[2,1])
	return Color("28494f") if int(banks[0 if id<3000 else 1])==2 else Color("374c64")

func present(model:Sim,camera:Rect2):
	var reset:=sim!=model
	if reset:
		sim=model
		known.fill(0)
		image.fill(UNKNOWN)
		displayed=0
	# Several field cells can share one pixel. Preserve discovery order.
	if reset or displayed<sim.discoveries.size():
		while displayed<sim.discoveries.size():
			var i:=sim.discoveries[displayed]
			displayed+=1
			@warning_ignore("integer_division")
			var cell:=Vector2i(i%Sim.GRID.x,i/Sim.GRID.x)
			var pixel:=radar_cell(cell)
			known[pixel.y*RADAR_SIZE.x+pixel.x]=1
			image.set_pixelv(pixel,terrain_color(sim.data,cell) if cell in sim.terrain_solid else SPACE)
		texture.update(image)
	view=camera.intersection(Rect2(Vector2.ZERO,Sim.WORLD))
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	var area:=radar.get_rect()
	draw_rect(Rect2(Vector2.ZERO,size),Hud.LINE,false,1)
	draw_texture_rect(texture,area,false)
	if sim:
		for gate:Vector2i in sim.gates:
			var dot:=area.position+area.size*sim.nav.get_point_position(gate)/Sim.WORLD
			draw_circle(dot,3,Color("65ffa1"))
		for u in sim.units:
			if not u.on_minimap or not on_radar(u): continue
			var p:=area.position+area.size*u.pos/Sim.WORLD
			draw_circle(p,2.2 if u.owner==0 else 1.4,Hud.CYAN if u.owner==0 else Color("eb937c"))
	if view.has_area():
		draw_rect(Rect2(area.position+area.size*view.position/Sim.WORLD,area.size*view.size/Sim.WORLD),Hud.WHITE,false,1.1)
