@tool
extends "card_canvas.gd"

var app
var problem:=""
var order:=-1

func present(parent):
	app=parent
	order=app.controls.placing
	show()
	queue_redraw()

func _draw():
	if not is_node_ready(): return
	if not app:
		var demo:=Rect2(size*.5-Vector2(42,42),Vector2(84,84))
		draw_rect(demo,Color(Hud.CYAN,.12))
		draw_rect(demo,Hud.CYAN,false,2)
		draw_tip(Hud.CYAN)
		return
	if order<0 or order!=app.controls.placing: return
	var id:=order
	var sim:Sim=app.sim
	var mouse:Vector2=app.controls.pointer
	problem=""
	if id%16==15 and id!=15:
		var ability:String=Sim.Research.PANEL[58+floori(id/16.0)][15]
		var reach:float=50*app.zoom
		draw_rect(Rect2(mouse-Vector2.ONE*reach,Vector2.ONE*reach*2),Hud.CYAN if id==47 else Hud.AMBER,false,2)
		center(ability+" · ЛКМ — запуск    ПКМ — отмена",$Ability.get_rect(),16,Hud.AMBER,true)
		return
	var area:=sim.construction.site(id,app.unproject(mouse))
	problem=sim.construction.restriction(id)
	if problem.is_empty(): problem=sim.construction.site_issue(area,id)
	var col:=Hud.CYAN if problem.is_empty() else Hud.TINTS[0]
	var rect:=Rect2(app.project(area.position),area.size*app.zoom)
	var bounds:Rect2=$Playfield.get_rect()
	var reach:float=sim.mother.stats[10]*app.zoom
	var zone:=Rect2(app.project(sim.mother.pos)-Vector2.ONE*reach,Vector2.ONE*2*reach)
	if id==15: zone=Rect2()
	if zone.intersects(bounds): draw_rect(zone.intersection(bounds),Color(Hud.CYAN,.05))
	for edge in [zone.position,zone.end]:
		if not zone.intersects(bounds): break
		if edge.x>=bounds.position.x and edge.x<=bounds.end.x:
			draw_line(Vector2(edge.x,maxf(bounds.position.y,zone.position.y)),Vector2(edge.x,minf(bounds.end.y,zone.end.y)),Color(Hud.CYAN,.45))
		if edge.y>=bounds.position.y and edge.y<=bounds.end.y:
			draw_line(Vector2(zone.position.x,edge.y),Vector2(zone.end.x,edge.y),Color(Hud.CYAN,.45))
	var sprite:Array=sim.data.sprites[str(Sim.Research.kind_for(id))]
	var src:=Rect2(0,sprite[0],sprite[1],sprite[2])
	var sheet:Texture2D=app.sector.units.atlas
	var kind:int=Sim.Research.kind_for(id)
	if kind in Sim.PADS: sheet=app.sector.units.carriers
	if kind in Sim.HEAD_OFFSETS: sheet=app.sector.units.swivels
	if kind>=50 and kind<=53: sheet=app.sector.units.turrets
	if Sim.is_facility(kind): sheet=app.sector.units.facilities
	if kind in Sim.STATION_FRAMES:
		sheet=app.sector.units.stations
		src.position.x=46*(roundi(sim.time*Sim.STEP_HZ)%Sim.STATION_FRAMES[kind])
	var hull:=src
	var clip:=rect.intersection(bounds)
	src.position+=(clip.position-rect.position)/app.zoom
	src.size=clip.size/app.zoom
	draw_texture_rect_region(sheet,clip,src,Color(col,.8))
	app.sector.units.draw_head(self,sheet,kind,0,hull,rect,bounds,Color(col,.8))
	draw_rect(clip,Color(col,.12))
	draw_rect(clip,col,false,2)
	draw_tip(col)

func draw_tip(col:Color):
	var tip:Rect2=$Tip.get_rect()
	panel(tip,Hud.BG)
	var action:="ЛКМ — переместить Foldspacer" if order==15 else "ЛКМ — построить"
	center((problem if problem else action)+"    ·    ПКМ или Esc — отмена",tip,16,col,true)
