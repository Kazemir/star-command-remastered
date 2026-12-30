extends Node2D
const Units=preload("world/units.gd")
const Deposits=preload("world/resources.gd")
const Sim = preload("mission.gd")
const BG := Color("08131f")
const PANEL := Color("101f30")
const LINE := Color("2a4256")
const WHITE := Color("f1f7fc")
const DIM := Color("98afc4")
const CYAN := Color("65f2da")
const AMBER := Color("ffc071")
const SKY := Color("76d5ff")
const TOP := 60
const BASE := 166
const COMMANDS := {"0":"Enter  Флагман","2":"X   Стоп","3":"F   Подсказки","4":"E   Следить"}
const FACTION_NAMES:=["Компьютроны","Кочевники","Триум","Земляне"]
const INDUSTRY=preload("res://assets/textures/production.png")
var traits:Array=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/traits.json"))
@onready var top_bar=get_node_or_null("Layout/TopBar")
@onready var selection_card=get_node_or_null("Layout/SelectionCard")
@onready var build_card=get_node_or_null("Layout/BuildCard")
@onready var production=get_node_or_null("Layout/Production")
const Main=preload("main.gd")
var app:Main
var sim: Sim
var regular: Font
var bold: FontVariation
var buttons := {}
@onready var minimap=get_node_or_null("Layout/Minimap")
@onready var command_bar=get_node_or_null("Layout/CommandBar")
@onready var mission_hint=get_node_or_null("Layout/MissionHint")
@onready var notification=get_node_or_null("Layout/Notification")
@onready var placement=get_node_or_null("Layout/PlacementPreview")
@onready var pause_menu=get_node_or_null("Layout/PauseMenu")
var hint_index:=-1
var card:Rect2:
	get: return mission_hint.get_global_rect() if mission_hint.visible else Rect2()
var mouse:=Vector2.ZERO

# A thinner line can fall between the pixels of a small window and vanish.
static func frame(canvas:CanvasItem,box:Rect2,color:Color):
	var pixel:=1.0/canvas.get_viewport().get_final_transform().get_scale().x
	canvas.draw_rect(box,color,false,maxf(1.0,pixel*1.01))

func setup(parent:Main):
	app=parent
	sim=app.sim
	regular=ThemeDB.fallback_font
	bold=FontVariation.new()
	bold.base_font=regular
	bold.variation_embolden=.65

	if production:
		get_viewport().size_changed.connect(layout_hud)
		layout_hud()

func layout_hud():
	var viewport_size:=get_viewport_rect().size
	$Layout.size=viewport_size

func toast(value:String,duration:=3.0):
	notification.notify_player(value,duration)

const RANKS := ["I","II","III","IV","V","VI","VII"]
const TINTS := [Color("ff6865"),Color("f7c454"),Color("d187ef"),CYAN]

func update_panels():
	top_bar.present(sim,app.controls.faction,app.audio.muted,mouse)
	minimap.present(sim,app.world_rect())
	selection_card.present(sim,app.sector.units,traits,mouse)
	command_bar.present(sim,mouse)
	production.update_state(sim,app.controls.faction,app.controls.placing,mouse)
	buttons.merge(top_bar.buttons)
	buttons.merge(command_bar.buttons)
	buttons.merge(production.buttons)

func update_overlays(y:float):
	if hint_index>=0 and not sim.finished:
		mission_hint.present(sim.data.hints[hint_index])
		buttons.mission=card
	else:
		mission_hint.hide()
	var blocked:bool=app.session.paused or sim.finished
	if production.hovered>=0 and not blocked:
		var anchor:Vector2=production.position+Vector2(production.size.x-6,-57)
		build_card.present(production.hovered,sim,traits,anchor)
	else:
		build_card.hide()
	if not blocked and app.controls.placing>=0 and not app.controls.over_hud():
		placement.present(app)
	else:
		placement.hide()
	notification.present(app.sector.hover,blocked or app.controls.dragging or app.controls.placing>=0 or mouse.y>=y)
	if blocked: buttons.clear()
	if (app.session.paused and not sim.finished) or (sim.finished and not sim.sector_id and not sim.battle.fx.destruction.active()):
		pause_menu.present(sim,mouse)
		buttons.merge(pause_menu.buttons)
	else:
		pause_menu.hide()

func draw_marquee(area:Rect2):
	# A single physical pixel, even at fractional viewport scales.
	draw_rect(area,Color("ff0065"),false,-1.0)

func _draw():
	if not app: return
	buttons.clear()
	var sz:=get_viewport_rect().size
	mouse=app.controls.pointer
	var y:=sz.y-BASE
	update_panels()
	update_overlays(y)
	if app.controls.dragging: draw_marquee(app.controls.box())

func button_at(pos:Vector2) -> String:
	for k in buttons:
		if buttons[k].has_point(pos): return k
	return ""

func _process(dt):
	if notification: notification.remaining=maxf(0,notification.remaining-dt)
	queue_redraw()
