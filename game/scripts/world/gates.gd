extends "world_layer.gd"

# The green glow is part of the CD map, see terrain.gd. The port only adds
# the number of the next sector.
func _draw():
	if not sim: return
	for gate:Vector2i in sim.gates:
		draw_string(ThemeDB.fallback_font,label_center(gate)+Vector2(-30,6),str(sim.gates[gate]),HORIZONTAL_ALIGNMENT_CENTER,60,16,Color("89ffc2"))

# find_gates() keeps the second tile of a horizontal gate and the third of a
# vertical one. Both are five tiles long and lie on the edge of the map.
static func label_center(gate:Vector2i) -> Vector2:
	const INSET:=44.0
	if gate.y in [1,119]: return Vector2((gate.x+1.5)*Sim.CELL,INSET if gate.y==1 else Sim.WORLD.y-INSET)
	return Vector2(INSET if gate.x==0 else Sim.WORLD.x-INSET,(gate.y+.5)*Sim.CELL)
