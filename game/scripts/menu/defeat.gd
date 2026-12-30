extends Control

signal sound_requested(fx:int)
signal confirmed

const Fx=preload("../fx.gd")
const SOUNDS:=[Fx.SMALL_LOSS,Fx.LOSS,Fx.LARGE_LOSS]
var elapsed:=0.0
var sound_index:=0

func start():
	elapsed=0.0
	sound_index=0
	advance(0.0)

# CD 0x3201A. Use unscaled time for the three effects and the input delay.
func advance(dt:float):
	elapsed+=dt
	while sound_index<SOUNDS.size() and elapsed+0.000001>=sound_index*0.1:
		sound_requested.emit(SOUNDS[sound_index])
		sound_index+=1

func handle(e:InputEvent):
	if elapsed+0.000001<0.3: return
	var key_down:bool=e is InputEventKey and e.pressed and not e.echo
	var click:bool=e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]
	if key_down or click: confirmed.emit()
