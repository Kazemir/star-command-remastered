extends SceneTree

const Campaign=preload("res://scripts/campaign.gd")
const Sim=preload("res://scripts/mission.gd")
const MAIN:=[32,42,43,44,45,35,36,37,38,48,58,57]
var campaign:=Campaign.new()
var sim:Sim
var failure:=""

func _initialize():
	var args:=OS.get_cmdline_user_args()
	var resume:=args.size()==2 and args[0]=="--resume" and args[1].is_valid_int()
	var pid:=int(args[1]) if resume else OS.get_process_id()
	campaign.path=OS.get_temp_dir().path_join("scr-route-%d.save"%pid)
	if resume:
		campaign.read()
		if campaign.current!=58:
			quit(1)
			return
		sim=campaign.restore()
		sim.rng.seed=58
		finish_campaign()
		if failure: push_error(failure)
		quit(int(not failure.is_empty()))
		return
	live_start()
	if not failure: main_route()
	if not failure: western_lock()
	for file in [campaign.path,campaign.path+".tmp",campaign.path+".log"]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(file)
	if failure: push_error(failure)
	else: print("PASS campaign routes, rewards, reload and both locks")
	quit(int(not failure.is_empty()))

func check(ok:bool,label:String) -> bool:
	if not ok and not failure:
		failure="Sector %d at %s: %s"%[sim.sector_id,sim.cell_at(sim.mother.pos),label]
	return ok

func start():
	seed(4567)
	sim=campaign.begin()
	sim.rng.seed=sim.sector_id
	sim.battle.idle_rng.seed=sim.sector_id
	sim.battle.order_rng.seed=sim.sector_id
	check(not campaign.write_failed and sim.sector_id==32,"new campaign")

# Only the live opening tests combat. For longer routes, model a won battle
# through the damage handler. Keep terrain, deposits, allies and AI intact.
func clear_hostiles():
	for u in sim.units.duplicate():
		if u.owner>1 and u.kind!=Sim.PACK:
			sim.resolve_effect(u,PackedInt32Array([10000,0,0,0,0,0,0,0]),0)

func fly(cell:Vector2i,ship:Sim.Unit) -> bool:
	if not check(ship!=null,"missing ship for %s"%cell): return false
	sim.selected.assign([ship])
	if not check(sim.commands.order(sim.nav.get_point_position(cell)),"order to %s"%cell): return false
	for i in 4000:
		sim.tick(Sim.STEP_DT)
		if sim.finished or sim.jump_to or ship.course.is_empty(): break
	return check(not sim.finished and (sim.jump_to!=0 or ship.course.is_empty()),"flight to %s"%cell)

func travel(dest:int) -> bool:
	if not check(dest in sim.gates.values(),"missing gate to %d"%dest): return false
	if not fly(sim.gates.find_key(dest),sim.mother): return false
	if not check(sim.jump_to==dest,"missed gate to %d"%dest): return false
	sim=campaign.jump(sim)
	sim.rng.seed=sim.sector_id
	sim.battle.idle_rng.seed=sim.sector_id
	sim.battle.order_rng.seed=sim.sector_id
	return check(not campaign.write_failed and sim.sector_id==dest,"jump to %d"%dest)

func reload_game() -> bool:
	var path:=campaign.path
	campaign=Campaign.new()
	campaign.path=path
	campaign.read()
	if not check(not campaign.checkpoint.is_empty() and campaign.current==sim.sector_id,"read checkpoint"): return false
	var loaded:=campaign.restore()
	if not check(loaded.completed==sim.completed and loaded.mother.pos==sim.mother.pos
			and loaded.stock==sim.stock and loaded.campaign_stats==sim.campaign_stats
			and loaded.mother.hp==sim.mother.hp,"restored entry state"): return false
	sim=loaded
	sim.rng.seed=sim.sector_id
	sim.battle.idle_rng.seed=sim.sector_id
	sim.battle.order_rng.seed=sim.sector_id
	return true

