extends "suite.gd"
# Routes, traffic, landing and approaches to buildings.

func test_close_attack():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.terrain_solid.clear()
	var scout:=sim.explorers[0]
	sim.units.assign([scout])
	scout.pos=Vector2(503,480)
	var enemy:=sim.spawn(33,2,scout.pos+Vector2(96,0),"Explorer")
	sim.paths.rebuild()
	sim.commands.select_unit(scout)
	check(sim.commands.order(enemy.pos) and scout.attack_delay==0 and scout.course.is_empty(),"ordinary attack holds position at 96 px")
	check(sim.commands.order(enemy.pos,true) and scout.attack_delay==0 and not scout.convoy and not scout.course.is_empty(),"Shift attack closes inside range without forming a column")
	scout.readiness=Mission.State.READY
	scout.heading=PI/2
	sim.movement.move_ship(scout)
	sim.battle.update()
	check(sim.battle.shots.any(func(s): return s.source==scout and s.target==enemy) and scout.moving,"fire at selected target while closing")
	for tick in 80:
		sim.movement.move_ship(scout)
		sim.battle.follow(scout)
	check(enemy.pos-scout.pos==Vector2(48,0) and not scout.moving,"two 46 px hulls stop on adjacent footprints")
	# 0xB6D5 makes the ship's own tile the goal after 100 blocked ticks, so
	# even one cell of displacement leaves the target two cells away.
	for tick in 100:
		sim.movement.move_ship(scout)
		if not scout.under_way: break
	check(not scout.under_way and sim.battle.pursuit.get(scout)==enemy,"close attack gives up the step and keeps the target")
	enemy.pos.x+=24
	for tick in 900:
		sim.battle.guide_pursuit(scout)
		sim.movement.move_ship(scout)
	check(enemy.pos-scout.pos==Vector2(48,0),"close attack follows a displaced target")
	check(sim.commands.order(enemy.pos) and scout.course.is_empty() and not scout.close_attack,"plain attack cancels closing")
	sim.commands.order(enemy.pos,true)
	sim.commands.halt()
	check(not scout.close_attack and not sim.battle.pursuit.has(scout),"halt cancels close attack")
	for y in Mission.GRID.y: sim.terrain_solid[Vector2i(sim.cell_at(scout.pos).x+2,y)]=true
	sim.paths.rebuild()
	check(sim.commands.order(enemy.pos,true) and not scout.moving and sim.battle.acquire(scout)==enemy,"blocked approach retains firing target")
	sim.terrain_solid.clear()
	sim.paths.rebuild()
	sim.commands.order(enemy.pos,true)
	sim.units.erase(enemy)
	sim.battle.follow(scout)
	check(not scout.close_attack and scout.course.is_empty(),"lost target stops closing")

func test_halt_ownership():
	var sim:=Mission.new()
	var friend:=sim.explorers[0]
	var enemy:=sim.spawn(9,3,Vector2(100,100),"ComDroid")
	for ship in [friend,enemy]:
		ship.course.append(ship.pos+Vector2(24,0))
		ship.moving=true
		sim.battle.focus(ship,friend if ship==enemy else enemy)
	enemy.cooling=true
	sim.commands.select_unit(enemy)
	sim.commands.halt()
	check(sim.selected==[enemy] and enemy.moving and enemy.cooling,"inspect enemy without stopping or resetting fire")
	sim.selected.append(friend)
	sim.commands.halt()
	check(sim.battle.pursuit.get(enemy)==friend and enemy.course.size()==1 and enemy.moving,"halt leaves hostile pursuit intact")
	check(not sim.battle.pursuit.has(friend) and friend.course.size()==1 and friend.moving,"halt keeps the committed friendly step")
	var stop:=friend.committed_pos
	for tick in 12: sim.movement.move_ship(friend)
	check(friend.pos==stop and not friend.moving and friend.course.is_empty(),"halt ends on the reserved cell")

