extends RefCounted

# University IDs from SHIPINFO. Slots are local to a race, in DOS panel order.
const COMPUTRON := 58
const NOMAD := 59
const TRIUM := 60
const TERRAN := 61
const TELEPORTAL := 10
const WAVES := 5
const START := [0,1,8,9]
const PROJECTS := [2,3,4,5,6,7,10,11,14]
const PANEL := {
	COMPUTRON: ["Computron Base","XPLR","Shield DOC","Reflex Weapon","Tech Disruptor","EMP Launcher","Penetrator","Disruptor Carrier",
		"Programming","Techpost","Teleportal","Droid Factory","ComDroid","Scrambler","Foldspacer","Foldspace"],
	NOMAD: ["Nomad Base","Scout","Engine Repair","Droid Launcher","Spreadfire","Rifleman","Point Laser","Nom Carrier",
		"Battle School","Mass Driver","Bomb","Droid Builder","Battlemech","Bomb Droid","Torpedo Base","Torpedo"],
	TRIUM: ["Trium Base","Tri-Scout","Re-Master","Harasser","Cloaker","Obliterator","Devastator","Obliterati",
		"Eduplex","Obliteroid","Omni-Fighter","Droidium","Oculoid","Evaser","Repair Matrix","Omni-Repair"],
	TERRAN: ["Terran Base","Explorer","Tech Repair","Switcher","Nuker","ROC4","Infiltrator","Infil Carrier",
		"Academy","Missile Base","Target","Droid HQ","M-160","Special Ops","StatCon","Controller"]
}

var waves := 0
var remaining := PROJECTS.duplicate()
var slots:Array = []
var university:int
var treaty := false

func _init(kind:int):
	university=kind
	remaining.shuffle()
	if kind==TERRAN: slots=START.duplicate()

func total() -> int:
	# Only the first BASIC treaty has been verified.
	return PROJECTS.size()+int(university==TERRAN)

func completed() -> int:
	return PROJECTS.size()-remaining.size()+int(treaty)

func progress() -> float:
	return (completed()+float(waves)/WAVES)/total()

func learn() -> String:
	if completed()==total(): return ""
	waves+=1
	if waves<WAVES: return ""
	waves=0
	if remaining.is_empty():
		treaty=true
		return "Договор с компьютронами"
	var slot:int=remaining.pop_back()
	slots.append(slot)
	if slot==11: slots.append_array([12,13])
	if slot==14: slots.append(15)
	return PANEL[university][slot]
