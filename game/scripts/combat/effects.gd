extends RefCounted

# Everything here is visual. It has its own generator, so drawing effects
# never changes the outcome of a battle.
const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
const Shots=preload("shots.gd")
const SPARKS:=preload("res://assets/textures/sparks.png")
const LASER_COLORS:=[Color("33ffff"),Color("ff0066")] # palette 111 and 222
const LASER_ORIGIN:=Vector2(0,-19)
const CARRIERS:=preload("res://assets/textures/carriers.png")

class Beam:
	var start:Vector2
	var shot:Shots.Shot
	var color:Color

	func endpoint() -> Vector2:
		return shot.draw_pos if shot is Shots.Fighter else shot.pos

class Spark:
	var pos:Vector2
	var velocity:Vector2
	var ticks:int
	var frame:=0
	var variant:int

class Transit:
	const ATLAS:=preload("res://assets/textures/transfers.png")
	enum Strip { TELEPORTAL, SWITCHER, FOLD, DROID }
	var first:Rect2
	var second:Rect2
	var strip:Strip
	var launcher:Sim.Unit
	var frame:=1

	func _init(a:Rect2,b:Rect2,kind:Strip):
		strip=kind
		# DOS stores the lower-left anchor, even for differently sized hulls.
		var size:Vector2=Vector2.ONE*[46,46,92,23][kind]
		first=Rect2(Vector2(a.position.x,a.end.y-size.y),size)
		second=Rect2(Vector2(b.position.x,b.end.y-size.y),size)

	func draw(canvas:CanvasItem):
		var src:=Rect2(Vector2(frame*first.size.x,[0,46,92,184][strip]),first.size)
		canvas.draw_texture_rect_region(ATLAS,first,src)
		if launcher: second.position=launcher.bounds.position+Vector2(12,7)
		canvas.draw_texture_rect_region(ATLAS,second,src)

class Flash:
	# Rows follow the projectile strips in tools/prepare_basic.py.
	const SMALL:=39*23+4*46
	const WAKE:=SMALL+26*23+46+2*72
	const LARGE:=WAKE+17*23
	var pos:Vector2
	var frame:=1
	var last:=4
	var row:int
	var size:=23

	func _init(effect:int,point:Vector2):
		pos=point
		if effect>=84:
			size=92
			row=LARGE+(effect-84)*size
		elif effect>=42:
			row=WAKE+(effect-42)*size
			if effect>42: last=5
		elif effect>=27:
			size=72
			row=SMALL+26*23+46+(effect-27)*size
			last=5
		elif effect==26:
			size=46
			row=SMALL+26*23
		else:
			row=SMALL+effect*size
			if effect==8: last=1
			if effect in [10,11,12]: last=2

	func sprite() -> Rect2:
		return Rect2(frame*size,row,size,size)

var rng:=RandomNumberGenerator.new()
var beams:Array[Beam]=[]
var sparks:Array[Spark]=[]
var flashes:Array[Flash]=[]
var transits:Array[Transit]=[]
var destruction:=preload("../destruction.gd").new()

# 0xE84F chooses the beam colour once per simulation tick. The impact
# fragments (0x1F1CF) are visual only and cannot be intercepted themselves.
func laser(origin:Vector2,shot:Shots.Shot):
	var beam:=Beam.new()
	beam.start=origin+LASER_ORIGIN
	beam.shot=shot
	beam.color=LASER_COLORS[rng.randi()%2]
	beams.append(beam)

func scatter_sparks(point:Vector2,channel:=Sim.Wave.SHIELD):
	# Spark strips are red, orange, purple, blue, green.
	var bank:=4 if channel==Sim.Wave.GREEN else channel-Sim.Wave.SHIELD
	for i in 12:
		var spark:=Spark.new()
		spark.pos=point
		var delta:=Vector2(rng.randi_range(-35,34),rng.randi_range(-35,34))
		var speed:=rng.randi_range(4,6)
		var distance:=maxf(absf(delta.x),absf(delta.y))
		spark.ticks=floori(distance/speed)
		spark.velocity=delta*speed/maxf(distance,1.0)
		spark.variant=bank*3+rng.randi()%3
		sparks.append(spark)

func advance_lasers():
	beams.clear()
	for i in range(sparks.size()-1,-1,-1):
		var spark:=sparks[i]
		if spark.ticks==0:
			sparks.remove_at(i)
			continue
		spark.ticks-=1
		spark.pos+=spark.velocity
		spark.frame=(spark.frame+1)%4

func show_transfer(departure:Rect2,arrival:Rect2):
	transits.append(Transit.new(departure,arrival,Transit.Strip.TELEPORTAL))

func show_fold(departure:Rect2,arrival:Rect2):
	transits.append(Transit.new(departure,arrival,Transit.Strip.FOLD))

func show_droid(launcher:Sim.Unit,droid:Sim.Unit):
	var transit:=Transit.new(droid.bounds,launcher.bounds,Transit.Strip.DROID)
	transit.launcher=launcher
	transits.append(transit)

func show_swap(actor:Rect2,other:Rect2):
	transits.append(Transit.new(actor,other,Transit.Strip.SWITCHER))

func advance():
	for i in range(transits.size()-1,-1,-1):
		transits[i].frame+=1
		var limit:=4 if transits[i].strip==Transit.Strip.FOLD else 9
		if transits[i].frame>limit: transits.remove_at(i)
	destruction.advance()
	advance_lasers()
	for f in flashes:
		f.frame+=1
	flashes=flashes.filter(func(f): return f.frame<=f.last)

func draw(canvas:CanvasItem,effects:Texture2D,origin:Vector2,scale_factor:float,pools:Array):
	for pool in pools:
		for shot:Shots.Shot in pool:
			if shot is Shots.Fighter:
				var size:=46 if shot.source.kind==Kind.OMNI_FIGHTER else 23
				var facing:int=shot.draw_heading
				var frame:=mini(facing,16-facing)
				var flip:=Vector2(-1,1) if facing>8 else Vector2.ONE
				canvas.draw_set_transform(origin+shot.draw_pos*scale_factor,0,flip*scale_factor)
				canvas.draw_texture_rect_region(CARRIERS,Rect2(-Vector2.ONE*size/2,Vector2.ONE*size),Rect2(frame*size,shot.row,size,size))
				continue
			var tile:=shot.sprite()
			var flip:=Vector2(-1,1) if shot.mirrored() else Vector2.ONE
			canvas.draw_set_transform(origin+shot.pos*scale_factor,0,flip*scale_factor)
			canvas.draw_texture_rect_region(effects,Rect2(-(tile.size/2).floor(),tile.size),tile)
	canvas.draw_set_transform(origin,0,Vector2.ONE*scale_factor)
	for beam in beams:
		canvas.draw_line(beam.start,beam.endpoint(),beam.color,1.0)
	for spark in sparks:
		canvas.draw_texture_rect_region(SPARKS,Rect2(spark.pos-Vector2(11,11),Vector2(23,23)),
				Rect2(spark.frame*23,spark.variant*23,23,23))
	for transit in transits: transit.draw(canvas)
	destruction.draw(canvas)
	for fx in flashes:
		var tile:=fx.sprite()
		canvas.draw_texture_rect_region(effects,Rect2(fx.pos-(tile.size/2).floor(),tile.size),tile)
