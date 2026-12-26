extends Camera2D

const Hud=preload("../hud.gd")
const Sim=preload("../mission.gd")
const START_FOCUS:=Vector2(504,364)
const START_ZOOM:=1.8
var focus:=START_FOCUS
var placement:=Rect2i()
var preferred_zoom:=START_ZOOM
var magnification:float:
	get:
		if not placement.has_area(): return preferred_zoom
		var field:=get_viewport().get_visible_rect().size-Vector2(0,Hud.TOP+Hud.BASE)
		var fit:=field/(Vector2(placement.size)*Sim.CELL)
		return minf(preferred_zoom,minf(fit.x,fit.y))
	set(value): preferred_zoom=value
@onready var sky:ColorRect=$Backdrop/Sky

func menu_background():
	sky.material.set_shader_parameter("camera",Vector2.ZERO)

func view_center() -> Vector2:
	return (get_viewport().get_visible_rect().size+Vector2(0,Hud.TOP-Hud.BASE))*.5

func world_rect() -> Rect2:
	var s:Vector2=(get_viewport().get_visible_rect().size-Vector2(0,Hud.TOP+Hud.BASE))/magnification
	return Rect2(focus-s*.5,s)

func update_camera():
	if placement.has_area(): focus=Rect2(placement).get_center()*Sim.CELL
	var edge:=world_rect().size*.5
	focus=focus.clamp(edge,Sim.WORLD-edge)
	zoom=Vector2.ONE*magnification
	position=focus+Vector2(0,(Hud.BASE-Hud.TOP)*.5/magnification)
	force_update_scroll()
	sky.material.set_shader_parameter("camera",focus)

func project(point:Vector2) -> Vector2:
	return view_center()+(point-focus)*magnification

func unproject(point:Vector2) -> Vector2:
	return focus+(point-view_center())/magnification

func zoom_at(pointer:Vector2,amount:float):
	var old := unproject(pointer)
	var size:=get_viewport().get_visible_rect().size
	var minimum:=maxf(size.x/Sim.WORLD.x,(size.y-Hud.BASE-Hud.TOP)/Sim.WORLD.y)
	magnification=clampf(magnification*amount,maxf(.53,minimum),3.7)
	focus+=old-unproject(pointer)
