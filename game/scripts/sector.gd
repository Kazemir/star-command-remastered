extends Node2D
const Sim = preload("mission.gd")


var sim: Sim
var pulses: Array = []
var effects: Texture2D
var atlas: Texture2D
const TERRAN_STRIPS:=[34,35,36,37,38,42,43]
var terran:=preload("res://assets/terran.png")
var turrets:=preload("res://assets/turrets.png")
var stations:=preload("res://assets/stations.png")

func sheet_for(u:Sim.Unit) -> Texture2D:
	if u.kind in Sim.STATION_FRAMES or (u.owner==0 and u.kind==70): return stations
	if u.kind in TERRAN_STRIPS or u.kind in [40,65,69]: return terran
	if u.is_turret: return turrets
	if u.kind==Sim.PACK: return solinite
	if u.kind==0: return patrol
	return atlas

const PATROL_ROWS:={14:0,15:46,20:92,21:115,31:138,32:161,5:184,9:230,10:253,0:276}
var patrol:=preload("res://assets/patrol.png")
var minerals: Texture2D
var solinite: Texture2D
var shuttle_sprite: Texture2D
var selection: Texture2D
var academy_fx: Texture2D
var glow: GradientTexture2D
var mini: ImageTexture
var hover: Sim.Unit
var zoom := 1.7

func setup(model:Sim):
	sim = model
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	effects = load("res://assets/combat.png")
	atlas = load("res://assets/basic-units.png")
	minerals = load("res://assets/resources.png")
	solinite = load("res://assets/solinite.png")
	shuttle_sprite = load("res://assets/shuttle.png")
	selection = load("res://assets/selection.png")
	academy_fx = load("res://assets/academy-fx.png")
	glow = GradientTexture2D.new()
	glow.width = 96
	glow.height = 96
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(.5,.5)
	glow.fill_to = Vector2(1,.5)
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0,.28,.7,1])
	glow.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.42),Color(1,1,1,.06),Color(1,1,1,0)])
	make_grid()
	sim.pulse.connect(func(p,c): pulses.append([p,c,sim.time]))

func make_grid():
	var rocks := TileMapLayer.new()
	rocks.name = "Asteroids"
	rocks.tile_set = TileSet.new()
	rocks.tile_set.tile_size = Vector2i(24,24)
	rocks.material = ShaderMaterial.new()
	rocks.material.shader = preload("rocks.gdshader")
	rocks.z_index = -1
	add_child(rocks)
	for bank in [1,2]:
		var source := TileSetAtlasSource.new()
		source.texture = load("res://assets/TERRAIN%d.png"%bank)
		source.texture_region_size = Vector2i(24,24)
		source.use_texture_padding = false
		rocks.tile_set.add_source(source,bank)
		for index in 1605: source.create_tile(Vector2i(index%45,floori(index/45.0)))
	var map := Image.create(160,120,false,Image.FORMAT_RGB8)
	map.fill(Color("071523"))
	for y in 120:
		for x in 160:
			var id := int(sim.data.terrain[y][x])
			if id<0 or id>=6000: continue # lettering is replaced by localised objectives
			var idx := id%3000
			if idx>=1000: idx-=445
			var bank := 2 if id<3000 else 1
			rocks.set_cell(Vector2i(x,y),bank,Vector2i(idx%45,floori(idx/45.0)))
			if Vector2i(x,y) in sim.terrain_solid:
				map.set_pixel(x,y,Color("28494f") if bank==2 else Color("374c64"))
	mini = ImageTexture.create_from_image(map)

func art(u:Sim.Unit) -> Rect2:
	var region := u.frame
	if u.kind in Sim.STATION_FRAMES:
		region.position+=Vector2(u.station_frame*46,u.owner*4*46)
		return region
	if u.is_turret:
		var direction:=posmod(roundi(u.heading*8/PI),16)
		return Rect2(direction*46,(u.owner*4+u.kind-50)*46,46,46)
	match u.kind:
		Sim.PACK:
			var frame:=(absi(hash(u.pos))%48+int(sim.time*10)*2)%16
			region.position=Vector2(frame%8*46,floori(frame/8.0)*46)
		0: region.position.y=PATROL_ROWS[0]
		6:
			region.position.x = region.size.x*sim.bay_frame
		33,34,35,36,37,38,42,43:
			var frame := roundi(absf(wrapf(u.heading,-PI,PI))*8/PI)
			region.position.x = region.size.x*frame
	return region

