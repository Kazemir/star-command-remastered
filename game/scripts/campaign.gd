extends RefCounted

const Kind=preload("kind.gd")
const Sim=preload("mission.gd")
const VERSION:=1
const SLOT_COUNT:=4
const DEFAULT_NAME:="Командир"
var path:String
var live:Sim
var unreadable:=false
var commander:String:
	get: return checkpoint.get("commander",DEFAULT_NAME)

func _init(slot:=0,base:="user://campaign.save"):
	assert(slot>=0 and slot<SLOT_COUNT)
	# Keep the original file as slot one, without copying or renaming it.
	path=base if slot==0 else base.get_basename()+"-%d.save"%(slot+1)

func erase() -> bool:
	if FileAccess.file_exists(path) and DirAccess.remove_absolute(path)!=OK: return false
	checkpoint={}
	live=null
	unreadable=false
	write_failed=false
	return true

var checkpoint:Dictionary={}
var write_failed:=false
var current:int:
	get: return checkpoint.get("sector",32)

func read():
	if not FileAccess.file_exists(path): return
	unreadable=true
	var file:=FileAccess.open(path,FileAccess.READ)
	if not file: return
	var state=file.get_var(false)
	if state is Dictionary and state.get("version")==VERSION and state.has_all(["sector","entry","fields","seed","visited","completed","player"]) and FileAccess.file_exists("res://assets/data/camp%d.json"%state.sector):
		checkpoint=state
		unreadable=false

func save():
	# Preserve the previous jump if the new checkpoint cannot be written.
	write_failed=true
	var temp:=path+".tmp"
	var file:=FileAccess.open(temp,FileAccess.WRITE)
	if not file: return
	file.store_var(checkpoint,false)
	file.flush()
	var error:=file.get_error()
	file.close()
	if error==OK: write_failed=DirAccess.rename_absolute(temp,path)!=OK

func begin(player_name:="") -> Sim:
	var clean:=player_name.strip_edges().left(16)
	checkpoint={"commander":clean if clean else DEFAULT_NAME,"version":VERSION,"sector":32,"seed":randi(),"entry":Vector2i(-1,-1),
		"visited":[32],"completed":[],"fields":{},"player":{}}
	var sim:=restore()
	checkpoint.player=player_state(sim)
	save()
	return sim

static func hull(u:Sim.Unit) -> Dictionary:
	return {"objective":u.objective,"campaign_tag":u.campaign_tag,"rally":u.rally,"kind":u.kind,"owner":u.owner,"pos":u.committed_pos,"title":u.title,"hp":u.hp.duplicate(),
		"home":u.home,"towers_built":u.towers_built,"retreat_issued":u.retreat_issued,
		"home_pending":u.home_pending or (u.owner>1 and u.destination==u.home and u.pos!=u.home),
		"maximum":u.maximum.duplicate(),"full":u.full.duplicate(),"stats":u.stats.duplicate(),"level":u.level,"xp":u.xp,
		"heading":u.heading,"payload":hull(u.payload) if u.payload else {}}

static func apply_hull(sim:Sim,u:Sim.Unit,state:Dictionary):
	u.objective=state.objective
	u.home=state.get("home",u.pos)
	u.towers_built=state.get("towers_built",0)
	u.retreat_issued=state.get("retreat_issued",false)
	u.home_pending=state.get("home_pending",false)
	if state.has("campaign_tag"):
		u.campaign_tag=state.campaign_tag
		u.rally=state.get("rally",Vector2i.ZERO)
		u.refresh_order=u.campaign_tag>0
	elif u.objective or (u.owner==3 and u.kind==Kind.SWITCHER):
		# Older saves kept only the objective bit. Skip the seven decoys in 42.
		for o in sim.data.objects:
			if int(o.type)==u.kind and int(o.raw[38])<-1:
				u.campaign_tag=int(o.raw[38])
				break
	u.hp=state.hp.duplicate()
	u.maximum=state.maximum.duplicate()
	u.remember_limits()
	# Older records keep the shield alone, or nothing.
	u.full[0]=state.get("full_shield",u.full[0])
	if state.has("full"): u.full=state.full.duplicate()
	u.stats=state.stats.duplicate()
	u.level=state.level
	u.xp=state.xp
	u.heading=state.heading
	# 0x77E3 clears charge. The sector record only carries the reset stat.
	u.readiness=0
	if u.kind==Kind.MOTHERSHIP: u.bay_goal=Sim.BAY_FULL
	if state.payload:
		u.payload=restore_unit(sim,state.payload)
		sim.units.erase(u.payload)

static func restore_unit(sim:Sim,state:Dictionary) -> Sim.Unit:
	var u:=sim.spawn(state.kind,state.owner,state.pos,state.title)
	apply_hull(sim,u,state)
	if u.owner==0 and u.kind in Kind.SCOUTS: sim.explorers.append(u)
	if u.owner==0 and u.kind==Kind.ACADEMY: sim.academy=u
	return u

static func player_state(sim:Sim) -> Dictionary:
	var tech:Dictionary={}
	for id in sim.research:
		var branch:Sim.Research=sim.research[id]
		tech[id]={"slots":branch.slots.duplicate(),"remaining":branch.remaining.duplicate(),
			"waves":branch.waves,"treaty":branch.treaty}
	return {"stats":sim.campaign_stats.duplicate(),"mother":hull(sim.mother),"stock":sim.stock.duplicate(),"tech":tech,
		"production":sim.production,"charge":sim.charge_ticks}

