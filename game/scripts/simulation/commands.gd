extends "component.gd"

# CD 0x2E051 checks the tile beneath the cursor, including partial edges.
func player_unit_at(point:Vector2,tolerance:float) -> Sim.Unit:
	if sim.fog_enabled and not sim.is_explored(Vector2i((point/Sim.CELL).floor())): return null
	var u:=point_unit(point,tolerance)
	return u if u and sim.known_unit(u) else null

func point_unit(point:Vector2, tolerance:float) -> Sim.Unit:
	var closest: Sim.Unit
	var distance := INF
	for u in sim.units:
		var d := point.distance_to(u.pos)
		if (u.bounds.has_point(point) or d < tolerance) and d < distance:
			distance = d
			closest = u
	return closest

# CD 0x2E124, 0x2E822 and 0x2DBA1. The first selected hull speaks
# for the group. One counter covers all races, selections and orders.
enum Reply { SELECT, MOVE, TARGET }
var reply_count:=0
var voice_rng:=RandomNumberGenerator.new()

func respond_to_player(action:Reply):
	if sim.selected.is_empty(): return
	var speaker:=sim.selected[0]
	if speaker.owner!=0 or not speaker.alive or speaker.kind==Kind.PACK: return
	if speaker.kind>=Kind.SCHOOL:
		if action==Reply.SELECT: sim.sound.emit(Fx.SELECT,Vector2.INF)
		return
	var race:=speaker.race
	if speaker.kind==Kind.MOTHERSHIP: race=3 # BASIC starting race, independent of production tab
	var fx:=Fx.VOICE+11*race
	reply_count=(reply_count+1)%11
	if action==Reply.SELECT:
		fx+=3 if reply_count==0 else voice_rng.randi_range(0,2)
	else:
		fx+=7 if reply_count==0 else 4
		# 0x2E752 fixes the special Terran flagship move to fx-109.
		if reply_count!=0 or speaker.kind!=Kind.MOTHERSHIP or action!=Reply.MOVE:
			fx+=voice_rng.randi_range(0,2)
	sim.voice.emit(fx)

func select_unit(u:Sim.Unit, add:bool=false):
	if not add: sim.selected.clear()
	if not u: return
	if add and u in sim.selected: sim.selected.erase(u)
	else:
		if not u.mobile: sim.selected.clear()
		elif not sim.selected.is_empty() and not sim.selected[0].mobile: sim.selected.clear()
		sim.selected.append(u)
	if not add: respond_to_player(Reply.SELECT)

# CD 0x2E1E2 sends command 5 only for a Bomb that is already the whole
# selection, at any interval. Keys select a Bomb without touching it off.
func click_unit(u:Sim.Unit,add:=false):
	var armed:bool=u!=null and not add and u.kind==Kind.BOMB and u.owner==0 and sim.selected.size()==1 and sim.selected[0]==u
	select_unit(u,add)
	if armed: sim.battle.detonate(u)

# A port addition: the CD has no double click. The clicked ship leads.
func select_same(lead:Sim.Unit,view:Rect2,add:=false):
	if not add: sim.selected.clear()
	var ships:=sim.units.filter(func(u): return u!=lead and u.owner==lead.owner and u.kind==lead.kind and view.intersects(u.bounds))
	for u in [lead]+ships:
		if u not in sim.selected: sim.selected.append(u)

func select_box(box:Rect2, add:bool):
	if not add or (not sim.selected.is_empty() and not sim.selected[0].mobile): sim.selected.clear()
	for u in sim.units:
		if u.mobile and box.has_point(u.pos) and u not in sim.selected: sim.selected.append(u)
	if not add: respond_to_player(Reply.SELECT)

func group(scouts:bool):
	if scouts: sim.selected.assign(sim.explorers)
	else: sim.selected.assign([sim.mother])
	respond_to_player(Reply.SELECT)

# Keep selection order for the lead ship and its voice. No DOS slot size cap.
func save_group(slot:int) -> bool:
	var ships:=sim.selected.filter(func(u): return u.mobile)
	if ships.is_empty() and not sim.selected.is_empty(): return false
	sim.control_groups[slot]=ships
	return true

func recall_group(slot:int,add:=false) -> bool:
	var ships:=sim.control_groups[slot]
	if ships.is_empty(): return false
	if not add:
		sim.selected.assign(ships)
	else:
		var seen:={}
		sim.selected=sim.selected.filter(func(u): return u.mobile)
		for u in sim.selected: seen[u]=true
		for u in ships:
			if not seen.has(u): sim.selected.append(u)
	respond_to_player(Reply.SELECT)
	return true