func test_landing_plan():
	var field:=Mission.new()
	var direct:=Mission.Formation.LandingPlan.new(field.nav,false)
	var indexed:=Mission.Formation.LandingPlan.new(field.nav,true)
	var valid:=true
	for anchor in [Vector2i.ZERO,Vector2i(74,49),Mission.GRID-Vector2i.ONE]:
		var origin:=field.nav.get_point_position(anchor)
		for size in [Vector2(23,23),Mission.SHIP,Vector2(92,46),Vector2(144,144)]:
			var area:=Rect2(origin+Vector2(23,-11.5)-size/2,size)
			direct.reserve(area)
			indexed.reserve(area)
			for y in range(-6,7):
				for x in range(-6,7):
					var cell:Vector2i=anchor+Vector2i(x,y)
					if field.nav.is_in_boundsv(cell) and direct.available(cell)!=indexed.available(cell):
						valid=false
	check(valid,"indexed destinations match rectangle checks at map edges and for mixed hulls")
	var fresh:=Mission.Formation.LandingPlan.new(field.nav,true)
	check(fresh.available(Vector2i(74,49)) and not indexed.available(Vector2i(74,49)),"destination reservations expire with each order")

func test_hull_masks():
	var field:=Mission.new()
	var grid:=field.nav
	var valid:=true
	var center:=grid.get_point_position(Vector2i(16,16))
	for width in [23,46,92,144]:
		for offset in [Vector2(23,0),Vector2(22.5,-11.5),Vector2(-24,17.25)]:
			var obstacle:=Rect2(center+offset,Vector2(width,width))
			grid.fill_solid_region(grid.region,false)
			field.paths.mask_hull(grid,Mission.SHIP,obstacle)
			for y in range(12,26):
				for x in range(12,26):
					var cell:=Vector2i(x,y)
					var hull:=Rect2(grid.get_point_position(cell)-Mission.SHIP/2,Mission.SHIP)
					if grid.is_point_solid(cell)!=obstacle.intersects(hull): valid=false
	check(valid,"navigation mask matches hull overlap including flush edges")

func test_cell_release():
	for indexed in [false,true]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		sim.paths.rebuild()
		var front:=sim.spawn(33,0,Vector2(503,480),"")
		var back:=sim.spawn(33,0,Vector2(455,480),"")
		if indexed:
			for i in sim.movement.INDEX_THRESHOLD:
				sim.spawn(33,0,Vector2(503+i*48,960),"")
		front.course.append(Vector2(527,480))
		back.course.append(Vector2(479,480))
		back.convoy=true
		sim.step_units()
		check(front.moving and back.moving and not front.reserved.intersects(back.reserved),"following ship enters freed cells on same tick, indexed=%s"%indexed)
		check(front.bounds.intersects(back.reserved) and sim.movement.step_blocker(back,front.committed_pos)==front,"only the new cells block a step")
		var cell:=front.committed_pos
		check(sim.formation.route([front],Vector2(503,360)) and front.moving and front.committed_pos==cell,"new order preserves committed step")
		sim.selected.assign([front])
		sim.commands.halt()
		for tick in 12: sim.step_units()
		check(front.pos==cell and back.pos==Vector2(479,480) and front.course.is_empty(),"halt cannot reclaim a vacated cell")

func test_traffic():
	var sim:=Mission.new()
	sim.units.clear()
	sim.terrain_solid.clear()
	var movement:=sim.movement
	sim.paths.rebuild()
	var a:=sim.spawn(33,0,Vector2(72,480),"")
	var b:=sim.spawn(33,0,Vector2(144,480),"")
	var first:=sim.spawn(33,0,Vector2(311,480),"")
	var second:=sim.spawn(33,0,Vector2(239,480),"")
	for i in movement.INDEX_THRESHOLD:
		sim.spawn(33,0,Vector2(503+i*48,960),"")
	movement.begin_step()
	check(movement.step_blocker(b,first.pos)==first,"bucket traversal respects fleet order")
	movement.end_step()
	a.course.append(a.pos+Vector2(24,0))
	b.course.append(b.pos-Vector2(24,0))
	b.convoy=true
	sim.step_units()
	check(a.moving and not b.moving and b.waiting==1,"same tick sees newly reserved crossing")
	check(movement.reservations.is_empty() and movement.buckets.is_empty(),"discard spatial index before combat")
	var cell:=Vector2i(11,20)
	var rock:=cell+Vector2i.UP
	sim.nav.set_point_solid(rock)
	first.pos=sim.nav.get_point_position(cell)+Vector2(24,0)
	second.pos=first.pos-Vector2(48,0)
	first.course.append(first.pos+Vector2(96,0))
	movement.begin_step()
	movement.detour_path(first)
	movement.move_ship(first,2)
	check(first.moving and sim.nav.is_point_solid(cell),"departing ship leaves neighbour's overlapping mask")
	movement.end_step()
	check(not sim.nav.is_point_solid(cell) and sim.nav.is_point_solid(rock),"detour cleanup preserves static terrain")

