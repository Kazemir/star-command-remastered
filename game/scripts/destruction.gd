extends RefCounted

# STARCOM.EXE 1.0, 0x13918 and 0x13B88. The four strips share a
# lower-left anchor even though the last two are smaller.
const Kind=preload("kind.gd")
const LARGE:=preload("res://assets/textures/explosions.png")
const SMALL:=preload("res://assets/textures/explosions-small.png")
const PARTICLES:=preload("res://assets/textures/particles.png")
const PRODUCTION_BANK:=4
const ORDER:=[119,118,120,121]

class Blast:
	var pos:Vector2
	var effect:int
	var delay:int
	var frame:int

	func _init(id:int,anchor:Vector2,wait:int,skip:int):
		effect=id
		delay=wait
		# 0x1F5AF advances the frame before the blit.
		frame=skip+1
		pos=anchor-Vector2(0,size())

	func size() -> int:
		return 64 if effect<120 else 46

class Fragment:
	var pos:Vector2
	var velocity:Vector2
	var endpoint:Vector2
	var ticks:int
	var row:int
	var frame:=1

var blasts:Array[Blast]=[]
var fragments:Array[Fragment]=[]
var rng:=RandomNumberGenerator.new()

func active() -> bool:
	return not blasts.is_empty() or not fragments.is_empty()

# Capture the current sequence length once. Subsequent kills must not postpone a report.
func remaining_ticks() -> int:
	var ticks:=0
	for b in blasts: ticks=maxi(ticks,b.delay+14-b.frame)
	for part in fragments: ticks=maxi(ticks,mini(part.ticks+1,16-part.frame))
	return ticks

func offset(radius:int) -> Vector2:
	return Vector2(rng.randi_range(-radius,radius-1),rng.randi_range(-radius,radius-1))

func scatter(center:Vector2,bank:int):
	# 0x1F0EB. Each axis is pushed away from the origin by 35 pixels.
	for i in 12:
		var part:=Fragment.new()
		var delta:=offset(60)
		delta.x+=35 if delta.x>0 else -35
		delta.y+=35 if delta.y>0 else -35
		var distance:=maxf(absf(delta.x),absf(delta.y))
		var speed:=rng.randi_range(2,5)
		part.velocity=delta*speed/distance
		part.endpoint=center+delta
		part.ticks=floori(distance/speed)
		part.row=bank*6+rng.randi_range(0,5)
		part.pos=center
		fragments.append(part)

# 0x7A04 and 0x7A32 call 0x1F289 at the same anchor. Models 83..88
# use the same motion as debris, independently of the player's colour.
func production(bounds:Rect2):
	# 0x1220C / 0x12254 return lower-left offsets for a 23px sprite.
	var center:=bounds.get_center()
	if bounds.size.x==92: center.x+=1
	if bounds.size.y==92: center.y-=1
	if bounds.size.x==144: center+=Vector2(-1,1)
	for burst in 2: scatter(center,PRODUCTION_BANK)

func group_at(center:Vector2,extra:bool):
	var anchor:=center+Vector2(-32,32)
	if extra: anchor+=offset(40)
	blasts.append(Blast.new(119,anchor,rng.randi_range(0,1) if extra else 0,
			rng.randi_range(0,6) if extra else 0))
	for i in range(1,ORDER.size()):
		var point:=center+Vector2(-32,32)+offset(40 if extra else 20)
		blasts.append(Blast.new(ORDER[i],point,rng.randi_range(2*i,4*i),0))

func spawn(kind:int,owner:int,bounds:Rect2):
	# 0x15849. Solinite scatters pickups. A droid only uses effect 120.
	if kind==Kind.PACK: return
	if bounds.size.x==23:
		blasts.append(Blast.new(120,bounds.position+Vector2(-12,35),0,0))
		return
	var center:=bounds.get_center()
	# The debris origin for class 6 is 12 pixels from the left edge.
	var origin:=center-Vector2(11,0) if bounds.size==Vector2(46,92) else center
	scatter(origin,owner)
	group_at(center,false)
	if bounds.size.x==144:
		for i in 4:
			scatter(center,owner)
			group_at(center,true)

func advance():
	for i in range(blasts.size()-1,-1,-1):
		var b:=blasts[i]
		if b.delay>0:
			b.delay-=1
		else:
			b.frame+=1
			if b.frame>13: blasts.remove_at(i)
	for i in range(fragments.size()-1,-1,-1):
		var part:=fragments[i]
		if part.ticks==0 or part.frame==15:
			fragments.remove_at(i)
			continue
		part.ticks-=1
		part.pos=part.endpoint if part.ticks==0 else part.pos+part.velocity
		part.frame+=1

func draw(canvas:CanvasItem):
	for part in fragments:
		canvas.draw_texture_rect_region(PARTICLES,Rect2(part.pos.floor()-Vector2(11,11),Vector2(23,23)),
				Rect2(part.frame*23,part.row*23,23,23))
	for b in blasts:
		if b.delay>0: continue
		var size:=b.size()
		canvas.draw_texture_rect_region(LARGE if size==64 else SMALL,Rect2(b.pos,Vector2(size,size)),
				Rect2(b.frame*size,(b.effect%2)*size,size,size))
