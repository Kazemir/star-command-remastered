extends Sprite2D

const Sim=preload("../mission.gd")
var sim:Sim
var fog_mask:=Image.create(Sim.GRID.x,Sim.GRID.y,false,Image.FORMAT_R8)
var fog_texture:ImageTexture
var variants:=PackedByteArray()
var displayed:=0

func setup(model:Sim):
	sim=model
	scale=Vector2.ONE*Sim.CELL
	# Stable per-cell variants, independent of combat and resource RNG.
	var rng:=RandomNumberGenerator.new()
	rng.seed=1234567
	variants.resize(Sim.GRID.x*Sim.GRID.y)
	for i in variants.size():
		variants[i]=(rng.randi()%3)*9
		@warning_ignore("integer_division")
		fog_mask.set_pixel(i%Sim.GRID.x,i/Sim.GRID.x,Color((1+variants[i])/255.0,0,0))
	fog_texture=ImageTexture.create_from_image(fog_mask)
	texture=fog_texture
	refresh_fog()

func refresh_fog():
	if displayed==sim.discoveries.size(): return
	while displayed<sim.discoveries.size():
		var i:=sim.discoveries[displayed]
		displayed+=1
		@warning_ignore("integer_division")
		var cell:=Vector2i(i%Sim.GRID.x,i/Sim.GRID.x)
		for offset:Vector2i in [Vector2i.ZERO,Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]:
			var p:=cell+offset
			if not sim.is_explored(p): continue
			var tile:=sim.fog_tile(p)
			if tile: tile+=variants[p.y*Sim.GRID.x+p.x]
			fog_mask.set_pixelv(p,Color(tile/255.0,0,0))
	fog_texture.update(fog_mask)
