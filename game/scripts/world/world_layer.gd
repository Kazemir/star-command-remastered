extends Node2D

const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
var sim:Sim
var glow:GradientTexture2D

func _ready():
	glow = GradientTexture2D.new()
	glow.width = 96
	glow.height = 96
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(.5,.5)
	glow.fill_to = Vector2(1,.5)
	glow.gradient = Gradient.new()
	glow.gradient.offsets = PackedFloat32Array([0,.28,.7,1])
	glow.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,.42),Color(1,1,1,.06),Color(1,1,1,0)])

func halo(p:Vector2, radius:float, color:Color, intensity:float):
	draw_texture_rect(glow,Rect2(p-Vector2.ONE*radius,Vector2.ONE*radius*2),false,Color(color,intensity))
