extends "component.gd"

const DOORS:=[Vector2i(0,-4),Vector2i(1,-4),Vector2i(2,-4),Vector2i(2,-3),
	Vector2i(2,-2),Vector2i(2,-1),Vector2i(2,0),Vector2i(2,1),
	Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),
	Vector2i(-1,-1),Vector2i(-1,-2),Vector2i(-1,-3),Vector2i(-1,-4)]
# CD 0x12276 (player) and 0x12D62 (AI) scan clockwise from the middle of the north wall.
# The carrier scan stops after 32 checks, partway along the top edge.
static func base_doors(left:int) -> Array[Vector2i]:
	var doors:Array[Vector2i]=[]
	for x in range(2,6): doors.append(Vector2i(x,-6))
	for y in range(-6,2): doors.append(Vector2i(6,y))
	for x in range(6,left,-1): doors.append(Vector2i(x,2))
	for y in range(2,-6,-1): doors.append(Vector2i(left,y))
	for x in range(left,left+2): doors.append(Vector2i(x,-6))
	if left==-2: doors.append_array([Vector2i(0,-6),Vector2i(1,-6)])
	return doors

static var ship_doors:=base_doors(-2)
static var carrier_doors:=base_doors(-4)

# CD 0x12D62, after the production order has been paid for.
func release_droid(factory:Sim.Unit,command:int) -> Sim.Unit:
	if factory not in sim.units or factory.kind not in Kind.FACTORIES or command not in [12,13]: return null
	var race:=factory.race
	var kind:=Sim.Research.kind_for(race*16+command)
	var point:=droid_exit(factory)
	if point==Vector2.INF: return null
	return produce(kind,factory.owner,point,Sim.Research.PANEL[Kind.SCHOOL+race][command])

func droid_exit(factory:Sim.Unit) -> Vector2:
	return factory_exit(factory,Vector2(23,23))

func factory_exit(factory:Sim.Unit,size:Vector2) -> Vector2:
	var grid:=sim.movement.pursuit_grid(size)
	var doors:=DOORS if size.x==23 else (carrier_doors if size.x==92 else ship_doors)
	# CD offsets use the lower left cell. A 144 px base starts one
	# pixel above the first occupied row. The path grid uses top left.
	var anchor:=Vector2i((factory.hull_anchor()/Sim.CELL).floor())
	anchor.y-=roundi(size.y/23)-1
	for delta in doors:
		var c:Vector2i=anchor+delta
		if not grid.is_in_boundsv(c) or grid.is_point_solid(c): continue
		var point:=grid.get_point_position(c)
		var hull:=Rect2(point-size/2,size)
		if sim.units.any(func(v): return v.reserved.intersects(hull)): continue
		return point
	return Vector2.INF

# CD 0x7D32: creation signals the owner's flagship. Map records and
# simulator fixtures use spawn directly, without a production order.
func produce(kind:int,owner:int,pos:Vector2,label:String) -> Sim.Unit:
	var u:=sim.spawn(kind,owner,pos,label,[],sim.recruit_level(kind) if owner==0 else 1)
	if sim.sector_id and owner==0 and kind!=Kind.PACK: sim.campaign_stats[3 if u.is_ship else 4]+=1
	if kind!=Kind.PACK: sim.battle.fx.destruction.production(u.bounds)
	if sim.mother and sim.mother.alive and sim.mother.owner==owner: sim.bay_goal=Sim.BAY_FULL
	return u

# CD 0x16A7E, 0x16B69. Strictly greater than 36 minus four per base.
func charge_period() -> int:
	var period:=31 if 77 in sim.completed else 37 # CD 0x16BE6, counter > 30 - 4*bases
	for kind in range(Kind.BASE,Kind.BASE+Kind.RACES):
		if sim.owned(kind): period-=4
	return period

func recharge_after(id:int) -> float:
	var drain:=mini(Sim.CAPACITY,int(sim.data.costs[id][5]))
	var new_base:=id%16==0 and not sim.owned(Kind.BASE+floori(id/16.0))
	return drain*(charge_period()-(4 if new_base else 0))*Sim.STEP_DT

func cooldown() -> float:
	return maxf(0,((Sim.CAPACITY-sim.production)*charge_period()-sim.charge_ticks)*Sim.STEP_DT)

