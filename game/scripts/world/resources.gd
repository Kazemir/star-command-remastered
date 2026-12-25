extends "world_layer.gd"

const minerals=preload("res://assets/textures/resources.png")

static func mineral_frame(code:int, variant:int, tick:int) -> Rect2:
	var index:=0
	match code:
		102,103: index=(code-102)*48+variant*16+tick%16
		104,105: index=96+(code-104)*24+variant*8+tick%8
		106: index=144+tick%16
	return Rect2(index%16*23,floori(index/16.0)*23,23,23)

func draw_mineral(canvas:CanvasItem,entry:Sim.Deposit,pos:Vector2):
	var src:=mineral_frame(entry.code,entry.quantity-1,sim.mining.resource_frame(entry))
	canvas.draw_texture_rect_region(minerals,Rect2(pos-Vector2(11,11),src.size),src)

func _draw():
	if not sim: return
	var t:=sim.time
	for p:Vector2 in sim.resources:
		draw_mineral(self,sim.resources[p],p)
	for gate:Vector2i in sim.gates:
		var p:=sim.nav.get_point_position(gate)
		var offset:=Vector2(0,34 if gate.y==1 else -34) if gate.y in [1,119] else Vector2(30 if gate.x==0 else -30,0)
		halo(p,86,Color("53ff90"),.4+.2*sin(t*4))
		draw_string(ThemeDB.fallback_font,p+offset+Vector2(-12,5),str(sim.gates[gate]),HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("89ffc2"))
