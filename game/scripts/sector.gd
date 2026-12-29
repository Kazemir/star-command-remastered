extends Node2D

const Units=preload("world/units.gd")
const Resources=preload("world/resources.gd")
const Effects=preload("world/effects.gd")
const Fog=preload("world/fog.gd")
const Sim=preload("mission.gd")
@onready var units:Units=$Units
@onready var resources:Resources=$Resources
@onready var effects:Effects=$Effects
@onready var fog:Fog=$Fog
var hover:Sim.Unit

func _ready():
	# F6 on the sector scene shows a static BASIC field without the menu.
	if get_parent()==get_tree().root:
		setup(Sim.new())
		var camera=preload("res://scenes/world/field_camera.tscn").instantiate()
		add_child(camera)
		camera.update_camera()

func setup(model:Sim):
	$Terrain.setup(model)
	$Gates.sim=model
	resources.sim=model
	units.sim=model
	effects.setup(model,resources)
	fog.setup(model)
	refresh()

func refresh():
	fog.refresh_fog()
	$Terrain.refresh()
	$Gates.queue_redraw()
	units.queue_redraw()
	resources.queue_redraw()
	effects.queue_redraw()
