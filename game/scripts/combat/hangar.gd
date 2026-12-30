extends RefCounted

# Carrier decks and their craft. Combat owns the hangar, so the back
# reference is weak like in the mission components.
const Kind=preload("../kind.gd")
const Sim=preload("../mission.gd")
const Combat=preload("../combat.gd")
const Shots=preload("shots.gd")
const Fx=preload("../fx.gd")
const FIGHTER_SOUND:={Kind.DISRUPTOR_CARRIER:6,Kind.NOM_CARRIER:19,Kind.OBLITERATI:29,Kind.INFIL_CARRIER:41,Kind.OMNI_FIGHTER:33}
const FIGHTER_INTERVAL:={Kind.DISRUPTOR_CARRIER:15,Kind.NOM_CARRIER:3,Kind.OBLITERATI:10,Kind.INFIL_CARRIER:10,Kind.OMNI_FIGHTER:10}

var battle_ref:WeakRef
var battle:Combat:
	get: return battle_ref.get_ref()
var sim:Sim:
	get: return battle.sim

func _init(owner:Combat):
	battle_ref=weakref(owner)

var fighters:Array[Shots.Fighter]=[]
# Craft that docked this tick, kept for the impact pass.
var landed:Array[Shots.Fighter]=[]
# Craft at their drawn position, including the one that lands this tick.
var visible_fighters:Array[Shots.Fighter]=[]

# 0x1FD6B / 0x1FA32: docked craft prepare in parallel. On a target lock
# the landing animation runs backwards. Orders do not reset pad timers.
func sortie(u:Sim.Unit,v:Sim.Unit):
	var omni:=u.kind==Kind.OMNI_FIGHTER
	for pad in u.pads:
		if pad.away:
			pad.deck_frame=-1
			continue
		# 0x1FD76 / 0x1FA29 check target and pad timer only.
		if not v or pad.ticks<u.stats[8]:
			pad.ticks=mini(u.stats[8],pad.ticks+1)
			pad.frame=mini(pad.last,pad.frame+1)
		else:
			pad.frame-=1
		# The launch tick still blits frame zero (0x1F728). A landing
		# starts a new strip on the next pass, advancing to frame one.
		pad.deck_frame=pad.frame
		if pad.frame>0: continue
		pad.away=true
		var f:=Shots.Fighter.new()
		f.source=u
		f.pad=pad
		f.target=v
		f.pos=u.pos+pad.offset
		f.speed=2
		f.primary=4
		f.secondary=4 if omni else 13
		f.ammo=10 if omni else 5
		f.row=sim.data.wings[str(u.kind)][u.owner][2]
		fighters.append(f)
		if not omni: u.readiness=-150
		sim.sound.emit(Fx.LAUNCH_CRAFT,u.pos)

# 0x1E10C dispatches by fighter model. The two guided variants fire
# from the craft but credit the parent ship like the fixed shots.
func fighter_volley(f:Shots.Fighter):
	var kind:=f.source.kind
	if kind in [Kind.DISRUPTOR_CARRIER,Kind.INFIL_CARRIER]:
		for offset in ([4,-4] if kind==Kind.DISRUPTOR_CARRIER else [4]):
			var s:=Shots.Shot.new()
			s.source=f.source
			# The CD supplies a point and a null tracking target.
			s.endpoint=battle.aim_point(f.source,f.target)
			s.pos=Shots.on_grid(f)
			s.speed=3
			s.primary=f.primary
			s.secondary=posmod(f.primary+offset,16)
			s.direction=battle.step_vector(s.primary)
			s.model=f.source.stats[11]
			battle.shots.append(s)
	else:
		battle.fixed_shot(f.source,f.target,Shots.on_grid(f),12)
	f.ammo-=1
	f.cooldown=FIGHTER_INTERVAL[kind]
	sim.sound.emit(FIGHTER_SOUND[kind],f.pos)

func fly():
	var active:Array[Shots.Fighter]=[]
	visible_fighters.clear()
	for f in fighters:
		if not f.source.alive or f.source not in sim.units: continue
		# 0x2F5E1 draws the fighter before 0x2F65A moves or docks it.
		f.draw_pos=f.pos
		f.draw_heading=f.primary
		visible_fighters.append(f)
		if not battle.hostile(f.source,f.target): f.ammo=0
		var omni:=f.source.kind==Kind.OMNI_FIGHTER
		var returning:=f.ammo==0
		var destination:=f.source.pos+f.pad.offset if returning else f.target.aim+f.pos-Shots.on_grid(f)
		var delta:Vector2=(destination-f.pos).abs()
		var distance:=maxf(delta.x,delta.y)
		# 0x1E199: track the moving pad and brake inside 30 pixels.
		if returning and distance>0 and distance<6:
			landed.append(f)
			f.pad.away=false
			f.pad.ticks=0
			f.pad.frame=0
			continue
		var goal:=battle.sector(destination-f.pos)
		var primary_period:=4 if omni else 6
		var secondary_period:=11 if omni else 14
		if returning:
			primary_period=3
			secondary_period=3
			if distance>0 and distance<30:
				f.speed=1
				f.primary=goal
				secondary_period=1
		f.primary=battle.steer(f.primary,goal,primary_period)
		f.secondary=battle.steer(f.secondary,f.primary,secondary_period)
		f.direction=battle.step_vector(f.primary)
		f.pos+=(f.direction+battle.step_vector(f.secondary))*f.speed
		delta=(f.pos-destination).abs()
		if not returning and delta!=Vector2.ZERO and maxf(delta.x,delta.y)<100 and f.primary==goal and f.cooldown==0:
			fighter_volley(f)
		# 0x1E3AF decrements even on the firing tick.
		f.cooldown=maxi(0,f.cooldown-1)
		active.append(f)
	fighters=active
