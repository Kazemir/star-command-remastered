extends SceneTree
const Duel=preload("res://scripts/duel.gd")
var failures:=0
func check(ok:bool,what:String):
	if ok: print("OK  ",what)
	else:
		printerr("FAIL  ",what)
		failures+=1

func _initialize():
	var demo:=Duel.new()
	demo.sim.rng.seed=1234
	var b:=demo.base
	var s:=demo.sim.explorers[0]
	check(b.stats[10]==280 and s.stats[10]==180 and s.level==4,"CD values")
	check(not demo.battle.in_range(s,b) and not demo.battle.in_range(b,s),"outside both ranges")
	s.pos=b.pos-Vector2(250,0)
	check(demo.battle.in_range(b,s) and not demo.battle.in_range(s,b),"base reaches farther")
	s.pos=b.pos-Vector2(200,200)
	check(demo.battle.in_range(s,b),"DOS greater-axis check")
	s.pos=b.pos-Vector2(201,0)
	check(not demo.battle.in_range(s,b),"strict range boundary")
	b.readiness=10
	demo.battle.launch(b,s)
	demo.battle.launch(b,s)
	check(demo.battle.shots.size()==2 and b.readiness==-30,"double launch and reset")
	s.pos-=Vector2(50,30)
	for i in 180: demo.battle.update(Duel.DT)
	check(demo.battle.contacts==2 and s.hp[0]<30 and b.xp==0,"moving target and base hits")
	s.readiness=10
	s.spend_charge()
	for i in 143: demo.sim.step_units()
	check(b.readiness==9,"no second volley before 2.4 seconds")
	demo.sim.step_units()
	check(b.readiness==10 and s.readiness==-10,"40 shared DOS readiness updates")
	for i in 72: demo.sim.step_units()
	check(s.readiness==10,"promoted Explorer retains 60-update cycle")
	check(demo.sim.mother==null,"no BASIC flagship in duel")
	var squad:=Duel.new(4)
	check(squad.battle.acquire(squad.sim.explorers[0])==null,"no friendly fire")
	for size in [1,4]:
		var d:=Duel.new(size)
		d.sim.rng.seed=123
		d.start()
		d.advance(0.5)
		d.running=false
		var instant:=d.sim.time
		d.advance(1.0)
		check(d.sim.time==instant,"pause")
		d.start()
		for i in 3600:
			d.advance(Duel.DT)
			if not d.running: break
		print("size ",size," elapsed ",d.sim.time," contacts ",d.battle.contacts," scouts ",d.sim.explorers.size()," base ",d.base.hp[0])
		check(d.ended and not d.running and d.battle.shots.is_empty(),"round ends cleanly")
		check(d.base.alive==(size==1),"solo loss and group victory")
		check(d.sim.resources.values().has(103) and d.sim.resources.values().has(106),"crystal and solinite")
	print("Duel test failures: ",failures)
	quit(failures)
