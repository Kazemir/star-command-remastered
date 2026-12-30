extends RefCounted

const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
const Fx=preload("../fx.gd")

# The mission owns its components. A strong back reference would keep
# every visited sector and its navigation grids alive after a jump.
var model_ref:WeakRef
var sim:Sim:
	get: return model_ref.get_ref()

func _init(model:Sim):
	model_ref=weakref(model)
