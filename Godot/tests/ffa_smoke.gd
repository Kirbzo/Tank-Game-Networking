extends "res://tests/combat_smoke.gd"
const Brick = preload("res://scripts/brick.gd")
const Arena = preload("res://scripts/ffa_arena.gd")
var room: Control
var probe: Probe
var count := 2
var slot := 0
var digits: Array = []

class Probe extends Node:
	var test
	var reports: Dictionary = {}
	var done := false
	var rejoined := false
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server(): reports[multiplayer.get_remote_sender_id()] = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
	@rpc("authority", "call_remote", "reliable")
	func fire(at: Vector2) -> void:
		test.root.grab_focus()
		await get_tree().create_timer(0.2).timeout
		test.aim(at)
		await test.fire_once()

	@rpc("authority", "call_remote", "reliable")
	func try_rejoin() -> void:
		rejoined = true
		var id: String = test.room.game_id
		test.room.leave_room()
		await get_tree().create_timer(0.5).timeout
		test.lobby.game_id.text = id
		test.lobby.join_button.pressed.emit()
		if not test.check(await test.until(func(): return is_instance_valid(test.lobby.disconnected_screen)), "Rejoin rejected with notice"): return
		if not test.check(test.lobby.disconnected_screen.heading == "Match in progress", "Eliminated player cannot re-enter active round"): return
		print("PASS eliminated guest rejoin denied")
		test.quit()

func capture() -> void:
	if DisplayServer.get_name() == "headless": return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/P121-four-player.png")

func observe() -> void:
	if is_instance_valid(room) and room.phase == "countdown" and not digits.has(room.countdown_number):
		digits.append(room.countdown_number)

func data() -> Dictionary:
	var names := []
	var values := []
	var powers := {}
	var peers: Array = room.player_names.keys()
	peers.sort()
	for peer in peers:
		names.append(room.player_huds[peer].identity.text)
		values.append(room.player_huds[peer].vitals.text)
		powers[peer] = room.player_huds[peer].icons.speed.visible
	var visuals := {}
	for id in room.artwork.extra_ice_sprites:
		visuals[id] = room.artwork.extra_ice_sprites[id].position
	var blocked := true
	for id in room.tank_world.extra_ice:
		var at: Vector2 = room.tank_world.extra_ice[id]
		blocked = blocked and room.tank_world.move_current(at - Vector2(70, 0), Vector2.RIGHT, 0.5).x <= at.x - 47.9
	return {"names": names, "labels": values, "powers": powers, "vitals": room.duel_vitals, "extra": room.tank_world.extra_ice, "visuals": visuals, "blocked": blocked, "removed": room.tank_world.removed_ice, "phase": room.phase, "digits": digits}

func synced() -> bool:
	for peer in lobby.multiplayer.get_peers():
		var report: Dictionary = probe.reports.get(peer, {})
		if report.get("extra") != room.tank_world.extra_ice or report.get("removed") != room.tank_world.removed_ice or report.get("visuals") != room.tank_world.extra_ice or not report.get("blocked", false): return false
	return true

func brick_id(id: int) -> Node:
	for brick in room.combat.get_children():
		if brick is Brick and not brick.broken and brick.get_meta("ice_id", -1) == id: return brick
	return null