func halo(p:Vector2, radius:float, color:Color, intensity:float):
	draw_texture_rect(glow,Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2),false,Color(color,intensity))

func draw_unit(u:Sim.Unit):
	var p := u.pos
	var size := u.frame.size
	var tile := art(u)
	var dest := Rect2(-size*.5,size)
	var sheet:=sheet_for(u)
	if u.kind in PATROL_ROWS:
		sheet=patrol
		tile.position=Vector2(size.x*roundi(absf(wrapf(u.heading,-PI,PI))*8/PI),PATROL_ROWS[u.kind])
	var flip := (u.kind==33 or u.kind in TERRAN_STRIPS or u.kind in PATROL_ROWS) and wrapf(u.heading,-PI,PI)<0
	draw_set_transform(p,0,Vector2(-1,1) if flip else Vector2.ONE)
	draw_texture_rect_region(sheet,dest,tile)
	draw_set_transform(Vector2.ZERO)
	# The original sweep always travels left to right, regardless of heading.
	var fx:=sim.academy_frame(u)
	if fx>=0:
		draw_texture_rect_region(academy_fx,u.bounds,Rect2((fx%8)*46,46 if fx>=8 else 0,46,46))

func draw_selection(bounds:Rect2):
	var patch:=Vector2(5,5)
	for corner:Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
		var pos:=bounds.position+corner*(bounds.size-patch)
		draw_texture_rect_region(selection,Rect2(pos,patch),Rect2(corner*patch,patch))

func mineral_frame(code:int, variant:int, tick:int) -> Rect2:
	var index:=0
	match code:
		102,103: index=(code-102)*48+variant*16+tick%16
		104,105: index=96+(code-104)*24+variant*8+tick%8
		106: index=144+tick%16
	return Rect2(index%16*23,floori(index/16.0)*23,23,23)

func draw_resources():
	var tick:=int(sim.time*10)
	for p:Vector2 in sim.resources:
		var code:int=sim.resources[p]
		var phase:=absi(hash(p))%48
		var pos:Vector2=sim.fragments.get(p,p)
		var src:=mineral_frame(code,sim.amount(code,p)-1,phase+tick*(2 if code==106 else 1))
		draw_texture_rect_region(minerals,Rect2(pos-Vector2(12,12),src.size),src)

func draw_shuttle():
	var angle:=wrapf(sim.shuttle_angle+PI/2,-PI,PI)
	var frame:=roundi(absf(angle)*8/PI)
	draw_set_transform(sim.shuttle,0,Vector2(-1 if angle<0 else 1,1))
	draw_texture_rect_region(shuttle_sprite,Rect2(-11,-11,23,23),Rect2(frame*23,0,23,23))
	draw_set_transform(Vector2.ZERO)
	if sim.cargo:
		var src:=mineral_frame(sim.cargo,sim.amount(sim.cargo,sim.sample)-1,int(sim.time*10))
		draw_texture_rect_region(minerals,Rect2(sim.shuttle-Vector2(12,12)-Vector2.from_angle(sim.shuttle_angle)*9,src.size),src)

func _draw():
	if not sim: return
	var t := sim.time
	draw_resources()
	for u in sim.units:
		draw_unit(u)
		if sim.battle and (u in sim.battle.targets or u.hp[0]<u.maximum[0]):
			var bar:=Rect2(u.bounds.position+Vector2(2,-5),Vector2(u.frame.size.x-4,3))
			draw_rect(bar,Color("101728"))
			bar.size.x*=float(u.hp[0])/maxi(1,u.maximum[0])
			var tint:=Color("65ffe1") if u.owner==0 else Color("ff856f")
			draw_rect(bar,Color("ffc071") if u.kind==Sim.PACK else tint)
	if sim.battle: sim.battle.draw_effects(self,effects,Vector2.ZERO,1.0)
	if sim.flight in [Sim.Flight.OUTBOUND,Sim.Flight.RETURNING]: draw_shuttle()
	for u in sim.selected: draw_selection(u.bounds)
	for n in range(pulses.size()-1,-1,-1):
		var pulse: Array = pulses[n]
		var k:float = (t-pulse[2])/.7
		if k>1: pulses.remove_at(n)
		else:
			draw_arc(pulse[0],6+28*k,0,TAU,32,Color(pulse[1],1-k),2/zoom,true)
			halo(pulse[0],22,pulse[1],.35*(1-k))
