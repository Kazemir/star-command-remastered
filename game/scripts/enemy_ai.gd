extends RefCounted

# CD 0x1AAA0. Each computer has its own program counter and production
# meter. Only the counters are mutable, so saves need no copies of CAMP.
const Sim=preload("res://scripts/mission.gd")
var sides:Dictionary={}

func _init(plans:Array):
	for plan in plans:
		sides[int(plan.owner)]={"pc":0,"charge":int(plan.charge),"ticks":0,"delays":{}}

func step(sim:Sim):
	for plan in sim.data.enemy_plans:
		var owner:=int(plan.owner)
		var side:Dictionary=sides[owner]
		var buildings:Dictionary={}
		for u in sim.units:
			if u.owner==owner and u.alive and u.kind>=58:
				buildings[u.kind]=u
		if side.charge<Sim.CAPACITY:
			var period:=37
			for kind in range(70,74):
				if buildings.has(kind): period-=4
			side.ticks+=1
			if side.ticks>=period:
				side.ticks=0
				side.charge+=1
		for u in sim.units:
			if u.owner!=owner or u.campaign_tag<=0 or not u.alive or u.step_size<=0: continue
			if u.refresh_order or sim.rng.randi()%300==0:
				direct(sim,u,buildings)
		execute(sim,owner,buildings,side,plan.orders[side.pc])

func execute(sim:Sim,owner:int,buildings:Dictionary,side:Dictionary,row:Array):
	var op:=int(row[0])
	var race:=int(row[1])
	var x:=int(row[2])
	var y:=int(row[3])
	var group:=int(row[4])
	match op:
		-1:
			side.pc=x
			return
		16:
			var left:=int(side.delays.get(side.pc,x))-1
			side.delays[side.pc]=left if left!=0 else y
			if left!=0: return
		17,18:
			for u in sim.units:
				if u.owner!=owner or u.campaign_tag!=(x if op==17 else race): continue
				u.campaign_tag=y if op==17 else group
				if op==18: u.rally=Vector2i(x,y)
				u.refresh_order=true
		15:
			var station:Sim.Unit=buildings.get(66+race)
			if station:
				if side.charge<Sim.CAPACITY: return
				var target:=station_target(sim,station)
				if target:
					sim.battle.launch_station_charge(station,target.pos)
					sim.sound.emit(Sim.ABILITY_SOUNDS[race])
					spend(sim,side,race*16+op)
		1,2,3,4,5,6,7,12,13:
			var factory:Sim.Unit=buildings.get((62 if op>=12 else 70)+race)
			if factory:
				var id:=race*16+op
				var kind:=Sim.Research.kind_for(id)
				var sprite:Array=sim.data.sprites[str(kind)]
				var point:=sim.factory_exit(factory,Vector2(sprite[1],sprite[2]))
				# CD tests the exit before affordability. Missing/blocked
				# factories lose this command, a charging one retries.
				if point!=Vector2.INF:
					if side.charge<Sim.CAPACITY: return
					var ship:=sim.produce(kind,owner,point,Sim.Research.PANEL[58+race][op])
					ship.campaign_tag=group
					ship.rally=Vector2i(x,y)
					ship.refresh_order=true
					spend(sim,side,id)
		_:
			assert(false,"Unknown CAMP command %d"%op)
	side.pc+=1

func spend(sim:Sim,side:Dictionary,id:int):
	# CD 0x16B26 replenishes the computer's five materials each tick.
	side.charge=maxi(0,side.charge-int(sim.data.costs[id][5]))

func nearest(sim:Sim,u:Sim.Unit,infrastructure:bool) -> Sim.Unit:
	var best:Sim.Unit
	var distance:=INF
	for v in sim.units:
		if v.owner!=0 or not v.alive: continue
		if infrastructure and v.kind!=6 and (v.kind<62 or v.kind>73): continue
		var delta:=(u.pos-v.pos).abs()
		var d:=maxf(delta.x,delta.y)
		if d<distance:
			distance=d
			best=v
	return best

func station_target(sim:Sim,station:Sim.Unit) -> Sim.Unit:
	# 0x1BB8E: sometimes try priority ships before sampling the fleet.
	if sim.rng.randi()%2==0:
		for v in sim.units:
			if v.owner==0 and v.alive and v.kind in [32,38,40] and sim.rng.randi()%3==0: return v
	for v in sim.units:
		if v.owner==0 and v.alive and sim.rng.randi()%12==0: return v
	return nearest(sim,station,true)

func direct(sim:Sim,u:Sim.Unit,buildings:Dictionary):
	# Groups 1 and 2 train first. 1 rallies, 2 and 3 raid the player.
	if u.moving: return
	u.refresh_order=false
	if sim.battle.pursuit.has(u): return
	var target:Sim.Unit
	var school:=58+floori(u.kind/11.0)
	if u.campaign_tag in [1,2] and u.can_study(school):
		target=buildings.get(school)
	if not target and u.campaign_tag in [2,3]:
		target=nearest(sim,u,true)
		if not target: target=nearest(sim,u,false)
	u.computer_pilot=true
	var point:=Vector2(u.rally)*Sim.CELL+Vector2(u.frame.size.x/2,23-u.frame.size.y/2)
	if target: point=target.pos
	sim.pursue(u,point)
