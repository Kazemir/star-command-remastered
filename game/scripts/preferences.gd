extends RefCounted

const PATH:="user://settings.cfg"
const DEFAULTS:={
	"sound":false, "music":80, "effects":80, "voices":80,
	"speed":1, "camera":100, "fullscreen":false,
}
const RATES:=[0.5,1.0,2.0]
var values:=DEFAULTS.duplicate()
var path:=PATH
var save_error:=false
var rate:float:
	get: return RATES[values.speed]

func read():
	var file:=ConfigFile.new()
	if path.is_empty() or file.load(path)!=OK: return
	for key in DEFAULTS:
		var v=file.get_value("game",key,DEFAULTS[key])
		if typeof(v)!=typeof(DEFAULTS[key]): continue
		match key:
			"speed": values[key]=clampi(v,0,2)
			"camera": values[key]=clampi(v,50,200)
			"sound","fullscreen": values[key]=v
			_: values[key]=clampi(v,0,100)

func save():
	if path.is_empty(): return
	var file:=ConfigFile.new()
	for key in DEFAULTS: file.set_value("game",key,values[key])
	save_error=file.save(path)!=OK
	if save_error: push_warning("Не удалось сохранить настройки")

func volume(channel:String,base_db:float) -> float:
	var amount:int=values[channel]
	return base_db+linear_to_db(amount/80.0) if amount else -80.0