func test_paths():
	var sim:=Mission.new()
	var origin:=Vector2i(20,14)
	var beyond:=Vector2i(61,22)
	check(sim.nav.get_id_path(origin,beyond).is_empty(),"three stations close the passage")
	sim.commands.destroy(sim.find_type(53)); sim.settle_units()
	check(sim.nav.get_id_path(origin,beyond).is_empty(),"upper station alone leaves no passage")
	sim.commands.destroy(sim.commands.point_unit(Mission.PASS,1)); sim.settle_units()
	check(not sim.nav.get_id_path(origin,beyond).is_empty(),"lower route opens")
	var beyond_pack:=Vector2(97.5,23.5)*Mission.CELL
	check(sim.commands.order(beyond_pack),"accept order beyond the solinite")
	for i in 4: sim.step_units()
	check(not sim.mother.course.is_empty() and sim.mother.course[-1].x<90*Mission.CELL,"flagship approaches the blocked solinite corridor")
	sim.terrain_solid.clear()
	sim.units.clear()
	sim.resources.clear()
	for y in Mission.GRID.y:
		if y!=14: sim.terrain_solid[Vector2i(24,y)]=true
	sim.paths.rebuild()
	check(sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"24-pixel gap rejects 46-pixel hull")
	sim.terrain_solid.erase(Vector2i(24,13))
	sim.paths.rebuild()
	check(not sim.nav.get_id_path(origin,Vector2i(28,14)).is_empty(),"48-pixel gap admits hull")
	var corner:=sim.nav.get_id_path(Vector2i(22,13),Vector2i(23,14))
	check(corner.size()==2,"CD diagonal checks only the landing footprint")

func test_blocked_orders():
	var sim:=Mission.new()
	sim.fog_enabled=false
	sim.units.clear()
	sim.terrain_solid.clear()
	for y in Mission.GRID.y: sim.terrain_solid[Vector2i(40,y)]=true
	var scout:=sim.spawn(33,0,sim.nav.get_point_position(Vector2i(25,30)),"")
	var enemy:=sim.spawn(53,1,sim.nav.get_point_position(Vector2i(60,30)),"")
	sim.paths.rebuild()
	sim.commands.select_unit(scout)
	var notices:=[]
	sim.notice.connect(func(message): notices.append(message))
	var beyond:=sim.nav.get_point_position(Vector2i(60,40))
	check(sim.commands.order(beyond),"accept order to separate region")
	for tick in 240: sim.step_units()
	check(sim.cell_at(scout.pos)==Vector2i(38,40) and scout.course.is_empty(),"46px hull stops against wall")
	check(sim.commands.order(enemy.pos) and sim.battle.pursuit.get(scout)==enemy,"attack behind wall keeps focus")
	for tick in 240: sim.step_units()
	check(sim.cell_at(scout.pos)==Vector2i(38,30),"approach unreachable attack from near side")
	check(notices.is_empty(),"blocked orders do not report a path error")
	sim.terrain_solid.clear()
	sim.paths.rebuild()
	# CD stops when any part of the footprint covers the clicked tile.
	var tile_center:=(beyond/Mission.CELL).floor()*Mission.CELL+Vector2(12,12)
	check(sim.commands.order(beyond),"repeat order after opening the wall")
	for tick in 360: sim.step_units()
	check(scout.course.is_empty() and scout.bounds.has_point(tile_center),"reissuing after wall removal reaches the clicked tile")
	var edge:=Vector2(1,1)
	check(sim.commands.order(edge),"accept edge click")
	for tick in 900: sim.step_units()
	check(not scout.under_way and scout.bounds.has_point(edge+Vector2(11,11)),"edge click ends with the hull over the corner tile")

