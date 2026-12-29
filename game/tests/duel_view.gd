extends "res://scripts/hud.gd"

const Duel=preload("duel.gd")
const END:=Color("ff856f")
var duel:Duel
var effects:Texture2D
var origin:Vector2
var scale_factor:float
var selecting:=false
var start_point:Vector2

func text(s:String,pos:Vector2,sz:int,c:Color=WHITE,heavy:=false,width:float=-1,align:=HORIZONTAL_ALIGNMENT_LEFT):
	draw_string(bold if heavy else regular,pos,s,align,width,sz,c)

func center(s:String,area:Rect2,sz:int,c:Color=WHITE,heavy:=false):
	text(s,Vector2(area.position.x,area.get_center().y+sz*.34),sz,c,heavy,area.size.x,HORIZONTAL_ALIGNMENT_CENTER)

func panel(r:Rect2,fill:Color,edge:Color=LINE):
	draw_rect(r,fill)
	draw_rect(r,edge,false,1)

func meter(p:Vector2,w:float,k:float,col:Color):
	draw_rect(Rect2(p,Vector2(w,5)),Color("243849"))
	draw_rect(Rect2(p,Vector2(w*clampf(k,0,1),5)),col)

func marquee() -> Rect2:
	var end:=mouse.clamp(origin,origin+Duel.FIELD*scale_factor)
	return Rect2(start_point,end-start_point).abs()

signal closed

func advance(dt):
	duel.advance(dt)

func open(parent):
	setup(parent)
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	effects=load("res://assets/textures/projectiles.png")
	reset(1)

func reset(size:int, mobile_enemy:=false, support:=false):
	selecting=false
	duel=Duel.new(size,mobile_enemy,support)
	sim=duel.sim
	# The whole arena is on screen, so nothing sounds distant here.
	sim.sound.connect(func(n,_at): app.audio.play_sound(n))
	sim.voice.connect(app.audio.play_voice)

func action(key:String):
	match key:
		"exit": closed.emit()
		"again": reset(duel.count,duel.opponent.kind==33,duel.support)
		"size": reset(4 if duel.count==1 else 1,duel.opponent.kind==33,duel.support)
		"play":
			if duel.ended:
				reset(duel.count,duel.opponent.kind==33,duel.support)
				duel.start()
			elif duel.running: duel.running=false
			else: duel.start()

func handle(e:InputEvent):
	if e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_ESCAPE: action("exit")
			KEY_SPACE: action("play")
			KEY_R: action("again")
			KEY_G: action("size")
			KEY_V: reset(duel.count,duel.opponent.kind!=33,duel.support)
			KEY_B: reset(duel.count,duel.opponent.kind==33,not duel.support)
			KEY_2: sim.commands.group(true)
			KEY_X: duel.halt()
	if e is InputEventMouse: mouse=e.position
	if not e is InputEventMouseButton: return
	if not e.pressed:
		if e.button_index==MOUSE_BUTTON_LEFT and selecting:
			selecting=false
			var rect:=marquee()
			if rect.size.length()>3:
				sim.commands.select_box(Rect2((rect.position-origin)/scale_factor,rect.size/scale_factor),e.shift_pressed)
			else:
				var u:=sim.commands.point_unit((mouse-origin)/scale_factor,3)
				if u and u.owner==0 and u.kind in [55,68]:
					if u.kind==55:
						sim.battle.detonate(u)
						duel.running=true
					else: sim.commands.select_unit(u)
				elif u and u.mobile: sim.commands.select_unit(u,e.shift_pressed)
				else: sim.commands.group(true)
		return
	if e.button_index==MOUSE_BUTTON_LEFT:
		var key:=button_at(mouse)
		if key!="":
			action(key)
			app.audio.button_sound()
			return
	var world:=(mouse-origin)/scale_factor
	if duel.ended or not Rect2(Vector2.ZERO,Duel.FIELD).has_point(world): return
	if e.button_index==MOUSE_BUTTON_RIGHT:
		duel.command(world)
	elif e.button_index==MOUSE_BUTTON_LEFT:
		if e.ctrl_pressed or e.meta_pressed:
			sim.commands.destroy(sim.commands.point_unit(world,0))
			return
		start_point=mouse
		selecting=true

func control(key:String,label:String,box:Rect2,primary:=false):
	buttons[key]=box
	var over:=box.has_point(mouse)
	panel(box,CYAN if primary else (PANEL.lightened(.15) if over else PANEL),CYAN if over else LINE)
	center(label,box,16,BG if primary else WHITE,true)

