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
	live_start("--extended" in args)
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
		if u.owner>1 and u.kind!=Sim.Kind.PACK:
			sim.resolve_effect(u,PackedInt32Array([10000,0,0,0,0,0,0,0]),0); sim.settle_units()

func fly(cell:Vector2i,ship:Sim.Unit) -> bool:
	if not check(ship!=null,"missing ship for %s"%cell): return false
	sim.selected.assign([ship])
	if not check(sim.commands.order(sim.nav.get_point_position(cell)),"order to %s"%cell): return false
	for i in 4000:
		sim.tick(Sim.STEP_DT)
		if sim.finished or sim.jump_to or not ship.under_way: break
	return check(not sim.finished and (sim.jump_to!=0 or not ship.under_way),"flight to %s"%cell)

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

func train_at_hq() -> bool:
	# The preplaced academy belongs to the absent co-op player.
	if not fly(Vector2i(26,79),sim.mother): return false
	sim.tick(500*Sim.STEP_DT)
	if not fly(Vector2i(18,98),sim.mother) or not build(56,Vector2i(20,98)): return false
	# A new academy recharges for 60 ticks and waits for its draw, about
	# 70 ticks a wave. The treaty takes fifty waves.
	sim.tick(4000*Sim.STEP_DT)
	return true

func live_start(extended:bool):
	start()
	# Train at headquarters and protect the miners with the starting garrison.
	if not train_at_hq(): return
	if not fly(Vector2i(40,90),sim.mother): return
	sim.selected.assign(sim.explorers)
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(31,87))),"attack solinite"): return
	if not fly(Vector2i(35,86),sim.mother): return
	sim.selected.assign(sim.units.filter(func(u): return u.owner==0 and u.kind in [37,42]))
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(39,81))),"cover solinite harvest"): return
	sim.tick(3000*Sim.STEP_DT)
	if not check(sim.packs>0,"solinite deposit broken"): return
	# Fund the Computron base, school and Shield DOC in sector 36.
	var packs:=sim.packs
	sim.selected.assign(sim.explorers)
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(25,84))),"second pack"): return
	if not fly(Vector2i(29,86),sim.mother): return
	sim.tick(2500*Sim.STEP_DT)
	if not check(sim.packs>packs,"second solinite deposit broken"): return
	for point in [Vector2i(24,85),Vector2i(28,92),Vector2i(16,95)]:
		if not fly(point,sim.mother): return
		sim.tick(1600*Sim.STEP_DT)
	# Dismantle the starting outposts and let the shuttle collect the drops.
	for station in sim.units.duplicate():
		if station.owner==0 and station.kind>=50 and sim.cell_at(station.pos).x<40:
			sim.commands.destroy(station); sim.settle_units()
	for point in [Vector2i(16,100),Vector2i(29,110)]:
		if not fly(point,sim.mother): return
		sim.tick(1900*Sim.STEP_DT)
	# Eight Bomb Droids guard the western crystals and follow the flagship
	# as persistently as on the CD. The garrison clears them first.
	sim.selected.assign(sim.units.filter(func(u): return u.owner==0 and u!=sim.mother and u.mobile and u.kind in [33,37,42]))
	if not check(sim.commands.order(sim.nav.get_point_position(Vector2i(31,66))),"clear the droid post"): return
	sim.tick(2600*Sim.STEP_DT)
	# Gather the western crystals before leaving for the final battle.
	for point in [Vector2i(19,47),Vector2i(8,36)]:
		if not fly(point,sim.mother): return
		sim.tick(1500*Sim.STEP_DT)
	if not fly(Vector2i(10,79),sim.mother): return
	if not fly(Vector2i(54,107),sim.mother): return
	sim.tick(1100*Sim.STEP_DT)
	if not fly(Vector2i(40,75),sim.mother): return
	if not travel(42) or not reload_game(): return
	# Collect the crystals at the north gate before leaving for 43.
	if not fly(Vector2i(91,9),sim.mother): return
	sim.tick(3000*Sim.STEP_DT)
	for point in [Vector2i(83,9),Vector2i(99,10),Vector2i(111,54),Vector2i(116,42),Vector2i(135,31)]:
		if not fly(point,sim.mother): return
		sim.tick(800*Sim.STEP_DT)
	if not travel(43): return
	if not fly(Vector2i(18,81),sim.mother): return
	sim.tick(850*Sim.STEP_DT)

	# Hold the western approach and draw the two ComDroid groups into range.
	if not fly(Vector2i(30,65),sim.mother) or not build(48,Vector2i(25,65)): return
	for cell in [Vector2i(34,65),Vector2i(33,62),Vector2i(32,68),Vector2i(35,68)]:
		if not build(57,cell): return
	# The second group waits further east and would block the corridor.
	for lure in [Vector2i(46,60),Vector2i(56,60)]:
		var kills:=sim.campaign_stats[1]
		if not fly(lure,sim.mother) or not fly(Vector2i(26,61),sim.mother): return
		sim.tick(2000*Sim.STEP_DT)
		if not check(sim.campaign_stats[1]>kills,"destroy droids lured from %s"%lure): return
	# The droids are gone from the corridor. Run straight for the gate: under the
	# CD pursuit rule the northern detour and a stop for gas cost all shields.
	if not fly(Vector2i(60,60),sim.mother): return
	for dest in [44,34]:
		if not travel(dest): return
	# Draw the northern patrol back to cover before crossing the bottleneck.
	if not fly(Vector2i(126,93),sim.mother) or not build(48,Vector2i(120,93)): return
	for cell in [Vector2i(124,87),Vector2i(126,87),Vector2i(122,87)]:
		if not build(57,cell): return
	if not fly(Vector2i(121,77),sim.mother) or not fly(Vector2i(126,94),sim.mother): return
	sim.tick(1200*Sim.STEP_DT)
	# Collect gas for sector 36. A droid shuts the lane east of the first field,
	# so turn back in the dead end and go round by the north.
	for point in [Vector2i(139,69),Vector2i(126,94),Vector2i(129,11)]:
		if not fly(point,sim.mother): return
		if point.y!=94: sim.tick(500*Sim.STEP_DT)
	if not travel(35) or not reload_game(): return
	print("Live opening reached 35 with shields ",sim.mother.hp[0])
	# 35 takes up to 60 shields from a lone flagship, on the CD as well.
	# The rest of the tactical replay is for diagnosis only.
	if not extended: return

	if not build(48,Vector2i(7,45)) or not fly(Vector2i(15,33),sim.mother): return
	for cell in [Vector2i(17,38),Vector2i(19,38),Vector2i(16,36)]:
		if not build(57,cell): return
	sim.tick(1200*Sim.STEP_DT)
	for cell in [Vector2i(64,18),Vector2i(90,32),Vector2i(115,48)]:
		if not fly(cell,sim.mother): return
	if not travel(36) or not reload_game(): return
	# Keep out of the central droid patrol until shield repairs finish.
	var shield:=sim.mother.hp[0]
	if not fly(Vector2i(47,21),sim.mother) or not build(0,Vector2i(42,20)): return
	if not build(8,Vector2i(48,21)): return
	sim.tick(3600*Sim.STEP_DT)
	if not build(2): return
	sim.tick(2000*Sim.STEP_DT)
	if not check(sim.mother.hp[0]>shield,"Shield DOC repaired the flagship"): return
	print("Sector 36 shields ",shield," -> ",sim.mother.hp[0])
	if not travel(37) or not reload_game(): return
	print("Live opening reached 37 with shields ",sim.mother.hp[0])
	# Both enemy flagships guard the same corridor. Controller can hit
	# both without sending a scout through the batteries.
	if not cross_front_line(): return
	if not cross_buffer_zone(): return
	if not cross_honor_guard(): return
	# Approach the gap between the two flagships from the northeast.
	for point in [Vector2i(31,25),Vector2i(19,49)]:
		if not fly(point,sim.mother): return
	if not travel(57) or not reload_game(): return
	if not check(not sim.campaign_won and sim.units.filter(func(u): return u.objective).size()==5,"five Narvek modules still active"): return
	print("Live opening reached 57 with shields ",sim.mother.hp[0]," and stock ",sim.stock)

	if not hold_eastern_pass(): return
	print("Narvek assault repelled, stock ",sim.stock)