func test_basic_passing():
	for vertical in [false,true]:
		var sim:=Mission.new()
		var a:=sim.explorers[0]
		var b:=sim.explorers[1]
		sim.units.assign([a,b])
		sim.paths.rebuild()
		var center:=Vector2i(32,15) if vertical else Vector2i(32,16)
		var axis:=Vector2i.DOWN if vertical else Vector2i.RIGHT
		var right:=Vector2i(-axis.y,axis.x)
		a.pos=sim.nav.get_point_position(center-axis*4)
		b.pos=sim.nav.get_point_position(center+axis*4)
		var end_a:=sim.nav.get_point_position(center+axis*7)
		var end_b:=sim.nav.get_point_position(center-axis*7)
		sim.formation.route([a],end_a)
		sim.formation.route([b],end_b)
		var clear:=true
		var passed:=false
		for i in 200:
			sim.step_units()
			if a.reserved.intersects(b.reserved): clear=false
			if sim.cell_at(a.pos)==center-axis+right and sim.cell_at(b.pos)==center+axis-right:
				passed=true
		check(clear and passed and a.pos==end_a and b.pos==end_b,"BASIC head-on along %s passes right and resumes both orders"%axis)

	# The preferred side may be blocked by a rock. Do not mirror into it.
	var field:=Mission.new()
	var ship:=field.explorers[0]
	var other:=field.explorers[1]
	field.units.assign([ship,other])
	field.terrain_solid[Vector2i(31,17)]=true
	field.paths.rebuild()
	ship.pos=field.nav.get_point_position(Vector2i(31,16))
	other.pos=field.nav.get_point_position(Vector2i(33,16))
	ship.course.append(field.nav.get_point_position(Vector2i(39,16)))
	other.course.append(field.nav.get_point_position(Vector2i(25,16)))
	var path:=field.movement.detour_path(ship,other)
	check(path.size()>1 and field.cell_at(path[1])==Vector2i(31,15),"BASIC keeps clear left detour when right is blocked")

func test_basic_approach(tower:bool):
	var sim:=Mission.new()
	sim.battle.order_rng.seed=145402
	sim.rng.seed=1234
	for u in sim.units.duplicate():
		if u.kind==53: sim.commands.destroy(u); sim.settle_units()
	var start:=Vector2i(29,15)
	var goal:=Vector2i(57,23)
	var path:=Mission.Paths.grid_route(sim.nav,start,goal)
	check(not path.is_empty() and path[-1]==sim.nav.get_point_position(goal) and path.has(sim.nav.get_point_position(Vector2i(50,26))),"BASIC long route passes below the wall")
	sim.explored.fill(1)
	var target:=sim.find_type(44)
	if tower:
		sim.units.erase(target)
		target=sim.spawn(53,2,target.pos,"Missile Base")
		sim.paths.rebuild()
	sim.selected.assign(sim.explorers)
	check(sim.commands.order(target.pos) and sim.battle.pursuit.size()==4,"BASIC four Explorer attack orders")
	# Match the four CD order timers in probe_combat.py.
	var starts:=sim.explorers.map(func(u): return u.pos)
	var delays:=sim.explorers.map(func(u): return u.attack_delay)
	check(delays==[12,15,14,13],"BASIC attack assigns a separate delay to each Explorer")
	# CD 0xB0F4 plans on the ship's own turn once its delay runs out.
	check(sim.explorers.all(func(u): return u.course.is_empty() and u.nav_goal.is_finite()),"BASIC attack order leaves planning to the movement pass")
	var departed:={}
	# CD fixture columns: tick, Explorer index, reserved anchor x and y.
	var steps:=PackedStringArray()
	var last:=starts.duplicate()
	var fired:={}
	var overlap_ticks:=0
	var clear:=true
	for tick in range(1,801):
		sim.tick(Mission.STEP_DT)
		var overlap:=false
		for i in sim.explorers.size():
			var u:=sim.explorers[i]
			if u.committed_pos!=last[i]:
				var c:=sim.cell_at(u.committed_pos)
				steps.append("%d %d %d %d"%[tick,i,c.x,c.y])
				last[i]=u.committed_pos
			if i not in departed and u.pos!=starts[i]: departed[i]=tick
			for j in i:
				var other:=sim.explorers[j]
				if u.reserved.intersects(other.reserved): clear=false
				if u.bounds.intersects(other.bounds): overlap=true
		if overlap: overlap_ticks+=1
		for shot in sim.battle.shots:
			if shot.source in sim.explorers and shot.target==target:
				var index:=sim.explorers.find(shot.source)
				if index not in fired: fired[index]=tick
		# Keep the target alive until the last ship has fired.
		sim.battle.shots.clear()
	check(departed=={0:13,1:16,2:15,3:14},"BASIC group starts on CD movement ticks")
	check(steps==FileAccess.get_file_as_string("res://tests/basic_fleet.txt").split("\n",false),"BASIC all 131 reserved steps match CD")
	check(overlap_ticks==61,"BASIC sprite rectangles overlap on the same number of ticks as CD")
	check(fired=={0:538,1:401,2:346,3:473},"BASIC all four first shots match CD ticks")
	check(sim.explorers.map(func(u): return sim.cell_at(u.pos).y)==[27,23,21,25],"BASIC four CD firing rows")
	var stopped:=sim.explorers.all(func(u): return u.course.is_empty() and sim.cell_at(u.pos).x==57 and sim.battle.in_range(u,target))
	check(clear and stopped and fired.size()==4,"BASIC four Explorers fire from distinct cells at CD firing boundary")

