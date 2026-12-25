extends Node2D
const Sim = preload("mission.gd")


var sim: Sim
var pulses: Array = []
var effects: Texture2D
var atlas: Texture2D
const SECRET_HULLS:=preload("res://assets/textures/secret-flagships.png")
var flagship_model:=0
var shipsc:=preload("res://assets/textures/shipsc.png")
var fleet:=preload("res://assets/textures/fleet.png")
var carriers:=preload("res://assets/textures/carriers.png")
var swivels:=preload("res://assets/textures/swivels.png")
var turrets:=preload("res://assets/textures/turrets.png")
var facilities:=preload("res://assets/textures/facilities.png")
var stations:=preload("res://assets/textures/stations.png")

func uses_sector_art(u:Sim.Unit) -> bool:
	return u.owner==3 and u.sector_row>=0

func sheet_for(u:Sim.Unit) -> Texture2D:
	if flagship_model and u==sim.mother: return SECRET_HULLS
	if uses_sector_art(u): return shipsc
	if Sim.is_facility(u.kind): return facilities
	if u.kind in Sim.STATION_FRAMES: return stations
	if not u.pads.is_empty(): return carriers
	if u.is_turret: return turrets
	if u.kind==Sim.PACK: return solinite
	if u.has_head: return swivels
	if u.kind<44 and not u.is_flagship: return fleet
	return atlas

var minerals: Texture2D
var solinite: Texture2D
var shuttle_sprite: Texture2D
var selection: Texture2D
const WAVES:=preload("res://assets/textures/waves.png")
const SMALL_WAVES:=preload("res://assets/textures/waves-small.png")
var glow: GradientTexture2D
var mini: ImageTexture
const RADAR_SIZE:=Vector2i(120,90)
const UNKNOWN:=Color("000066")
var radar:=Image.create(RADAR_SIZE.x,RADAR_SIZE.y,false,Image.FORMAT_RGB8)
var radar_known:=PackedByteArray()
var terrain_map:Image
var fog_mask:=Image.create(Sim.GRID.x,Sim.GRID.y,false,Image.FORMAT_R8)
var fog_texture:ImageTexture
var variants:=PackedByteArray()
var displayed:=0
var hover: Sim.Unit
var zoom := 1.7

func setup(model:Sim):
	sim = model
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	effects = load("res://assets/textures/projectiles.png")
	atlas = load("res://assets/textures/basic-units.png")
	minerals = load("res://assets/textures/resources.png")
	solinite = load("res://assets/textures/solinite.png")
	shuttle_sprite = load("res://assets/textures/shuttle.png")
	selection = load("res://assets/textures/selection.png")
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
	# Nine SHIPSC groups sit on a permanent 10x10 MAP hull. Keep its palette
	# aligned with the modules, including when a destroyed module exposes it.
	var hull:TileMapLayer
	var banks:Array=sim.data.get("banks",[2,1])
	for i in banks.size():
		var bank:=int(banks[i])
		var special:=i==2
		var source := TileSetAtlasSource.new()
		source.texture = load(("res://assets/textures/MAP%d.png" if special else "res://assets/textures/TERRAIN%d.png")%bank)
		source.texture_region_size = Vector2i(24,24)
		source.use_texture_padding = false
		rocks.tile_set.add_source(source,i+1)
		var width:=30 if special else 45
		for index in (300 if special else 1605): source.create_tile(Vector2i(index%width,floori(float(index)/width)))
	var map := Image.create(160,120,false,Image.FORMAT_RGB8)
	map.fill(Color("071523"))
	for y in 120:
		for x in 160:
			var id := int(sim.data.terrain[y][x])
			if id<0: continue
			if id>=6000:
				if not sim.sector_id: continue
				var layer:=rocks
				# 6225–6244 are gates. Locks in 21/38 reuse 6175–6199 without SHIPSC.
				if sim.data.has("sector_sprites") and (id>=6175 and id<6225 or id>=6250 and id<6300):
					if not hull:
						hull=TileMapLayer.new()
						hull.name="SectorHull"
						hull.tile_set=rocks.tile_set
						hull.material=rocks.material.duplicate()
						hull.material.set_shader_parameter("original_palette",true)
						hull.z_index=-1
						add_child(hull)
					layer=hull
				layer.set_cell(Vector2i(x,y),3,Vector2i((id-6000)%30,floori((id-6000)/30.0)))
				continue
			var idx := id%3000
			if idx>=1000: idx-=445
			var bank := 1 if id<3000 else 2
			rocks.set_cell(Vector2i(x,y),bank,Vector2i(idx%45,floori(idx/45.0)))
			if Vector2i(x,y) in sim.terrain_solid:
				map.set_pixel(x,y,Color("28494f") if int(banks[bank-1])==2 else Color("374c64"))
	terrain_map=map
	radar_known.resize(RADAR_SIZE.x*RADAR_SIZE.y)
	radar.fill(UNKNOWN)
	mini=ImageTexture.create_from_image(radar)
	make_fog()

