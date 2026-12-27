extends "world_layer.gd"

func _draw():
	if not sim: return
	var t:=sim.time
	for gate:Vector2i in sim.gates:
		var p:=sim.nav.get_point_position(gate)
		var offset:=Vector2(0,34 if gate.y==1 else -34) if gate.y in [1,119] else Vector2(30 if gate.x==0 else -30,0)
		halo(p,86,Color("53ff90"),.4+.2*sin(t*4))
		draw_string(ThemeDB.fallback_font,p+offset+Vector2(-12,5),str(sim.gates[gate]),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("89ffc2"))