func charge():
	if sim.production>=Sim.CAPACITY: return
	sim.charge_ticks+=1
	if sim.charge_ticks>=charge_period():
		sim.charge_ticks=0
		sim.production+=1

func unlocked(id:int) -> bool:
	return id>=0 and id<64 and id%16 in sim.research[Kind.SCHOOL+floori(id/16.0)].slots

func restriction(id:int) -> String:
	var problem:=requirement(id)
	return payment_issue(id) if problem.is_empty() else problem

# CD 0x2E906..0x2F172, the same rules as the grid at 0x62D2. Ships come from
# the main base, buildings from the flagship. The base, the droid factory and
# the ability station stand once.
func requirement(id:int) -> String:
	if not unlocked(id):
		if id>=0 and id<64 and id%16==0:
			for branch:Sim.Research in sim.research.values():
				if branch.next_university==Kind.SCHOOL+floori(id/16.0):
					return "Получи договор у "+Sim.Research.PANEL[branch.university][8]+" на 50-й волне"
		return "Технология закрыта"
	var race:=floori(id/16.0)
	match id%16:
		0: if sim.owned(Kind.BASE+race): return "База уже построена"
		1,2,3,4,5,6,7: if not sim.owned(Kind.BASE+race): return "Сначала построй базу этой расы"
		11: if sim.owned(Kind.FACTORY+race): return Sim.Research.PANEL[Kind.SCHOOL+race][11]+": уже построено"
		12,13: if not sim.owned(Kind.FACTORY+race): return "Сначала построй "+Sim.Research.PANEL[Kind.SCHOOL+race][11]
		14: if sim.owned(Kind.STATION+race): return Sim.Research.PANEL[Kind.SCHOOL+race][14]+": уже построено"
		15: if not sim.owned(Kind.STATION+race): return "Сначала построй "+Sim.Research.PANEL[Kind.SCHOOL+race][14]
	return ""

func payment_issue(id:int) -> String:
	for i in Sim.MATERIALS.size():
		if sim.stock[Sim.MATERIALS[i]]<sim.data.costs[id][i]: return "Недостаточно ресурсов"
	if sim.production<Sim.CAPACITY: return "До готовности %.1f с"%cooldown()
	return ""

# CD 0x2EDFC and 0x5AB9 center the 20x15 viewport once, at order entry.
# The cursor is confined, but the building may extend beyond the viewport.
const BUILD_VIEW:=Vector2i(20,15)

func build_window() -> Rect2i:
	var origin:=sim.cell_at(sim.mother.pos)-Vector2i(9,7)
	return Rect2i(origin.clamp(Vector2i.ZERO,Sim.GRID-BUILD_VIEW),BUILD_VIEW)

func placement_issue(id:int,point:Vector2,window:=Rect2i()) -> String:
	if id%16!=15:
		if not window.has_area(): window=build_window()
		if not window.has_point(Vector2i((point/Sim.CELL).floor())):
			return "За пределами зоны строительства"
	return site_issue(site(id,point))

func site(id:int,point:Vector2) -> Rect2:
	var frame:Array=sim.data.sprites[str(Sim.Research.kind_for(id))]
	var size:=Vector2(frame[1],frame[2])
	# CD 0x2D6A6 dispatches from the clicked tile to a lower-left anchor.
	var anchor:=(point/Sim.CELL).floor()
	if size.x==144: anchor+=Vector2(-2,2)
	elif size.x==92: anchor+=Vector2(-1,1)
	elif size.y==92: anchor.y+=1
	return Rect2(anchor*Sim.CELL+Vector2(0,23-size.y),size)

func site_issue(area:Rect2) -> String:
	# CD 0xC278 and 0x84FC check occupied and unexplored cells separately.
	# The 144px sprite starts one pixel above its six rows of terrain.
	var tiles:=Rect2i(Vector2i((area.position/Sim.CELL).round()),Vector2i((area.size/Sim.CELL).round()))
	if not Rect2i(Vector2i.ZERO,Sim.GRID).encloses(tiles): return "За пределами карты"
	for y in range(tiles.position.y,tiles.end.y):
		for x in range(tiles.position.x,tiles.end.x):
			var cell:=Vector2i(x,y)
			if not sim.is_explored(cell): return "Сначала разведай всю площадку"
			if cell in sim.terrain_solid: return "Место занято"
	for u in sim.units:
		if area.intersects(u.reserved): return "Место занято"
	return ""