func test_building_approach(auto_scan:bool):
	for kind in [73,61]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		sim.battle.order_rng.seed=145402 if kind==73 else 321905
		var fleet:Array[Mission.Unit]=[]
		for cell in [Vector2i(30,50),Vector2i(70,50),Vector2i(50,30),Vector2i(50,70)]:
			fleet.append(sim.spawn(33,0,sim.nav.get_point_position(cell),""))
		var target:=sim.spawn(kind,2,Vector2.ZERO,"")
		target.pos=Vector2(1200,1223)+target.frame.size*Vector2(0.5,-0.5)
		sim.paths.rebuild()
		sim.explored.fill(1)
		sim.selected.assign(fleet)
		check(sim.commands.order(target.pos),"four-sided attack on %d"%kind)
		var fired:={}
		for tick in range(1,201):
			# Hold the optional scans off, then force them on every tick.
			if auto_scan:
				for u in fleet: u.rescan=true
			sim.rng.seed=7
			sim.tick(Mission.STEP_DT)
			for shot in sim.battle.shots:
				var k:=fleet.find(shot.source)
				if k>=0 and k not in fired: fired[k]=[tick,sim.cell_at(shot.source.committed_pos)]
			sim.battle.shots.clear()
		var expected:=[[156,Vector2i(43,50)],[148,Vector2i(59,52)],[147,Vector2i(48,41)],[157,Vector2i(50,57)]]
		if kind==61:
			expected=[[159,Vector2i(42,46)],[158,Vector2i(58,51)],[141,Vector2i(52,42)],[150,Vector2i(52,58)]]
		if auto_scan:
			if kind==61:
				expected[0]=[147,Vector2i(41,46)]
				expected[2]=[133,Vector2i(52,41)]
			else:
				expected[1]=[113,Vector2i(62,52)]
				expected[2]=[112,Vector2i(48,38)]
		for k in fleet.size():
			var u:=fleet[k]
			check(fired.get(k)==expected[k] and u.course.is_empty() and sim.cell_at(u.pos)==expected[k][1],
				"CD building %d side %d first shot and stop"%[kind,k])

		# Remove the preferred target and offer two alternatives in list order.
		var scout:=fleet[0]
		sim.resolve_effect(target,PackedInt32Array([200,0,0,0,0,0,0,0]),0); sim.settle_units()
		sim.spawn(33,2,scout.pos+Vector2(100,0),"")
		var last:=sim.spawn(33,2,scout.pos+Vector2(180,0),"")
		# First Explorer draws 1, 9 and 0 modulo ten, as in probe_combat.py.
		for seed_value in [5,9]:
			sim.rng.seed=seed_value
			sim.battle.update()
			check(not sim.battle.targets.has(scout) and not sim.battle.pursuit.has(scout),"no forced scan after target loss")
		sim.rng.seed=2
		sim.battle.update()
		check(target not in sim.units and not sim.battle.pursuit.has(scout) and sim.battle.targets.get(scout)==last,
			"first scan after building destruction keeps last eligible target")

