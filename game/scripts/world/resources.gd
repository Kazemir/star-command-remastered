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

# CD 0x2F5B0 draws ordinary pickups before projectiles and shuttles.
# Solinite fragments (117) belong to the later pass at 0x2F612.
func draw_deposits(canvas:CanvasItem,fragments:bool):
	for p:Vector2 in sim.resources:
		var entry:=sim.resources[p]
		if entry.fragment==fragments:
			draw_mineral(canvas,entry,p)

func _draw():
	if sim: draw_deposits(self,false)