func live_start():
	start()
	# Train at headquarters and protect the miners with the starting garrison.
	if not fly(Vector2i(18,98),sim.mother): return
	sim.tick(2050*Sim.STEP_DT)
	if not fly(Vector2i(40,90),sim.mother): return
	sim.selected.assign(sim.explorers)
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(31,87))),"attack solinite"): return
	if not fly(Vector2i(35,86),sim.mother): return
	sim.selected.assign(sim.units.filter(func(u): return u.owner==0 and u.kind in [37,42]))
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(39,81))),"cover solinite harvest"): return
	sim.tick(3000*Sim.STEP_DT)
	if not check(sim.packs>0,"solinite deposit broken"): return
	if not fly(Vector2i(40,75),sim.mother): return
	if not travel(42) or not reload_game() or not travel(43): return

	# Hold the western approach and draw the two ComDroid groups into range.
	if not fly(Vector2i(30,65),sim.mother) or not build(48,Vector2i(25,65)): return
	for cell in [Vector2i(34,65),Vector2i(33,62),Vector2i(32,68),Vector2i(35,68)]:
		if not build(57,cell): return
	var kills:=sim.campaign_stats[1]
	if not fly(Vector2i(46,60),sim.mother) or not fly(Vector2i(26,61),sim.mother): return
	sim.tick(2000*Sim.STEP_DT)
	if not check(sim.campaign_stats[1]>kills,"destroy pursuing droids"): return
	# Approach 35 from the west, bypassing the batteries at its southern entrance.
	if not fly(Vector2i(58,48),sim.mother) or not fly(Vector2i(90,33),sim.mother): return
	for dest in [44,34]:
		if not travel(dest): return
	# Draw the northern patrol back to cover before crossing the bottleneck.
	if not fly(Vector2i(126,93),sim.mother) or not build(48,Vector2i(120,93)): return
	for cell in [Vector2i(124,87),Vector2i(126,87),Vector2i(122,87)]:
		if not build(57,cell): return
	if not fly(Vector2i(121,77),sim.mother) or not fly(Vector2i(126,94),sim.mother): return
	sim.tick(1200*Sim.STEP_DT)
	if not travel(35) or not reload_game(): return

	if not build(48,Vector2i(7,45)) or not fly(Vector2i(15,33),sim.mother): return
	for cell in [Vector2i(17,38),Vector2i(19,38),Vector2i(16,36)]:
		if not build(57,cell): return
	sim.tick(1200*Sim.STEP_DT)
	for cell in [Vector2i(64,18),Vector2i(90,32),Vector2i(115,48)]:
		if not fly(cell,sim.mother): return
	if not travel(36) or not reload_game(): return
	print("Live opening reached 36 with shields ",sim.mother.hp[0])

func main_route():
	start()
	for dest in MAIN.slice(1,-1):
		clear_hostiles()
		if dest==48:
			if not check(not sim.lock_open and dest not in sim.gates.values(),"38 initially locked"): return
			if not fly(Vector2i(126,117),sim.mother): return
			if not check(sim.lock_open and 38 in sim.completed,"flagship unlock"): return
		if not travel(dest): return
		if dest==35 and not reload_game(): return
	# Continue from the on-disk checkpoint in a fresh Godot instance.
	var output:=[]
	var code:=OS.execute(OS.get_executable_path(),["--headless","--audio-driver","Dummy",
		"--path",ProjectSettings.globalize_path("res://"),"--log-file",campaign.path+".log",
		"--script","res://tests/campaign_route_test.gd","--","--resume",str(OS.get_process_id())],output,true)
	check(code==0,"restart failed %s"%str(output))

func finish_campaign():
	check(sim.recruit_level(11)==4 and sim.recruit_level(33)==4,"Nomad and Terran recruits")
	check(sim.mother.step_size==3 and sim.mother.armed_flagship and sim.mother.stats[11]==37,"engine and weapon")
	clear_hostiles()
	if not travel(57): return
	if not check(sim.completed==MAIN.slice(0,-1) and not sim.campaign_won,"objectives before Narvek"): return
	clear_hostiles()
	sim.tick(102*Sim.STEP_DT)
	if not check(sim.campaign_won and sim.completed==MAIN,"victory after final modules"): return
	campaign.victory(sim)
	var saved:=Campaign.new()
	saved.path=campaign.path
	saved.read()
	check(not campaign.write_failed and saved.checkpoint.get("victory")==sim.campaign_stats
		and saved.checkpoint.visited==MAIN and saved.checkpoint.completed==MAIN,"saved victory")

func build(id:int,cell:=Vector2i.ZERO) -> bool:
	for i in 1000:
		if sim.production==Sim.CAPACITY: break
		sim.tick(Sim.STEP_DT)
	return check(sim.construction.build(id,sim.nav.get_point_position(cell)),"production order %d"%id)

func western_lock():
	start()
	clear_hostiles()
	# Learn the Computron treaty and collect solinite near headquarters.
	if not fly(Vector2i(18,98),sim.mother): return
	sim.tick(2050*Sim.STEP_DT)
	if not fly(Vector2i(40,90),sim.mother) or not fly(Vector2i(35,86),sim.mother): return
	sim.tick(400*Sim.STEP_DT)
	# Collect gas and asteroids on the southern branch before returning west.
	for dest in [42,43,44,43,42,32,31,21]:
		if sim.sector_id==32 and not fly(Vector2i(40,75),sim.mother): return
		if not travel(dest): return
		clear_hostiles()
	if not fly(Vector2i(32,105),sim.mother): return
	if not build(0,Vector2i(37,105)) or not build(8,Vector2i(30,105)): return
	sim.tick(2050*Sim.STEP_DT)
	if not fly(Vector2i(33,92),sim.mother): return
	if not build(16,Vector2i(38,92)) or not build(24,Vector2i(31,92)): return
	sim.tick(2050*Sim.STEP_DT)
	if not build(27,Vector2i(34,96)) or not build(29): return
	if not check(not sim.lock_open and 20 not in sim.gates.values(),"21 locked after production"): return
	if not fly(Vector2i(2,102),sim.owned(21)): return
	if not check(sim.lock_open and 21 in sim.completed,"Bomb Droid unlock"): return
	if not travel(20) or not reload_game() or not travel(21): return
	check(sim.lock_open and 20 in sim.gates.values(),"persistent western gate")