func remove_from_groups(u:Sim.Unit):
	for ships in sim.control_groups: ships.erase(u)

func halt():
	# CD 0x30167 checks ownership before issuing order 7.
	for u in sim.selected:
		if u.owner!=0: continue
		if sim.battle: sim.battle.forget(u)
		u.stop_after_step()
	respond_to_player(Reply.TARGET)

# CD 0xE2A8 accepts a friendly class-3 unit. The loaded droid keeps its
# level and damage, but does not occupy a second cell or acquire targets.
func launcher_order(launcher:Sim.Unit,point:Vector2,droid:Sim.Unit) -> bool:
	var delta:=(point-launcher.pos).abs()
	# CD 0x2DD76 checks a loaded launcher before bypassing the range check.
	var unlimited:=launcher.payload!=null and 20 in sim.completed
	if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point) or (not unlimited and maxf(delta.x,delta.y)>=launcher.stats[10]):
		sim.notice.emit("Вне радиуса Droid Launcher")
		return false
	if not launcher.payload:
		if not droid or droid.owner!=launcher.owner or droid.frame.size!=Vector2(23,23):
			sim.notice.emit("Выбери своего дроида")
			return false
		sim.battle.forget(droid)
		droid.course.clear()
		droid.moving=false
		sim.battle.fx.show_droid(launcher,droid)
		if sim.last_built==droid: sim.last_built=null
		remove_from_groups(droid)
		sim.units.erase(droid)
		launcher.payload=droid
	else:
		var cargo:=launcher.payload
		var grid:=sim.movement.pursuit_grid(cargo.frame.size)
		var dest:=grid.get_point_position(Vector2i(((point-grid.offset)/Sim.CELL).round()).clamp(Vector2i.ZERO,Sim.GRID-Vector2i.ONE))
		var area:=Rect2(dest-cargo.frame.size/2,cargo.frame.size)
		if sim.occupied(area):
			sim.notice.emit("Место занято")
			return false
		launcher.payload=null
		cargo.pos=dest
		sim.units.append(cargo)
		sim.battle.fx.show_droid(launcher,cargo)
	sim.sound.emit(Fx.DROP_DROID,launcher.pos)
	return true

func order(point:Vector2, shift:=false, destinations:Dictionary={}) -> bool:
	var target:=player_unit_at(point,0) if sim.battle else null
	if not issue_order(point,shift,destinations,target): return false
	respond_to_player(Reply.TARGET if target else Reply.MOVE)
	return true

func issue_order(point:Vector2,shift:bool,destinations:Dictionary,enemy:Sim.Unit) -> bool:
	if sim.selected.size()==1 and sim.selected[0].kind==Kind.TELEPORTAL and sim.selected[0].owner==0:
		return transfer(sim.selected[0],enemy)
	if sim.selected.size()==1 and sim.selected[0].kind==Kind.REPAIR_MATRIX and sim.selected[0].owner==0:
		var station:=sim.selected[0]
		if station not in sim.units or not station.alive or sim.finished: return false
		if not Rect2(Vector2.ZERO,Sim.WORLD).has_point(point): return false
		if sim.mother:
			var problem:=sim.construction.payment_issue(47)
			if not problem.is_empty():
				sim.notice.emit(problem)
				return false
			sim.construction.pay(47)
		elif not station.spend_charge(): return false # The duel has no economy.
		sim.battle.launch_station_charge(station,point)
		sim.sound.emit(Fx.ABILITY[2],Vector2.INF)
		return true
	if sim.selected.is_empty() or not sim.selected[0].mobile:
		sim.notice.emit("Выбери корабль или группу")
		return false
	if sim.selected.size()==1 and sim.selected[0].kind==Kind.DROID_LAUNCHER and (sim.selected[0].payload or (enemy and enemy.owner==0 and enemy.frame.size.x==23)):
		return launcher_order(sim.selected[0],point,enemy)
	var group_units:=sim.selected
	if enemy and enemy.kind==Kind.PACK:
		# A mixed box selection may include the unarmed flagship.
		group_units=sim.selected.filter(func(u): return u.kind in Kind.SCOUTS)
		if group_units.is_empty():
			sim.notice.emit("Для раскола солинита выбери разведчика")
			return false
	if enemy and enemy.owner==0 and sim.selected.size()==1:
		var actor:=sim.selected[0]
		if actor.kind==Kind.SWITCHER and enemy!=actor: return switch_places(actor,enemy)
		if actor.kind in Sim.REPAIRS and enemy!=actor: return sim.battle.request_repair(actor,enemy)
	var attack:=enemy!=null and (enemy.owner!=0 or enemy.kind==Kind.TARGET) and (sim.sector_id!=0 or enemy.kind!=Kind.TELEPORTAL)
	if attack:
		group_units=group_units.filter(func(u): return u.can_attack and sim.battle.can_target(u,enemy))
		if group_units.is_empty():
			if sim.selected.any(func(u): return u.can_attack):
				sim.notice.emit("Корабли не могут атаковать эту цель")
				return false
			attack=false
			group_units=sim.selected
	if not attack:
		return sim.movement.move_order(group_units,point,shift,destinations)
	# Keep ships already in range on their current cell. Otherwise the first
	# movement tick reserves a new cell before combat can stop them.
	var approach:Array[Sim.Unit]=[]
	for u in group_units:
		if not shift and sim.battle.in_range(u,enemy):
			u.keep_reserved_step()
		else: approach.append(u)
	for u in group_units:
		# CD 0x17769, like the move orders at 0x1744D and 0x1828B: a new order
		# lets the ship step straight back. A pursuit refresh does not.
		u.previous_cell=Vector2.INF
		sim.battle.focus(u,enemy,shift)
		# Explicit formation slots must survive a change of weapon focus.
		if u in approach and not destinations.has(u):
			if shift: sim.movement.close_in(u,enemy)
			else: sim.movement.head_for(u,sim.movement.attack_goal(u,enemy,sim.battle.order_rng),u.attack_delay)
			u.goal_cell=sim.movement.goal_tile(u)
			approach.erase(u)
	# Preserve the target even when the closest reachable point is the
	# current cell. A shot may cross the wall or the target may move.
	if not approach.is_empty():
		sim.movement.route(approach,enemy.pos,destinations,Sim.Movement.Route.ATTACK)
	sim.pulse.emit(enemy.pos,Color("65ffe1"))
	return true