func make_fog():
	# Stable per-cell variants, independent of combat and resource RNG.
	var rng:=RandomNumberGenerator.new()
	rng.seed=1234567
	variants.resize(Sim.GRID.x*Sim.GRID.y)
	for i in variants.size():
		variants[i]=(rng.randi()%3)*9
		@warning_ignore("integer_division")
		fog_mask.set_pixel(i%Sim.GRID.x,i/Sim.GRID.x,Color((1+variants[i])/255.0,0,0))
	fog_texture=ImageTexture.create_from_image(fog_mask)
	var cover:=Sprite2D.new()
	cover.name="Fog"
	cover.centered=false
	cover.scale=Vector2.ONE*Sim.CELL
	cover.texture=fog_texture
	cover.material=ShaderMaterial.new()
	cover.material.shader=preload("fog.gdshader")
	cover.material.set_shader_parameter("atlas",preload("res://assets/textures/fog.png"))
	add_child(cover)
	refresh_fog()

# CD 0x18B23 and 0x1A6D7 truncate both coordinates onto a 120x90 radar.
func radar_cell(cell:Vector2i) -> Vector2i:
	return Vector2i((Vector2(cell)*0.75).floor()).clamp(Vector2i.ZERO,RADAR_SIZE-Vector2i.ONE)

func on_radar(u:Sim.Unit) -> bool:
	var anchor:=Vector2(u.bounds.position.x,u.bounds.end.y-1)
	var pixel:=radar_cell(Vector2i((anchor/Sim.CELL).floor()))
	return u.owner==0 or radar_known[pixel.y*RADAR_SIZE.x+pixel.x]!=0

