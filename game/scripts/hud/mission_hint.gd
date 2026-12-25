@tool
extends "card_canvas.gd"

var heading:=""
var message:=""
var lines:Array[String]=[]

func _ready():
	super()
	$Body.resized.connect(wrap_message)
	if Engine.is_editor_hint() or get_parent()==get_tree().root:
		var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/basic.json"))
		set_entry(data.hints[0])

func present(entry:Dictionary):
	show()
	set_entry(entry)

func set_entry(entry:Dictionary):
	if heading==entry.title and message==entry.text: return
	heading=entry.title
	message=entry.text
	wrap_message()

func wrap_message():
	lines.assign([""])
	for word in message.split(" "):
		var line:=(lines[-1]+" "+word).strip_edges()
		if ThemeDB.fallback_font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x>$Body.size.x:
			lines.append(word)
		else: lines[-1]=line
	size.y=80+21*lines.size()
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	panel(Rect2(Vector2.ZERO,size),Color("081725f5"))
	text(heading,$Heading.position+Vector2(0,18),19,Hud.WHITE,true)
	for i in lines.size(): text(lines[i],$Body.position+Vector2(0,15+i*21),15,Hud.DIM)
	text("F — дальше     ·     ЛКМ — скрыть",$Footer.position+Vector2(0,30),13,Hud.AMBER)
