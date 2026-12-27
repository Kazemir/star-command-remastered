extends "world_layer.gd"

const effects=preload("res://assets/textures/projectiles.png")
const shuttle_sprite=preload("res://assets/textures/shuttle.png")
const selection=preload("res://assets/textures/selection.png")
const Deposits=preload("resources.gd")
var resources:Deposits
var pulses:Array=[]
var zoom:=1.8

func setup(model:Sim,deposits:Deposits):
	sim=model
	resources=deposits
	sim.pulse.connect(on_pulse)

func on_pulse(point:Vector2,color:Color):
	pulses.append([point,color,sim.time])

func draw_selection(bounds:Rect2):
	var patch:=Vector2(5,5)
	for corner:Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
		var pos:=bounds.position+corner*(bounds.size-patch)
		draw_texture_rect_region(selection,Rect2(pos,patch),Rect2(corner*patch,patch))

func draw_shuttle(craft:Sim.Shuttle):
	if craft.cargo and not craft.cargo.fragment:
		resources.draw_mineral(self,craft.cargo,craft.pos+craft.cargo_offset)
	var frame:=mini(craft.primary,16-craft.primary)
	draw_set_transform(craft.pos,0,Vector2(-1 if craft.primary>8 else 1,1))
	draw_texture_rect_region(shuttle_sprite,Rect2(-11,-11,23,23),Rect2(frame*23,0,23,23))
	draw_set_transform(Vector2.ZERO)
	if craft.cargo and craft.cargo.fragment:
		resources.draw_mineral(self,craft.cargo,craft.pos+craft.cargo_offset)

func _draw():
	if not sim: return
	var t:=sim.time
	if sim.battle: sim.battle.draw_effects(self,effects,Vector2.ZERO,1.0)
	for u in sim.units:
		for craft in u.shuttles: draw_shuttle(craft)
	resources.draw_deposits(self,true)
	for u in sim.selected: draw_selection(u.bounds)
	for n in range(pulses.size()-1,-1,-1):
		var pulse: Array = pulses[n]
		var k:float = (t-pulse[2])/.7
		if k>1: pulses.remove_at(n)
		else:
			draw_arc(pulse[0],6+28*k,0,TAU,32,Color(pulse[1],1-k),2/zoom,true)
			halo(pulse[0],22,pulse[1],.35*(1-k))
