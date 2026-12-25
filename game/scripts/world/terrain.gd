extends Node2D
const Sim=preload("../mission.gd")

func setup(sim:Sim):
	var rocks:TileMapLayer=$Asteroids
	rocks.tile_set=TileSet.new()
	rocks.tile_set.tile_size=Vector2i(24,24)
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
						add_child(hull)
					layer=hull
				layer.set_cell(Vector2i(x,y),3,Vector2i((id-6000)%30,floori((id-6000)/30.0)))
				continue
			var idx := id%3000
			if idx>=1000: idx-=445
			var bank := 1 if id<3000 else 2
			rocks.set_cell(Vector2i(x,y),bank,Vector2i(idx%45,floori(idx/45.0)))
