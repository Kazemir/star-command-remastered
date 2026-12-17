extends SceneTree

const Campaign=preload("res://scripts/campaign.gd")
const Sim=preload("res://scripts/mission.gd")
var failures:=0
func check(test:bool,label:String):
	if not test:
		failures+=1
		print("FAIL ",label)
	else: print("OK ",label)

func _init():
	var c:=Campaign.new()
	c.path=OS.get_temp_dir().path_join("scr-jump-%d.save"%OS.get_process_id())
	var sim:=c.begin()
	check(not c.write_failed and c.current==32 and sim.cell_at(sim.mother.pos)==Vector2i(8,95),"begin at HQ")
	check(sim.mother.owner==0 and sim.stock[106]==10 and sim.stock[103]==1,"solo starting inventory")
	var charts:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/galaxy.json"))
	for id in charts:
		var field:=Sim.new(int(id))
		field.tick(1.0)
		check(field.mother.alive and field.mother.owner==0,"live flagship "+id)
		if int(id) in [21,38]:
			check(not field.lock_open and field.completed.is_empty(),"locked entrance "+id)
		if int(id)==38:
			field.mother.pos=field.nav.get_point_position(Vector2i(126,117))
			field.check_gates()
		if int(id)==21:
			field.spawn(21,0,field.nav.get_point_position(Vector2i(2,102)),"Bomb Droid")
			field.check_gates()
		for dest in charts[id].exits:
			check(int(dest) in field.gates.values(),"route "+id+" to "+dest)
		for gate in field.gates:
			field.mother.pos=field.nav.get_point_position(gate)
			field.jump_to=0
			field.check_gates()
			check(field.jump_to==field.gates[gate] and not field.nav.is_point_solid(gate),"gate %s %s"%[id,gate])
	var scout:=sim.explorers[0]
	var before:=scout.pos
	scout.pos=sim.nav.get_point_position(Vector2i(0,37))
	sim.check_gates()
	check(sim.jump_to==0,"scout cannot trigger jump")
	scout.pos=before
	var reachable:=false
	for exit_cell in sim.gates:
		if sim.order(sim.nav.get_point_position(exit_cell)):
			reachable=true
			break
	check(reachable,"a gate is accessible from spawn")
	sim.halt()
	var flags:=sim.units.filter(func(u): return u.objective)
	check(flags.size()==2 and sim.completed.is_empty(),"mega base has two mission components")
	var lethal:=PackedInt32Array([10000,0,0,0,0,0,0,0])
	sim.resolve_effect(flags[0],lethal,0)
	sim.check_gates()
	check(sim.completed.is_empty(),"partial destruction does not complete HQ")
	sim.resolve_effect(flags[1],lethal,0)
	sim.check_gates()
	check(sim.completed==[32],"HQ completed without killing Switcher")
	var enemy:=sim.spawn(53,2,Vector2(200,100),"Base")
	enemy.readiness=10
	sim.battle.launch(enemy,sim.mother)
	check(sim.battle.shots.size()==1,"reduced enemy missile salvo")
	sim.units.erase(enemy)
	sim.battle.shots.clear()
	sim.stock[103]=9
	sim.mother.hp[1]=65
	sim.terran.learn()
	var original:=sim.units.size()
	var gate:=Vector2i(0,37)
	sim.mother.pos=sim.nav.get_point_position(gate+Vector2i(3,0))
	check(sim.order(sim.nav.get_point_position(gate)),"order through west gate")
	sim.tick(5)
	check(sim.jump_to==31,"movement triggers jump")
	if sim.jump_to:
		var next:=c.jump(sim)
		check(next.cell_at(next.mother.pos)==Vector2i(155,37),"arrival retains row")
		check(next.stock[103]==sim.stock[103] and next.mother.hp[1]==sim.mother.hp[1] and next.terran.waves==sim.terran.waves,"carry player state")
		next.stock[103]=0
		next.mother.hp[0]=0
		var loaded:=Campaign.new()
		loaded.path=c.path
		loaded.read()
		next=loaded.restore()
		check(next.completed==[32],"completed sectors persist")
		check(next.mother.alive and next.stock[103]==sim.stock[103] and loaded.current==31,"restore after loss")
		next.mother.pos=next.nav.get_point_position(Vector2i(158,37))
		next.check_gates()
		var back:=loaded.jump(next)
		check(back.units.size()==original and back.discoveries.size()>=sim.discoveries.size(),"return to explored HQ")
		check(back.cell_at(back.mother.pos)==Vector2i(3,37) and loaded.checkpoint.visited==[32,31],"no duplicate visit")
	DirAccess.remove_absolute(c.path)
	print("Campaign test failures: ",failures)
	quit(failures)