func hold_eastern_pass() -> bool:
	var kills:=sim.campaign_stats[1]
	if not fly(Vector2i(134,47),sim.mother): return false
	if not build(48,Vector2i(139,44)) or not build(16,Vector2i(139,51)): return false
	if not build(22): return false
	var laser:Sim.Unit=sim.last_built
	if not check(laser!=null and laser.kind==16,"Point Laser ready"): return false
	# Free the Nomad base after launch and cover both lanes from the west.
	sim.commands.destroy(sim.owned(71)); sim.settle_units()
	for y in [48,46,50,44]:
		for x in [130,132]:
			if not build(57,Vector2i(x,y)): return false
	if not fly(Vector2i(142,37),sim.mother) or not fly(Vector2i(134,47),laser): return false
	sim.tick(7500*Sim.STEP_DT)
	if not check(not sim.finished and laser.alive and sim.mother.alive,"survive Narvek assault"): return false
	if not check(sim.campaign_stats[1]>=kills+42,"repel Narvek fleet"): return false
	var attackers:=sim.units.filter(func(u): return u.owner>1 and u.campaign_tag>0)
	return check(attackers.is_empty() or (attackers.size()==1 and attackers[0].kind==10),"at most one Scrambler left")

func cross_front_line() -> bool:
	if not fly(Vector2i(23,71),sim.mother) or not build(48,Vector2i(18,70)): return false
	if not build(62,Vector2i(26,70)): return false
	# Remove the two flagships, then the two pairs of armed Switchers.
	for point in [Vector2i(74,73),Vector2i(133,65),Vector2i(133,69)]:
		for i in 8:
			if not build(63,point): return false
		if point.x==133: sim.tick(250*Sim.STEP_DT)
	if not check(37 in sim.completed and sim.mother.step_size==3,"front line engine upgrade"): return false
	if not check(not sim.units.any(func(u): return u.owner==3 and u.kind==35),"eastern guards defeated"): return false
	# M-160s draw the central batteries away from the flagship.
	if not build(59,Vector2i(29,72)): return false
	for i in 8:
		if not build(60): return false
	sim.selected.assign(sim.units.filter(func(u): return u.owner==0 and u.kind==42))
	if not check(sim.selected.size()==8 and sim.commands.order(sim.nav.get_point_position(Vector2i(104,75))),"M-160 escort"): return false
	sim.tick(175*Sim.STEP_DT)
	# Pass south of the eastern batteries to preserve engine speed in 48.
	if not fly(Vector2i(99,80),sim.mother) or not fly(Vector2i(124,78),sim.mother): return false
	return travel(38) and reload_game()

