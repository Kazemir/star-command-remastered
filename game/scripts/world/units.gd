extends Node2D

const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
const LOST:=Color("8f1d2c")
var sim:Sim
var atlas:=preload("res://assets/textures/basic-units.png")
var solinite:=preload("res://assets/textures/solinite.png")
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
	if u.kind==Kind.PACK: return solinite
	if u.has_head: return swivels
	if u.is_ship and not u.is_flagship: return fleet
	return atlas

const WAVES:=preload("res://assets/textures/waves.png")
const SMALL_WAVES:=preload("res://assets/textures/waves-small.png")

func art(u:Sim.Unit) -> Rect2:
	var region := u.frame
	if flagship_model and u==sim.mother:
		return Rect2(46*u.bay_frame,46*(flagship_model-1),46,46)
	if uses_sector_art(u):
		var frame:=u.station_frame
		if u.kind not in Sim.STATION_FRAMES:
			frame=u.facing
			# CD 0x87A4, 0x88F6, 0x8B97: -2 uses the opposite frame without reflection.
			if u.campaign_tag==-2 and frame>8: frame=16-frame
		return Rect2(Vector2(frame*region.size.x,u.sector_row),region.size)
	if Sim.is_facility(u.kind):
		region.position.y+=u.owner*region.size.y
		return region
	if u.has_head:
		region.position.y+=u.owner*(region.size.y+23)
		if u.kind!=Kind.FOLDSPACER: region.position.x=46*u.facing
		return region
	if u.kind in Sim.STATION_FRAMES:
		region.position+=Vector2(u.station_frame*46,u.owner*4*46)
		return region
	if not u.pads.is_empty():
		region.position=Vector2(92*u.hull_frame,sim.data.wings[str(u.kind)][u.owner][0])
		return region
	if u.is_turret:
		var direction:=u.facing
		return Rect2(direction*46,(u.owner*Kind.RACES+u.race)*46,46,46)
	match u.kind:
		Kind.PACK:
			var frame:=u.hull_frame
			region.position=Vector2(frame%8*46,floori(frame/8.0)*46)
		Kind.MOTHERSHIP:
			region.position.x = region.size.x*u.bay_frame
		_ when u.is_ship and not u.is_flagship:
			region.position.y+=u.owner*region.size.y
			var frame := mini(u.facing,16-u.facing)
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
	var size:=46 if u.kind==Kind.OMNI_FIGHTER else 23
	var ratio:=dest.size/u.frame.size
	for pad in u.pads:
		if pad.deck_frame<0: continue
		var rect:=Rect2(dest.get_center()+(pad.offset-Vector2.ONE*size/2)*ratio,Vector2.ONE*size*ratio)
		canvas.draw_texture_rect_region(carriers,rect,Rect2(pad.deck_frame*size,y,size,size))

func draw_unit(u:Sim.Unit):
	var p := u.pos
	var size := u.frame.size
	var tile := art(u)
	var dest := Rect2(-size*.5,size)
	var sheet:=sheet_for(u)
	var flip := sheet==fleet and u.facing>=8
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

func _draw():
	if not sim: return
	for u in sim.units:
		draw_unit(u)
		if u.shows_bar(): draw_bar(u)

# A port addition, the CD shows shields in the side panel only. The dark red
# end is the maximum lost to permanent damage.
func draw_bar(u:Sim.Unit):
	var share:=u.share(Sim.State.System.SHIELD)
	var bar:=Rect2(u.bounds.position+Vector2(2,-5),Vector2(u.frame.size.x-4,3))
	draw_rect(bar,LOST)
	draw_rect(Rect2(bar.position,Vector2(bar.size.x*share.y,3)),Color("101728"))
	var tint:=Color("65ffe1") if u.owner==0 else Color("ff856f")
	draw_rect(Rect2(bar.position,Vector2(bar.size.x*share.x,3)),Color("ffc071") if u.kind==Kind.PACK else tint)
