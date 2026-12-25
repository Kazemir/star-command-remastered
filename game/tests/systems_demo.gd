extends SceneTree

# Staged contacts for inspecting the HUD without adding attacks to BASIC.
func _initialize():
	call_deferred("demonstrate")

func demonstrate():
	var app=load("res://training.tscn").instantiate()
	root.add_child(app)
	app.session.enter_training()
	var sim=app.sim
	var mother=sim.mother
	var scout=sim.explorers.back()
	var other=sim.find_type(5)
	sim.rng.seed=1234
	app.zoom=2.3
	app.focus=Vector2(556,325)
	app.update_camera()
	app.audio.score.stop()
	app.hud.toast("Проверка подсистем   ·   Флагман до повреждений")
	await create_timer(2.0).timeout
	sim.contact(other,mother,PackedInt32Array([30,5,60,0,100,0,20,0]))
	app.hud.toast("Тестовый урон   ·   Двигатель 40/100, технологии 0/100")
	await create_timer(3.0).timeout
	sim.contact(other,mother,PackedInt32Array([0,0,0,0,15,0,0,0]))
	app.hud.toast("Технологии уже на нуле   ·   Щит теряет 15 единиц")
	await create_timer(2.6).timeout
	sim.commands.select_unit(scout)
	app.hud.toast("Разведчик   ·   Опыт Академии и попаданий складывается")
	sim.contact(other,scout,PackedInt32Array([0,0,5,0,0,0,0,0]))
	await create_timer(1.0).timeout
	for i in 30:
		if scout.level>=7: break
		sim.contact(scout,other,PackedInt32Array([0,0,0,0,0,0,0,0]))
		await create_timer(0.23).timeout
	app.hud.toast("Уровень VII   ·   Двигателю по-прежнему не хватает 5 единиц")
	await create_timer(2.5).timeout
	sim.commands.select_unit(mother)
	app.hud.toast("Флагман нельзя захватить   ·   Проверка потери управления")
	await create_timer(2.5).timeout
	sim.contact(other,mother,PackedInt32Array([0,0,0,0,0,0,100,0]))
	await create_timer(2.2).timeout
	quit()