func refresh_fog():
	if displayed==sim.discoveries.size(): return
	while displayed<sim.discoveries.size():
		var i:=sim.discoveries[displayed]
		displayed+=1
		@warning_ignore("integer_division")
		var cell:=Vector2i(i%Sim.GRID.x,i/Sim.GRID.x)
		var pixel:=radar_cell(cell)
		radar_known[pixel.y*RADAR_SIZE.x+pixel.x]=1
		radar.set_pixelv(pixel,terrain_map.get_pixelv(cell))
		for offset:Vector2i in [Vector2i.ZERO,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
			var p:=cell+offset
			if not sim.is_explored(p): continue
			var tile:=sim.fog_tile(p)
			if tile: tile+=variants[p.y*Sim.GRID.x+p.x]
			fog_mask.set_pixelv(p,Color(tile/255.0,0,0))
	fog_texture.update(fog_mask)
	mini.update(radar)

func art(u:Sim.Unit) -> Rect2:
	var region := u.frame
	if flagship_model and u==sim.mother:
		return Rect2(46*u.bay_frame,46*(flagship_model-1),46,46)
	if uses_sector_art(u):
		var frame:=u.station_frame
		if u.kind not in Sim.STATION_FRAMES:
			frame=posmod(roundi(u.heading*8/PI),16)
			# CD 0x87A4, 0x88F6, 0x8B97: -2 uses the opposite frame without reflection.
			if u.campaign_tag==-2 and frame>8: frame=16-frame
		return Rect2(Vector2(frame*region.size.x,u.sector_row),region.size)
	if Sim.is_facility(u.kind):
		region.position.y+=u.owner*region.size.y
		return region
	if u.has_head:
		region.position.y+=u.owner*(region.size.y+23)
		if u.kind!=66: region.position.x=46*posmod(roundi(u.heading*8/PI),16)
		return region
	if u.kind in Sim.STATION_FRAMES:
		region.position+=Vector2(u.station_frame*46,u.owner*4*46)
		return region
	if not u.pads.is_empty():
		region.position=Vector2(92*u.hull_frame,sim.data.wings[str(u.kind)][u.owner][0])
		return region
	if u.is_turret:
		var direction:=posmod(roundi(u.heading*8/PI),16)
		return Rect2(direction*46,(u.owner*4+u.kind-50)*46,46,46)
	match u.kind:
		Sim.PACK:
			var frame:=u.hull_frame
			region.position=Vector2(frame%8*46,floori(frame/8.0)*46)
		6:
			region.position.x = region.size.x*u.bay_frame
		_ when u.kind<44 and not u.is_flagship:
			region.position.y+=u.owner*region.size.y
			var frame := roundi(absf(wrapf(u.heading,-PI,PI))*8/PI)
			region.position.x = region.size.x*frame
	return region

func head_art(hull:Rect2,direction:int) -> Rect2:
	return Rect2(46*direction,hull.end.y,46,23)

func draw_head(canvas:CanvasItem,sheet:Texture2D,kind:int,direction:int,hull:Rect2,dest:Rect2,
		clip:=Rect2(),tint:=Color.WHITE):
	if kind not in Sim.HEAD_OFFSETS: return
	var scale_xy:=dest.size/hull.size
	var src:=head_art(hull,direction)
	var rect:=Rect2(dest.position+Sim.HEAD_OFFSETS[kind]*scale_xy,src.size*scale_xy)
	if clip.has_area():
		var visible_rect:=rect.intersection(clip)
		if not visible_rect.has_area(): return
		src.position+=(visible_rect.position-rect.position)/scale_xy
		src.size=visible_rect.size/scale_xy
		rect=visible_rect
	canvas.draw_texture_rect_region(sheet,rect,src,tint)

func draw_deck(canvas:CanvasItem,u:Sim.Unit,dest:Rect2):
	if u.pads.is_empty(): return
	var y:int=sim.data.wings[str(u.kind)][u.owner][1]
	var size:=46 if u.kind==56 else 23
	var ratio:=dest.size/u.frame.size
	for pad in u.pads:
		if pad.deck_frame<0: continue
		var rect:=Rect2(dest.get_center()+(pad.offset-Vector2.ONE*size/2)*ratio,Vector2.ONE*size*ratio)
		canvas.draw_texture_rect_region(carriers,rect,Rect2(pad.deck_frame*size,y,size,size))

func halo(p:Vector2, radius:float, color:Color, intensity:float):
	draw_texture_rect(glow,Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2),false,Color(color,intensity))

func draw_unit(u:Sim.Unit):
	var p := u.pos
	var size := u.frame.size
	var tile := art(u)
	var dest := Rect2(-size*.5,size)
	var sheet:=sheet_for(u)
	var flip := sheet==fleet and wrapf(u.heading,-PI,PI)<0
	draw_set_transform(p,0,Vector2(-1,1) if flip else Vector2.ONE)
	draw_texture_rect_region(sheet,dest,tile)
	draw_head(self,sheet,u.kind,u.head_dir,tile,dest)
	draw_deck(self,u,dest)
	if u.payload: draw_texture_rect_region(sheet_for(u.payload),Rect2(-11,-16,23,23),art(u.payload))
	draw_set_transform(Vector2.ZERO)
	draw_waves(self,u,sim.time)