# CD 0x2DEF0: Ctrl-click on a friendly structure queues command 6.
# 0x180E9 subtracts 200 from shields. No attack, XP or blast damage.
func destroy(u:Sim.Unit):
	if not u or u not in sim.units or not u.is_building or u.owner!=0 or not u.alive: return
	sim.resolve_effect(u,PackedInt32Array([200,0,0,0,0,0,0,0]),-1)

# CD 0xFD6D accepts classes 0, 1, 4 and 5. All of them are 46x46 hulls, so
# both ships stay on the grid. Neither charge nor range matters: the click
# (0x2D855), the order (0x174B3) and the swap (0xFD3A) never test them.
func switch_places(actor:Sim.Unit,other:Sim.Unit) -> bool:
	if other.frame.size!=actor.frame.size or not sim.battle.can_target(actor,other):
		sim.notice.emit("Switcher не меняется местами с этим объектом")
		return false
	sim.battle.forget(actor)
	sim.battle.targets[actor]=other
	try_swap(actor)
	return true

# CD 0xFD84 stops both hulls and retries on every weapon pass until neither
# is between cells. The gun link holds the request, so a new order, a loss
# or a capture cancels it.
func try_swap(actor:Sim.Unit):
	var other:Sim.Unit=sim.battle.targets[actor]
	for u in [actor,other]: u.stop_after_step()
	if actor.moving or other.moving: return
	actor.readiness=mini(Sim.State.READY,actor.stats[8]) # 0xED69
	sim.battle.fx.show_swap(actor.bounds,other.bounds)
	var place:=actor.pos
	actor.pos=other.pos
	other.pos=place
	# 0xFE30 clears every pursuit of either hull. Gun locks and routes stay.
	for hunter in sim.battle.pursuit.keys():
		if sim.battle.pursuit[hunter] in [actor,other]: sim.battle.clear_pursuit(hunter)
	for u in [actor,other]: sim.battle.forget(u)
	if other.is_building: sim.movement.update_routes(other)
	sim.sound.emit(Fx.SWAP,actor.pos)

func transfer(portal:Sim.Unit,u:Sim.Unit) -> bool:
	if not u or not u.mobile: return false
	var dest:=sim.construction.berth(portal,u.frame.size)
	if dest==Vector2.INF:
		sim.notice.emit("Нет места у телепорта")
		return false
	sim.battle.forget(u)
	u.forget_goal()
	u.course.clear()
	u.moving=false
	u.waiting=0
	if u==sim.mother:
		for craft in sim.shuttles:
			if craft.cargo: sim.resources[craft.sample]=craft.cargo
		sim.shuttles.clear()
	var departure:=u.bounds
	u.pos=dest
	sim.battle.fx.show_transfer(departure,u.bounds)
	sim.sound.emit(Fx.DENIED,Vector2.INF)
	return true