func draw_field():
	draw_set_transform(origin,0,Vector2.ONE*scale_factor)
	var field:=Rect2(Vector2.ZERO,Duel.FIELD)
	draw_rect(field,Color("07172050"))
	draw_rect(field,LINE,false,1)
	for p:Vector2 in sim.resources:
		var entry:Sim.Deposit=sim.resources[p]
		var frame:Rect2=Deposits.mineral_frame(entry.code,entry.quantity-1,sim.mining.resource_frame(entry))
		draw_texture_rect_region(app.sector.resources.minerals,Rect2(p-Vector2(11,11),Vector2(23,23)),frame)
	for u in sim.units:
		var col:=CYAN if u.owner==0 else END
		var p:=u.pos
		if not u.course.is_empty():
			draw_dashed_line(p,u.course[-1],Color(CYAN,.5),1,4)
			draw_arc(u.course[-1],5,0,TAU,18,CYAN,1)
		var src:Rect2=app.sector.units.art(u)
		var flip:=not u.is_turret and not u.has_head and u.pads.is_empty() and u.facing>=8
		draw_set_transform(origin+p*scale_factor,0,Vector2(-1 if flip else 1,1)*scale_factor)
		var dest:=Rect2(-u.frame.size*.5,u.frame.size)
		var sheet:Texture2D=app.sector.units.sheet_for(u)
		draw_texture_rect_region(sheet,dest,src)
		app.sector.units.draw_head(self,sheet,u.kind,u.head_dir,src,dest)
		app.sector.units.draw_deck(self,u,dest)
		draw_set_transform(origin,0,Vector2.ONE*scale_factor)
		if u in sim.selected:
			for corner in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
				draw_texture_rect_region(app.sector.effects.selection,Rect2(u.bounds.position+corner*(u.frame.size-Vector2(5,5)),Vector2(5,5)),Rect2(corner*5,Vector2(5,5)))
		app.sector.units.draw_waves(self,u,sim.time)
		draw_rect(Rect2(p+Vector2(-20,-u.frame.size.y/2-2),Vector2(40,2)),LINE)
		draw_rect(Rect2(p+Vector2(-20,-u.frame.size.y/2-2),Vector2(40.0*u.hp[0]/maxi(1,u.maximum[0]),2)),col)
	duel.battle.draw_effects(self,effects,origin,scale_factor)
	draw_set_transform(Vector2.ZERO)
	for u in sim.units:
		if u.owner==0 and duel.count>1 and u.mobile: continue
		var p:Vector2=origin+(u.pos+Vector2.UP*36)*scale_factor
		var label:String="EXPLORER  "+RANKS[u.level-1] if u.kind==33 else ("MISSILE BASE" if u.kind==53 else u.title.to_upper())
		if u.kind==55: p.y+=72*scale_factor
		if u.kind==68: p.y-=28*scale_factor
		center(label,Rect2(p-Vector2(90,11),Vector2(180,22)),14,END if u.owner!=0 else CYAN,true)

func draw_info(u:Sim.Unit,p:Vector2):
	var col:=END if u==duel.opponent else CYAN
	var title:String="Explorer  "+RANKS[u.level-1] if u.kind==33 else u.title
	if u.kind==53: title="Missile Base"
	if u.mobile and duel.count>1: title+="    ·    В строю %d"%sim.explorers.size()
	text(title,p,20,col,true)
	text("Щит   %d / %d"%[u.hp[0],u.maximum[0]],p+Vector2(0,29),16,WHITE)
	meter(p+Vector2(0,40),222,float(u.hp[0])/maxi(1,u.maximum[0]),col)
	var extra:="Дальность   %d"%u.stats[10]
	if u.kind==68: extra="ПКМ — ремонт в точке" if u.readiness>=10 else "Перезарядка"
	if u.threshold>0 and u.level<7: extra+="     Опыт   %d / %d"%[u.xp,u.threshold]
	text(extra,p+Vector2(0,72),14,DIM)

func _draw():
	if not duel: return
	buttons.clear()
	var sz:=get_viewport_rect().size
	var y:=sz.y-148
	scale_factor=minf((sz.x-56)/Duel.FIELD.x,(y-98)/Duel.FIELD.y)
	origin=Vector2(sz.x/2,(y+76)/2)-Duel.FIELD*scale_factor*.5
	draw_field()
	if selecting and marquee().size.length()>3: draw_marquee(marquee())
	draw_rect(Rect2(0,0,sz.x,76),BG)
	text("Учебный бой",Vector2(32,47),25,WHITE,true)
	text("Попадания   %d"%duel.battle.contacts,Vector2(245,46),16,DIM)
	control("size","G    "+("Взять группу" if duel.count==1 else "Один корабль"),Rect2(sz.x-595,16,190,44))
	control("again","R    Сначала",Rect2(sz.x-391,16,160,44))
	control("exit","Esc    В BASIC",Rect2(sz.x-218,16,198,44))
	draw_rect(Rect2(0,y,sz.x,148),BG)
	if not sim.selected.is_empty(): draw_info(sim.selected[0],Vector2(34,y+44))
	else: text("Флот потерян" if sim.explorers.is_empty() else "Нет выделения",Vector2(34,y+56),20,END,true)
	draw_info(duel.opponent,Vector2(sz.x-262,y+44))
	var label:="Пробел    Начать бой" if sim.time==0 else ("Пробел    Пауза" if duel.running else "Пробел    Продолжить")
	if duel.ended: label="Пробел    Новый бой"
	control("play",label,Rect2(sz.x/2-138,y+22,276,46),true)
	center("ЛКМ по Bomb — взрыв, Matrix + ПКМ — ремонт" if duel.support else "ПКМ — движение или атака    ·    X — стоп",Rect2(0,y+77,sz.x,24),15,DIM)
	center("2 — группа   ·   V — враг   ·   B — станции",Rect2(0,y+103,sz.x,22),14,DIM)
	if sim.time>0 and not duel.running:
		var box:=Rect2(sz.x*.5-200,origin.y+28,400,60)
		panel(box,BG,CYAN)
		var message:="Победа   ·   Противник уничтожен" if not duel.opponent.alive else "Поражение   ·   Флот потерян"
		center(message if duel.ended else "Пауза",box,22,WHITE,true)