func berth(station:Sim.Unit,size:=Sim.SHIP) -> Vector2:
	if size!=Sim.SHIP:
		var grid:=sim.movement.pursuit_grid(size)
		var center:=Vector2i(((station.pos-grid.offset)/Sim.CELL).round())
		var reach:=Vector2i(((station.frame.size+size)/(2*Sim.CELL)).ceil())
		for y in range(-reach.y,reach.y+1):
			for x in range(-reach.x,reach.x+1):
				if absi(x)!=reach.x and absi(y)!=reach.y: continue
				var cell:=center+Vector2i(x,y)
				if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell): continue
				var point:=grid.get_point_position(cell)
				if not sim.occupied(Rect2(point-size/2,size)): return point
		return Vector2.INF
	var radius:=roundi(station.frame.size.x/48.0)+1
	for y in range(-radius,radius+1):
		for x in range(-radius,radius+1):
			if maxi(absi(x),absi(y))!=radius: continue
			var c:=sim.cell_at(station.pos)+Vector2i(x,y)
			if not sim.nav.is_in_boundsv(c) or sim.nav.is_point_solid(c): continue
			var pos:=sim.nav.get_point_position(c)
			if not sim.occupied(Rect2(pos-Sim.SHIP/2,Sim.SHIP)): return pos
	return Vector2.INF

func pay(id:int):
	var cost:Array=sim.data.costs[id]
	for i in Sim.MATERIALS.size(): sim.stock[Sim.MATERIALS[i]]-=int(cost[i])
	sim.production=maxi(0,sim.production-int(cost[5]))
	sim.charge_ticks=0

func build(id:int,point:=Vector2.ZERO,window:=Rect2i()) -> bool:
	var problem:=restriction(id)
	var pos:=Vector2.ZERO
	if problem.is_empty():
		if id%16==15 and id!=15:
			if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point): return false
		elif id%16 in [12,13]:
			pos=Vector2.INF
			for factory in sim.units:
				if factory.kind!=Kind.FACTORY+floori(id/16.0) or factory.owner!=0: continue
				pos=droid_exit(factory)
				if pos!=Vector2.INF: break
			if pos==Vector2.INF: problem="Нет свободного выхода из "+Sim.Research.PANEL[Kind.SCHOOL+floori(id/16.0)][11]
		elif Sim.is_unit_order(id):
			var sprite:Array=sim.data.sprites[str(Sim.Research.kind_for(id))]
			pos=factory_exit(sim.owned(Kind.BASE+floori(id/16.0)),Vector2(sprite[1],sprite[2]))
			if pos==Vector2.INF: problem="Нет свободного выхода с базы"
		else:
			problem=placement_issue(id,point,window)
			pos=site(id,point).get_center()
	if not problem.is_empty():
		sim.notice.emit(problem)
		return false
	pay(id)
	var race:=Kind.SCHOOL+floori(id/16.0)
	if id==15:
		var station:=sim.owned(Kind.FOLDSPACER)
		var departure:=station.bounds
		station.pos=pos
		sim.movement.update_routes(station)
		sim.battle.fx.show_fold(departure,station.bounds)
		sim.sound.emit(Fx.ABILITY[0],Vector2.INF)
		return true
	if id%16==15:
		sim.battle.launch_station_charge(sim.owned(Sim.Research.kind_for(id)),point)
		sim.sound.emit(Fx.ABILITY[race-58],Vector2.INF)
		return true
	sim.last_built=produce(Sim.Research.kind_for(id),0,pos,Sim.Research.PANEL[race][id%16])
	if sim.last_built.kind in Kind.SCOUTS: sim.explorers.append(sim.last_built)
	if not Sim.is_unit_order(id):
		if id%16==0:
			for slot in Sim.Research.START:
				if slot not in sim.research[race].slots: sim.research[race].slots.append(slot)
		sim.movement.update_routes(sim.last_built)
	# CD 0x179CC.
	sim.sound.emit(Fx.UNIT_BUILT if Sim.is_unit_order(id) else Fx.STATION_BUILT,Vector2.INF)
	return true