func kill(peer: int) -> void:
	var tank = room.combat.proxies[peer]
	tank.clear_powerups()
	for life in range(3):
		tank.take_damage(100)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	count = int(args[1])
	slot = int(args[2])
	var hosting := slot == 0
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.username = ["KindFrog", "QuickMoose", "BraveFalcon", "SilverOtter"][slot]
	lobby.discovery.protocol = "moooze-ffa-test-" + str(count)
	probe = Probe.new()
	probe.name = "FFAProbe"
	probe.test = self
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovered FFA host"): return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_button.pressed.emit()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.player_names.size() == count and lobby.active_room.phase == "ready"), "All players ready via normal Host/Join"): return
	room = lobby.active_room
	process_frame.connect(observe)
	if hosting:
		await create_timer(0.3).timeout
		if not check(lobby.discovery.hosted_game.players == count and lobby.discovery.clean_players(count) == count and lobby.discovery.clean_players(2.5) == 0, "Actual room count advertised and validated"): return
		if not check(room.can_begin_game(), "Host may start actual roster"): return
		room.bottom_start_button.pressed.emit()
	else:
		room.begin_game()
	if not check(await until(func(): return room.phase == "countdown"), "Synchronized countdown"): return
	var peers: Array = room.player_names.keys()
	peers.sort()
	var expected: Array = {2: [Vector2(232, 372), Vector2(1048, 372)], 3: [Vector2(520, 212), Vector2(280, 532), Vector2(904, 612)], 4: [Vector2(520, 212), Vector2(1048, 372), Vector2(280, 492), Vector2(712, 572)]}[count]
	for i in range(peers.size()):
		if not check(room.tank_world.positions[peers[i]] == expected[i], "Diagram Original spawn " + str(i + 1)): return
	var moose_starts := [Vector2(166, 206), Vector2(1114, 206), Vector2(166, 662), Vector2(1114, 662)]
	for i in range(4):
		if not check(room.combat_view.animals[i].position == moose_starts[i], "Original moose start retained"): return
	if not check(await until(func(): return room.phase == "running"), "FFA started"): return
	if not check(digits == [3, 2, 1], "Every countdown digit observed"): return
	if not hosting:
		var deadline := Time.get_ticks_msec() + 65000
		while not probe.done and Time.get_ticks_msec() < deadline:
			if not probe.rejoined and is_instance_valid(room) and lobby.session != null: probe.report.rpc_id(1, data())
			await create_timer(0.04).timeout
		if not check(probe.done, "Host fixture completes"): return
		print("PASS FFA guest ", slot, " count ", count)
		await create_timer(0.5).timeout
		quit()
		return
	for animal in room.combat.moose: animal.set_physics_process(false)
	var guest: int = room.player_names.find_key("QuickMoose")
	room.combat.proxies[1].take_damage(20)
	room.combat.proxies[guest].apply_powerup("speed")
	await create_timer(0.4).timeout
	for peer in peers:
		if not check(room.player_huds.has(peer), "Every player in host HUD"): return
	if not check(await until(func(): return probe.reports.size() == count - 1), "Every guest reports its HUD"): return
	for report in probe.reports.values():
		if not check(report.names == data().names and report.labels == data().labels and report.vitals[guest].speed > 0 and report.powers[guest] and not report.powers[1], "All screens agree on names/order/damage/power ownership"): return
	if count == 4: await capture()
	# Occupancy checks use authoritative bodies and conservative collision footprints.
	var sample := Arena.tile(10, 8)
	var old_tank: Vector2 = room.tank_world.positions[1]
	room.tank_world.positions[1] = sample
	if not check(not room.combat.placement_clear(sample), "Tank blocks ice placement"): return
	room.tank_world.positions[1] = old_tank
	var animal = room.combat.moose[0]
	var old_moose: Vector2 = animal.position
	animal.position = sample
	if not check(not room.combat.placement_clear(sample), "Moose blocks ice placement"): return
	animal.position = old_moose
	if not check(not room.combat.placement_clear(brick_id(3).position), "Existing ice blocks placement"): return
	# Actual guest input/projectile can hit any opponent, with no two-team exclusion.
	room.combat.proxies[guest].clear_powerups()
	room.tank_world.positions[guest] = Vector2(450, 432)
	room.tank_world.positions[1] = Vector2(550, 432)
	await create_timer(0.3).timeout
	probe.fire.rpc_id(guest, Vector2(550, 432))
	if not check(await until(func(): return room.combat.proxies[1].health == 60), "Guest real shot damages host"): return
	if count >= 3:
		var opponent: int = peers.filter(func(peer): return peer != 1 and peer != guest)[0]
		room.tank_world.positions[1] = Vector2(300, 432)
		room.tank_world.positions[opponent] = Vector2(550, 432)
		await create_timer(0.3).timeout
		probe.fire.rpc_id(guest, Vector2(550, 432))
		if not check(await until(func(): return room.combat.proxies[opponent].health == 80), "Guest real shot damages another guest"): return
	# Two independent stable IDs at different generations.
	var original: Vector2 = brick_id(0).position
	room.tank_world.positions[guest] = original + Vector2(0, -65)
	await create_timer(0.3).timeout
	probe.fire.rpc_id(guest, original)
	if not check(await until(func(): return room.tank_world.extra_ice.has(0)), "Guest projectile destroys original ice and host respawns it"): return
	if not check(Arena.respawn_tiles(1).has(room.tank_world.extra_ice[0]), "Staggered Walls destination"): return
	brick_id(0).hit(room.combat.proxies[1])
	brick_id(1).hit(room.combat.proxies[1])
	if not check(await until(func(): return room.tank_world.extra_ice.has(0) and room.tank_world.extra_ice.has(1)), "Independent replacements"): return
	if not check(room.combat.destruction_counts[0] == 2 and room.combat.destruction_counts[1] == 1 and Arena.respawn_tiles(2).has(room.tank_world.extra_ice[0]) and Arena.respawn_tiles(1).has(room.tank_world.extra_ice[1]), "Independent destruction counts and tile sets"): return
	if not check(await until(synced), "Host/guests match replacement positions and collision"): return
	brick_id(0).hit(room.combat.proxies[1])
	await create_timer(0.3).timeout
	if not check(not room.tank_world.extra_ice.has(0) and not room.combat.pending_respawns.has(0) and brick_id(0) == null, "Third destruction stays removed"): return
	# Occupy every eligible destination; pending must survive until blockers are removed.
	var blockers := []
	for tile in Arena.respawn_tiles(1):
		var obstacle := Brick.new()
		obstacle.reinforced = true
		obstacle.position = tile
		room.combat.add_child(obstacle)
		blockers.append(obstacle)
	brick_id(2).hit(room.combat.proxies[1])
	await create_timer(0.5).timeout
	if not check(room.combat.pending_respawns.has(2) and not room.tank_world.extra_ice.has(2) and room.phase == "running", "Blocked respawn stays pending during live match"): return
	for obstacle in blockers: obstacle.free()
	if not check(await until(func(): return room.tank_world.extra_ice.has(2)), "Pending retries when tiles open"): return
	if not check(await until(synced), "All peers converge after pending retry"): return
	# FFA must continue after first elimination when more than one survivor remains.
	room.combat.controls[guest] = {"fire": true, "at": Time.get_ticks_msec(), "sequence": 5}
	kill(guest)
	if not check(not room.combat.controls.has(guest), "Elimination clears held-fire input"): return
	await create_timer(0.3).timeout
	if not check(room.phase == ("finished" if count == 2 else "running"), "Only last survivor ends FFA"): return
	if not check(not room.combat.accept_input(guest, Vector2.RIGHT, true, 9999, Time.get_ticks_msec()) and not room.tank_world.accept_input(guest, Vector2.RIGHT, Time.get_ticks_msec(), 9999), "Eliminated input rejected"): return
	if count == 4:
		probe.try_rejoin.rpc_id(guest)
		if not check(await until(func(): return not lobby.multiplayer.get_peers().has(guest)), "Eliminated guest disconnects"): return
		await create_timer(1.5).timeout
		if not check(room.phase == "running" and room.combat.proxies[guest].lives == 0 and room.player_names.size() == 4, "Rejoin cannot reset active roster/lives"): return
	for peer in peers:
		if peer != 1 and peer != guest: kill(peer)
	if not check(await until(func(): return room.phase == "finished"), "FFA result when one survivor"): return
	room.play_again_button.pressed.emit()
	if not check(await until(func(): return room.phase == "ready"), "Host opens next round"): return
	if not check(room.combat.destruction_counts.is_empty() and room.combat.pending_respawns.is_empty() and room.tank_world.extra_ice.is_empty() and room.tank_world.removed_ice.is_empty() and room.artwork.ice_count == 35, "New match clears counts/pending and restores Original"): return
	probe.finish.rpc()
	await create_timer(0.1).timeout
	room.leave_room()
	print("PASS FFA host ", count, " players: HUD/countdown/spawns, independent ice/pending/collision, elimination/replay")
	quit()