static func field_state(sim:Sim) -> Dictionary:
	var units:=[]
	# restore() reconstructs the flagship first, followed by field.units in order.
	var indices:={sim.mother:0}
	for u in sim.units:
		if u==sim.mother or not u.alive: continue
		units.append(hull(u))
		indices[u]=units.size()
	var groups:=[]
	for ships in sim.control_groups:
		var members:=PackedInt32Array()
		for u in ships:
			if indices.has(u): members.append(indices[u])
		groups.append(members)
	return {"enemy":sim.enemy_ai.sides.duplicate(true),"units":units,"groups":groups,"resources":sim.mining.sector_markers(),"fog":sim.discoveries.duplicate()}

# CD 0x36FC2, 0x37493, 0x37976 and 0x37E18 retain the perpendicular
# coordinate, including on borders with two distinct gates.
static func arrival(cell:Vector2i,direction:int) -> Vector2i:
	match direction:
		1: return Vector2i(3,cell.y)
		-1: return Vector2i(155,cell.y)
		10: return Vector2i(cell.x,4)
		-10: return Vector2i(cell.x,115)
	return Vector2i(-1,-1)

func victory(sim:Sim):
	assert(sim.campaign_won and current==57)
	checkpoint.completed=sim.completed.duplicate()
	checkpoint.victory=sim.campaign_stats.duplicate()
	save()

func jump(sim:Sim) -> Sim:
	assert(sim.jump_to in sim.gates.values() and sim.sector_id==current and not sim.finished)
	checkpoint.fields[current]=field_state(sim)
	checkpoint.completed=sim.completed.duplicate()
	checkpoint.player=player_state(sim)
	checkpoint.entry=arrival(sim.cell_at(sim.mother.pos),sim.jump_to-current)
	checkpoint.sector=sim.jump_to
	checkpoint.seed=randi()
	if current not in checkpoint.visited: checkpoint.visited.append(current)
	var next:=restore()
	# The CD counter pauses outside sector 57 during the same session.
	next.victory_ticks=sim.victory_ticks
	save()
	return next

func restore() -> Sim:
	var sim:=Sim.new(current,checkpoint.entry,checkpoint.seed)
	sim.completed=checkpoint.completed.duplicate()
	if current in [21,38] and current in sim.completed: sim.unlock()
	var player:Dictionary=checkpoint.player
	if player:
		apply_hull(sim,sim.mother,player.mother)
		sim.stock=player.stock.duplicate()
		sim.campaign_stats=player.get("stats",sim.campaign_stats).duplicate()
		sim.production=player.production
		sim.charge_ticks=player.charge
		for id in player.tech:
			var branch:Sim.Research=sim.research[id]
			var tech:Dictionary=player.tech[id]
			# next_slots is shared with another race.
			branch.slots.assign(tech.slots)
			branch.remaining.assign(tech.remaining)
			branch.waves=tech.waves
			branch.treaty=tech.treaty
	if current in checkpoint.fields:
		var field:Dictionary=checkpoint.fields[current]
		if field.has("enemy"): sim.enemy_ai.sides=field.enemy.duplicate(true)
		sim.units.assign([sim.mother])
		sim.schools.clear()
		sim.explorers.clear()
		sim.academy=null
		for state in field.units: restore_unit(sim,state)
		var groups:Array=field.get("groups",[])
		for slot in mini(groups.size(),Sim.GROUP_COUNT):
			for index in groups[slot]:
				if index>=0 and index<sim.units.size() and sim.units[index].mobile:
					sim.control_groups[slot].append(sim.units[index])
		sim.resources.clear()
		for item in field.resources:
			if item.size()==4: # Legacy [point, code, quantity, frame].
				sim.mining.add_deposit(item[0],item[1],item[2],item[3])
			else:
				sim.mining.seed_marker(item)
		sim.discoveries=field.fog.duplicate()
		sim.explored.fill(0)
		for index in sim.discoveries: sim.explored[index]=1
		sim.movement.rebuild_paths()
	# A station or a parked ship can occupy the normal entry on a return trip.
	var start:=sim.cell_at(sim.mother.pos)
	var blocked:Array[Rect2]=[]
	for u in sim.units:
		if u!=sim.mother: blocked.append(u.bounds)
	if sim.nav.is_point_solid(start) or blocked.any(func(b): return b.intersects(sim.mother.bounds)):
		var best:=INF
		for y in range(start.y-6,start.y+7):
			for x in range(start.x-6,start.x+7):
				var cell:=Vector2i(x,y)
				if x<1 or y<2 or x>157 or y>118 or sim.nav.is_point_solid(cell): continue
				var distance:=cell.distance_squared_to(start)
				if distance>=best: continue
				var point:=sim.nav.get_point_position(cell)
				var rect:=Rect2(point-Sim.SHIP/2,Sim.SHIP)
				if blocked.any(func(b): return b.intersects(rect)): continue
				sim.mother.pos=point
				best=distance
	sim.mother.sight_cell=Vector2i(-1,-1)
	sim.apply_upgrades()
	return sim