func test_obstructed_approach():
	# Rows are west, east, north, south. Each entry is [tick, anchor x, anchor y].
	var samples:={
		"wall":[[157,43,50],[148,59,52],[147,48,41],[157,50,57]],
		"east blocked":[[159,42,52],[158,58,51],[153,53,42],[150,51,58]],
		"surrounded":[[159,42,45],[153,58,50],[153,53,42],[152,53,58]],
		"redirect":[[159,42,46],[158,58,51],[141,52,42],[150,52,58]]}
	for scenario in samples:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		var fleet:Array[Mission.Unit]=[]
		for cell in [Vector2i(30,50),Vector2i(70,50),Vector2i(50,30),Vector2i(50,70)]:
			fleet.append(sim.spawn(33,0,sim.nav.get_point_position(cell),""))
		var kind:=73 if scenario=="wall" else 61
		var target:=sim.spawn(kind,2,Vector2.ZERO,"")
		target.pos=Vector2(1200,1223)+target.frame.size*Vector2(0.5,-0.5)
		match scenario:
			"wall":
				for y in range(46,53): sim.terrain_solid[Vector2i(37,y)]=true
			"east blocked":
				for y in range(47,52): sim.terrain_solid[Vector2i(52,y)]=true
			"surrounded":
				for x in range(49,53):
					for y in range(46,52):
						if x in [49,52] or y in [46,51]: sim.terrain_solid[Vector2i(x,y)]=true
			"redirect":
				var tower:=sim.spawn(53,2,sim.nav.get_point_position(Vector2i(30,30)),"")
				sim.paths.rebuild()
				sim.explored.fill(1)
				sim.selected.assign([fleet[0]])
				sim.battle.order_rng.seed=145402
				check(sim.commands.order(tower.pos),"attack tower before changing target")
				for tick in 18: sim.step_units()
				check(fleet[0].moving and sim.cell_at(fleet[0].committed_pos)==Vector2i(30,49),"redirect during northbound step")
		sim.paths.rebuild()
		sim.explored.fill(1)
		sim.selected.assign(fleet)
		sim.battle.order_rng.seed=145402 if kind==73 else 321905
		var reserved:=fleet[0].committed_pos
		check(sim.commands.order(target.pos) and fleet[0].committed_pos==reserved,"attack keeps committed step: "+scenario)
		var fired:={}
		var clear:=true
		for tick in range(1,201):
			sim.rng.seed=7
			sim.tick(Mission.STEP_DT)
			for u in fleet:
				var c:=sim.cell_at(u.committed_pos)
				if sim.nav.is_point_solid(c) or u.reserved.intersects(target.bounds): clear=false
				if u==fleet[0] and scenario=="wall" and tick in [85,97]:
					check(c==(Vector2i(37,54) if tick==85 else Vector2i(38,53)),"CD turn below wall at tick %d"%tick)
				if u==fleet[0] and scenario=="redirect" and tick in [14,15]:
					check(c==(Vector2i(30,49) if tick==14 else Vector2i(31,48)),"CD change of heading at tick %d"%tick)
			for shot in sim.battle.shots:
				var k:=fleet.find(shot.source)
				if k>=0 and k not in fired:
					var c:=sim.cell_at(shot.source.committed_pos)
					fired[k]=[tick,c.x,c.y] if shot.target==target else []
			sim.battle.shots.clear()
		check(clear and sim.nav.is_point_solid(Vector2i(50,50)),"planning leaves building solid: "+scenario)
		for k in fleet.size():
			var expected:Array=samples[scenario][k]
			var stop:=Vector2i(expected[1],expected[2])
			check(fired.get(k)==expected and fleet[k].course.is_empty() and sim.cell_at(fleet[k].pos)==stop,
				"CD %s side %d shot and stop %s"%[scenario,k,fired.get(k)])