func cross_buffer_zone() -> bool:
	# Start at the western gate. The carriers can destroy the Nomad base
	# before the full treaty, so build after the first four projects.
	if not build(16,Vector2i(7,72)) or not build(24,Vector2i(5,66)): return false
	sim.tick(820*Sim.STEP_DT)
	if not build(27,Vector2i(8,64)): return false
	for i in 6:
		if not build(28): return false
	sim.selected.assign(sim.units.filter(func(u): return u.owner==0 and u.kind==20))
	if not check(sim.selected.size()==6 and sim.commands.order(sim.nav.get_point_position(Vector2i(90,71))),"Battlemech escort"): return false
	sim.tick(215*Sim.STEP_DT)
	if not check(not sim.lock_open and 48 not in sim.gates.values(),"south gate initially locked"): return false
	if not fly(Sim.FLAGSHIP_LOCK,sim.mother): return false
	if not check(sim.lock_open and 38 in sim.completed,"flagship opened the south gate"): return false
	return travel(48) and reload_game()

func cross_honor_guard() -> bool:
	if not fly(Vector2i(126,17),sim.mother) or not build(48,Vector2i(126,11)): return false
	if not build(62,Vector2i(122,17)): return false
	# Strike the western group first, then clear the northern passage.
	for i in 8:
		if not build(63,Vector2i(49,73)): return false
	for i in 9:
		if not build(63,Vector2i(75,41)): return false
	sim.tick(900*Sim.STEP_DT)
	if not fly(Vector2i(64,35),sim.mother) or not fly(Vector2i(35,54),sim.mother): return false
	# Use gas for the decoy base and reserve five asteroids for Point Laser.
	if not build(0,Vector2i(41,58)) or not fly(Vector2i(30,79),sim.mother): return false
	return travel(58) and reload_game()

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
	if not train_at_hq(): return
	if not fly(Vector2i(40,90),sim.mother) or not fly(Vector2i(35,86),sim.mother): return
	sim.tick(400*Sim.STEP_DT)
	# Collect gas and asteroids on the southern branch before returning west.
	for dest in [42,43,44,43,42,32,31,21]:
		if sim.sector_id==32 and not fly(Vector2i(40,75),sim.mother): return
		if not travel(dest): return
		clear_hostiles()
	if not fly(Vector2i(32,105),sim.mother): return
	if not build(0,Vector2i(37,105)) or not build(8,Vector2i(30,105)): return
	sim.tick(4000*Sim.STEP_DT)
	if not fly(Vector2i(33,92),sim.mother): return
	if not build(16,Vector2i(38,92)) or not build(24,Vector2i(31,92)): return
	sim.tick(4000*Sim.STEP_DT)
	if not build(27,Vector2i(34,96)) or not build(29): return
	if not check(not sim.lock_open and 20 not in sim.gates.values(),"21 locked after production"): return
	if not fly(Vector2i(2,102),sim.owned(21)): return
	if not check(sim.lock_open and 21 in sim.completed,"Bomb Droid unlock"): return
	if not travel(20) or not reload_game() or not travel(21): return
	check(sim.lock_open and 20 in sim.gates.values(),"persistent western gate")
