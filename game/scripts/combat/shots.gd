extends RefCounted

# Projectiles and carrier craft. Movement and impacts belong to combat.gd.
const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")

class Shot extends Sim.Guided:
	# CD keeps every round, repair charge and fighter in one list. The serial
	# restores its launch order across the separate arrays of the port.
	static var launched:=0
	var serial:int
	# CD +0x80 is fixed at launch for interception. Impact uses +4.
	var launch_owner:=-1
	var source:Sim.Unit:
		set(value):
			source=value
			if value: launch_owner=value.owner
	var target:Sim.Unit
	var endpoint:Vector2
	var flight_pos:Vector2
	var remaining:=0
	var extra_radius:=5
	var turn_period:=4
	var fixed:=false
	var durability:=10
	var model:int
	var ticks:=0
	var arrived:=false

	func _init():
		launched+=1
		serial=launched

	static func earlier(a:Shot,b:Shot) -> bool: return a.serial<b.serial

	# 0x1DE12 increments animated strips before drawing. Model 28 holds
	# its expanded shape by repeating the final three frames.
	func sprite() -> Rect2:
		var frame:=mini(primary,16-primary)
		match model:
			1,7,11,17,22,31: frame=ticks%3
			4,29,34: frame=ticks%16
			12: frame=primary
			15,28: frame=ticks if ticks<16 else 13+(ticks-13)%3
		if model>=114: return Rect2(frame*46,39*23+(model-114)*46,46,46)
		return Rect2(frame*23,model*23,23,23)

	func mirrored() -> bool:
		return primary>8 and model not in [1,4,7,11,12,15,17,22,28,29,31,34]

# A craft keeps the centre of its 23 pixel sprite. Rounds use whole pixels.
static func on_grid(f:Fighter) -> Vector2:
	return f.pos if f.source.kind==Kind.OMNI_FIGHTER else f.pos+Vector2(-.5,.5)

class Fighter extends Shot:
	var row:=0
	var pad:Sim.Pad
	var draw_pos:Vector2
	var draw_heading:int
	var ammo:int
	var cooldown:=0
