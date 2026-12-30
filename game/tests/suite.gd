extends SceneTree
# Shared by the suites that run without a window.
const Mission=preload("res://scripts/mission.gd")
const Fx=preload("res://scripts/fx.gd")
var failures:=0

func check(result:bool, case:String):
	if not result:
		printerr("FAIL  ",case)
		failures+=1
	else: print("OK  ",case)

func finish():
	print("Failures: ",failures)
	quit(failures)

# One tick of the flagship alone: its slot in the gun pass, then charging
# and the shuttles.
func harvest(sim,flagship=null):
	for u in sim.units.filter(func(u): return u==flagship if flagship else u==sim.mother or (u.kind==6 and sim.sector_id and u.owner>1)):
		sim.mining.work(u)
		if u.readiness<10: u.recharge(sim.rng.randi())
	sim.mining.fly()