func test_mixed_lane():
	var sim:=Mission.new()
	sim.units.clear()
	sim.terrain_solid.clear()
	for x in range(9,62):
		for y in [22,25]: sim.terrain_solid[Vector2i(x,y)]=true
	for x in [9,61]:
		for y in [23,24]: sim.terrain_solid[Vector2i(x,y)]=true
	sim.paths.rebuild()
	var goals:={}
	var starts:={}
	for spec in [[40,24],[42,23],[37,21]]:
		var u:=sim.spawn(spec[0],0,Vector2.ZERO,"")
		var grid:=sim.paths.pursuit_grid(u.frame.size)
		u.pos=grid.get_point_position(Vector2i(spec[1],25-int(u.frame.size.y/23)))
		starts[u]=u.pos
		goals[u]=u.pos+Vector2.RIGHT*8*Mission.CELL
	check(sim.formation.route(sim.units,goals[sim.units[0]],goals),"mixed fleet accepts lane order")
	# CD 0xAE58 reserves the next cell on ticks 1, 25, 49, 73 and 97.
	for tick in 120:
		sim.step_units()
		var step:=floori(tick/24.0)
		for u in sim.units:
			var expected:Vector2=starts[u]+Vector2.RIGHT*(step+1)*Mission.CELL
			var speed:=1 if u.kind==40 else 2
			var pixels:=step*24+mini(24,(tick%24+1)*speed)
			if u.committed_pos!=expected or u.pos!=starts[u]+Vector2.RIGHT*pixels:
				check(false,"mixed lane CD position for kind %d at tick %d"%[u.kind,tick+1])
				return
	check(true,"mixed lane CD reservations and pixel positions for 120 ticks")

	for shift in [false,true]:
		for u in sim.units:
			u.pos=starts[u]
			u.stop_after_step()
		sim.selected.assign(sim.units)
		for x in [32,40]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"mixed lane click")
			for tick in 300: sim.step_units()
			for k in sim.units.size():
				var u:=sim.units[k]
				var expected:Vector2=starts[u]+Vector2.RIGHT*(x-27)*24
				check(u.course.is_empty() and u.pos==expected,"CD lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])

	# CD 0x2E4BD accepts both a click beyond a sealed wall and on it.
	for y in [23,24]: sim.terrain_solid[Vector2i(32,y)]=true
	sim.paths.rebuild()
	for shift in [false,true]:
		for u in sim.units:
			u.pos=starts[u]
			u.stop_after_step()
		for x in [40,32]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"accept blocked lane click")
			for tick in 300: sim.step_units()
			for u in sim.units:
				check(u.pos==starts[u]+Vector2.RIGHT*96 and u.course.is_empty(),
					"CD sealed lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])
	for y in [23,24]: sim.terrain_solid.erase(Vector2i(32,y))

	# A wall with open ends must not send the followers around its outside.
	for x in range(36,62):
		for y in range(22,26): sim.terrain_solid.erase(Vector2i(x,y))
	for y in [23,24]: sim.terrain_solid.erase(Vector2i(9,y))
	sim.paths.rebuild()
	for shift in [false,true]:
		for u in sim.units:
			u.course.clear()
			u.moving=false
			u.pos=starts[u]
		for x in [32,40]:
			check(sim.commands.order(Vector2(x,24)*24+Vector2(12,12),shift),"open lane click")
			# The CD run uses draw 1 for every order delay.
			for u in sim.units: u.attack_delay=0 if shift else 2
			for tick in 300: sim.step_units()
			for u in sim.units:
				# CD tries only the occupied target from the adjacent diagonal.
				var exit_cell:Vector2i={40:Vector2i(37,24),42:Vector2i(39,25),37:Vector2i(35,24)}[u.kind]
				var anchor:=Vector2i(((u.hull_anchor()-Vector2(0,23))/24).round())
				var arrived:bool=u.pos==starts[u]+Vector2.RIGHT*120 if x==32 else anchor==exit_cell
				check(arrived and not u.moving and not sim.movement.step_blocker(u,u.pos),
					"open lane shift=%s click=%d ship=%d got %s"%[shift,x,u.kind,u.pos])

	var droid:=sim.units[1]
	var diagonal:=droid.pos
	sim.units.erase(sim.units[0])
	sim.selected.assign([droid])
	# With the carrier gone the exact same tile must be reachable.
	check(sim.commands.order(Vector2(40,24)*24+Vector2(12,12)),"droid can take vacated tile")
	droid.attack_delay=1
	for tick in 12: sim.step_units()
	check(droid.pos==diagonal+Vector2(24,-24) and droid.course.is_empty(),"droid completes free diagonal")

func test_navigation_cd():
	for kind in [33,6,40,42]:
		var sim:=Mission.new()
		sim.units.clear()
		sim.terrain_solid.clear()
		var u:=sim.spawn(kind,0,Vector2.ZERO,"")
		var span:=Vector2i(u.frame.size/23)
		var start:=Vector2i(50,50)
		var end:=start+Vector2i.ONE
		# Two rectangles of free cells joined only by a diagonal.
		for x in range(48,53+span.x):
			for y in range(48,53+span.y):
				var cell:=Vector2i(x,y)
				if not Rect2i(start,span).has_point(cell) and not Rect2i(end,span).has_point(cell):
					sim.terrain_solid[cell]=true
		sim.paths.rebuild()
		var grid:=sim.paths.pursuit_grid(u.frame.size)
		u.pos=grid.get_point_position(start)
		var goal:=grid.get_point_position(end)
		check(sim.formation.route([u],goal) and u.course.size()==1,"diagonal-only channel %d"%kind)
		for tick in 32: sim.movement.move_ship(u)
		check(u.pos==goal and u.course.is_empty(),"diagonal landing %d"%kind)
		sim.terrain_solid[end+span-Vector2i.ONE]=true
		sim.paths.rebuild()
		check(sim.paths.pursuit_grid(u.frame.size).is_point_solid(end),"corner of hull blocks landing %d"%kind)

	var field:=Mission.new(31)
	field.units.clear()
	field.terrain_solid.clear()
	field.paths.rebuild()
	var line:=Mission.Paths.grid_route(field.nav,Vector2i(50,50),Vector2i(56,52))
	var cells:=[]
	for pos in line: cells.append(field.cell_at(pos)-Vector2i(50,50))
	check(cells==[Vector2i.ZERO,Vector2i(1,1),Vector2i(2,2),Vector2i(3,2),Vector2i(4,2),Vector2i(5,2),Vector2i(6,2)],"CD direct path finishes on the long axis")
	var pilot:=field.spawn(14,2,Vector2(503,480),"")
	pilot.computer_pilot=true
	var obstacle:=field.spawn(42,0,Vector2(539.5,515.5),"")
	var straight:=PackedVector2Array([pilot.pos+Vector2(24,24),pilot.pos+Vector2(48,48)])
	pilot.course=straight.duplicate()
	field.movement.move_ship(pilot)
	check(pilot.course[0]==Vector2(503,504),"computer tries clockwise first")
	pilot.pos=Vector2(503,480)
	pilot.moving=false
	pilot.course=straight.duplicate()
	pilot.previous_cell=Vector2(503,504)
	field.movement.move_ship(pilot)
	check(pilot.course[0]==Vector2(527,480),"skip previous cell, take counterclockwise step")

	# Close the two-cell corridor with a parked hostile. Open a bypass
	# only just before a retry to make both thresholds observable.
	for retry in [15,80,100]:
		pilot.pos=Vector2(503,480)
		pilot.course=PackedVector2Array([Vector2(527,480),Vector2(551,480),Vector2(575,480)])
		pilot.waiting=0
		pilot.moving=false
		obstacle.pos=Vector2(539.5,491.5)
		field.terrain_solid.clear()
		for x in Mission.GRID.x:
			for y in [18,21]: field.terrain_solid[Vector2i(x,y)]=true
		field.paths.rebuild()
		for tick in retry-1: field.movement.move_ship(pilot)
		check(pilot.waiting==retry-1 and not pilot.course.is_empty(),"blocked before attempt %d"%retry)
		if retry<100:
			field.terrain_solid.clear()
			field.paths.rebuild()
		field.movement.move_ship(pilot)
		if retry==100:
			check(pilot.course.is_empty() and pilot.waiting==0,"cancel blocked move on attempt 100")
		else:
			check(not pilot.course.is_empty() and pilot.course[0].y!=480,"replan on attempt %d"%retry)

func _initialize():
	test_hull_masks()
	test_landing_plan()
	test_cell_release()
	test_traffic()
	test_paths()
	test_blocked_orders()
	test_building_approach(false)
	test_building_approach(true)
	test_obstructed_approach()
	test_mixed_lane()
	test_navigation_cd()
	test_basic_passing()
	test_basic_approach(false)
	test_basic_approach(true)
	test_close_attack()
	test_halt_ownership()
	finish()