# Draw after restoring the transform so hull direction never mirrors the sweep.
func draw_waves(canvas:CanvasItem,u:Sim.Unit,now:float):
	for channel in u.wave_start.size():
		var frame:=u.wave_frame(channel,now)
		if frame<0: continue
		var dest:=u.wave_bounds()
		var size:=dest.size.x
		canvas.draw_texture_rect_region(SMALL_WAVES if size==23 else WAVES,dest,
				Rect2(frame*size,channel*size,size,size))

func draw_selection(bounds:Rect2):
	var patch:=Vector2(5,5)
	for corner:Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
		var pos:=bounds.position+corner*(bounds.size-patch)
		draw_texture_rect_region(selection,Rect2(pos,patch),Rect2(corner*patch,patch))

static func mineral_frame(code:int, variant:int, tick:int) -> Rect2:
	var index:=0
	match code:
		102,103: index=(code-102)*48+variant*16+tick%16
		104,105: index=96+(code-104)*24+variant*8+tick%8
		106: index=144+tick%16
	return Rect2(index%16*23,floori(index/16.0)*23,23,23)

func draw_mineral(entry:Sim.Deposit,pos:Vector2):
	var src:=mineral_frame(entry.code,entry.quantity-1,sim.resource_frame(entry))
	draw_texture_rect_region(minerals,Rect2(pos-Vector2(11,11),src.size),src)

func draw_resources():
	for p:Vector2 in sim.resources:
		draw_mineral(sim.resources[p],p)

func draw_shuttle(craft:Sim.Shuttle):
	if craft.cargo and not craft.cargo.fragment:
		draw_mineral(craft.cargo,craft.pos+craft.cargo_offset)
	var frame:=mini(craft.primary,16-craft.primary)
	draw_set_transform(craft.pos,0,Vector2(-1 if craft.primary>8 else 1,1))
	draw_texture_rect_region(shuttle_sprite,Rect2(-11,-11,23,23),Rect2(frame*23,0,23,23))
	draw_set_transform(Vector2.ZERO)
	if craft.cargo and craft.cargo.fragment:
		draw_mineral(craft.cargo,craft.pos+craft.cargo_offset)

func _draw():
	if not sim: return
	refresh_fog()
	var t := sim.time
	draw_resources()
	for gate:Vector2i in sim.gates:
		var p:=sim.nav.get_point_position(gate)
		var offset:=Vector2(0,34 if gate.y==1 else -34) if gate.y in [1,119] else Vector2(30 if gate.x==0 else -30,0)
		halo(p,86,Color("53ff90"),.4+.2*sin(t*4))
		draw_string(ThemeDB.fallback_font,p+offset+Vector2(-12,5),str(sim.gates[gate]),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("89ffc2"))
	for u in sim.units:
		draw_unit(u)
		if sim.battle and (u in sim.battle.targets or u.hp[0]<u.maximum[0]):
			var bar:=Rect2(u.bounds.position+Vector2(2,-5),Vector2(u.frame.size.x-4,3))
			draw_rect(bar,Color("101728"))
			bar.size.x*=float(u.hp[0])/maxi(1,u.maximum[0])
			var tint:=Color("65ffe1") if u.owner==0 else Color("ff856f")
			draw_rect(bar,Color("ffc071") if u.kind==Sim.PACK else tint)
	if sim.battle: sim.battle.draw_effects(self,effects,Vector2.ZERO,1.0)
	for u in sim.units:
		for craft in u.shuttles: draw_shuttle(craft)
	for u in sim.selected: draw_selection(u.bounds)
	for n in range(pulses.size()-1,-1,-1):
		var pulse: Array = pulses[n]
		var k:float = (t-pulse[2])/.7
		if k>1: pulses.remove_at(n)
		else:
			draw_arc(pulse[0],6+28*k,0,TAU,32,Color(pulse[1],1-k),2/zoom,true)
			halo(pulse[0],22,pulse[1],.35*(1-k))
