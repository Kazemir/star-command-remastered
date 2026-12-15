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

# Ship IDs advance by eleven per race. Station IDs advance by role.
# The final button uses the seventh SHIPINFO record of the preceding station.
static func kind_for(id:int) -> int:
	var race:=floori(id/16.0)
	var slot:=id%16
	if slot>=1 and slot<=6: return race*11+slot-1
	if slot==7: return race*11+7
	if slot in [12,13]: return race*11+slot-3
	return {0:70,8:58,9:50,10:54,11:62,14:66,15:66}[slot]+race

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
