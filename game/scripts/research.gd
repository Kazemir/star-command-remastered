extends RefCounted

# University IDs from SHIPINFO. Slots are local to a race, in DOS panel order.
const Kind=preload("kind.gd")
const COMPUTRON := Kind.PROGRAMMING
const NOMAD := Kind.BATTLE_SCHOOL
const TRIUM := Kind.EDUPLEX
const TERRAN := Kind.ACADEMY
const TELEPORTAL := 10
const WAVES := 5
const START := [0,1,8,9]
const PROJECTS := [2,3,4,5,6,7,10,11,14]
const TREATIES := {
	COMPUTRON: "Договор с компьютронами", NOMAD: "Договор с кочевниками",
	TRIUM: "Договор с Триум", TERRAN: "Договор с землянами"
}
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
	if slot>=1 and slot<=6: return race*Kind.SHIPS_PER_RACE+slot-1
	if slot==7: return Kind.CARRIERS[race]
	if slot in [12,13]: return race*Kind.SHIPS_PER_RACE+slot-3
	return {0:Kind.BASE,8:Kind.SCHOOL,9:Kind.TURRET,10:Kind.TELEPORTAL,11:Kind.FACTORY,14:Kind.STATION,15:Kind.STATION}[slot]+race

var waves := 0
var remaining := PROJECTS.duplicate()
var slots:Array = []
var university:int
var treaty := false
var next_university:int:
	get: return COMPUTRON+(university-COMPUTRON+1)%4
# Shared with the next panel so an already unlocked base skips the treaty (CD 0x11EA3).
var next_slots:Array

func treaty_title() -> String:
	return TREATIES[next_university]

func _init(kind:int):
	university=kind
	remaining.shuffle()
	if kind==TERRAN: slots=START.duplicate()

func total() -> int:
	return PROJECTS.size()+int(treaty or 0 not in next_slots)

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
		next_slots.append(0)
		return treaty_title()
	var slot:int=remaining.pop_back()
	slots.append(slot)
	if slot==11: slots.append_array([12,13])
	if slot==14: slots.append(15)
	return PANEL[university][slot]
