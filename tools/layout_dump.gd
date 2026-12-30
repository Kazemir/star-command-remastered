extends SceneTree
# Prints the rectangle of every Control in the main, HUD and menu scenes. Run it on
# the project and on an exported pack, see check_export.py. The export once
# dropped the height that the top bar inherits from its own scene.
const DIRS:=["res://scenes/hud/","res://scenes/menu/"]

func _initialize(): run.call_deferred()

func run():
	root.size=Vector2i(1440,900)
	var files:=["res://main.tscn"]
	for dir in DIRS:
		for file in ResourceLoader.list_directory(dir):
			if file.ends_with(".tscn"): files.append(dir+file)
	for file in files:
		var scene:PackedScene=load(file)
		var node:=scene.instantiate()
		# Scripts need the running game. Only the saved layout matters here.
		strip(node)
		var frame:=Control.new()
		frame.size=Vector2(1440,900)
		root.add_child(frame)
		frame.add_child(node)
		await process_frame
		dump(node,file.get_file())
		frame.queue_free()
	quit()

func strip(node:Node):
	node.set_script(null)
	for child in node.get_children(): strip(child)

func dump(node:Node,path:String):
	if node is Control: print("RECT %s %s %s"%[path,node.position.round(),node.size.round()])
	for child in node.get_children(): dump(child,path+"/"+child.name)
