extends "res://tests/lan_duel_smoke.gd"
func make_probe() -> Node:
	return Probe.new()
func test_protocol() -> String:
	return "heavy-shield-hit-test"
func shared_shield(peer: int) -> bool:
	return probe.observed.get("vitals",{}).has(peer) and absf(float(probe.observed.vitals[peer].shield)-room.combat.proxies[peer].shield_time) < 0.3 and int(probe.observed.vitals[peer].health) == room.combat.proxies[peer].health
func run() -> void:
	var hosting := OS.get_cmdline_user_args().has("host")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = test_protocol()
	probe = make_probe()
	probe.name = "Probe"
	probe.test = self
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == 2), "Ready peers"):
		return
	room = lobby.active_room
	if not hosting:
		var deadline := Time.get_ticks_msec()+30000
		while not probe.done and Time.get_ticks_msec()<deadline:
			probe.report.rpc_id(1,{"vitals":room.duel_vitals,"phase":room.phase})
			await create_timer(0.03).timeout
		if not check(probe.done and await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Completed and host closed"):
			return
		print("PASS LAN shield guest: real heavy fire and synchronized shield/health state")
		quit()
		return
	if not check(await until(func(): return probe.observed.get("phase") == "ready"), "Guest observes readiness before host Start"):
		return
	room.begin_game()
	if not check(await until(func(): return room.phase == "running" and probe.observed.get("phase") == "running"), "Countdown completes"):
		return
	for animal in room.combat.moose:
		animal.set_physics_process(false)
		animal.position = Vector2(-1000,-1000)
	await lane()
	var guest: int = lobby.multiplayer.get_peers()[0]
	var target = room.combat.proxies[guest]
	target.apply_powerup("shield")
	var before: float = target.shield_time
	var elapsed: float = room.combat.match_elapsed
	await shoot_at(1,guest)
	var natural: float = room.combat.match_elapsed-elapsed
	if not check(absf(before-target.shield_time-natural) < 0.1 and target.health == 100, "Normal projectile only permits natural timer decay"):
		return
	room.combat.proxies[1].apply_powerup("heavy")
	before = target.shield_time
	elapsed = room.combat.match_elapsed
	await shoot_at(1,guest)
	natural = room.combat.match_elapsed-elapsed
	if not check(absf(before-target.shield_time-natural-2) < 0.1 and target.health == 100 and await until(func(): return shared_shield(guest)), "Real host heavy shot removes two seconds and replicates without damage"):
		return
	target.shield_time = 1
	room.combat.report_vitals(guest)
	await shoot_at(1,guest)
	if not check(target.shield_time == 0 and target.health == 100 and await until(func(): return shared_shield(guest)), "Breaking hit is absorbed on both peers"):
		return
	room.combat.proxies[1].heavy_time = 0
	await shoot_at(1,guest)
	if not check(target.health == 80, "Next normal shot damages after shield breaks"):
		return
	var host = room.combat.proxies[1]
	host.apply_powerup("shield")
	target.apply_powerup("heavy")
	before = host.shield_time
	elapsed = room.combat.match_elapsed
	await shoot_at(guest,1)
	natural = room.combat.match_elapsed-elapsed
	if not check(absf(before-host.shield_time-natural-2) < 0.1 and host.health == 100 and await until(func(): return shared_shield(1)), "Guest-owned heavy projectile shortens host shield authoritatively"):
		return
	probe.finish.rpc()
	await create_timer(0.15).timeout
	room.leave_room()
	await create_timer(0.3).timeout
	print("PASS LAN heavy shield: normal/host/guest real projectiles, two-second penalty, shared break and later damage")
	quit()
