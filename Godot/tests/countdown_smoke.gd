extends "res://tests/combat_smoke.gd"
var room: Control
var probe: CountdownProbe
var digits: Array[int] = []
var frozen := true
var stamp := -1
var began := -1
var sample := {}
class CountdownProbe extends Node:
	var observed := {}
	var done := false
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server():
			observed[multiplayer.get_remote_sender_id()] = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
	@rpc("authority", "call_remote", "reliable")
	func depart() -> void:
		done = true
func observe() -> void:
	if not is_instance_valid(room):
		return
	if room.phase == "countdown":
		if stamp < 0:
			stamp = Time.get_ticks_msec()
		if digits.is_empty() or digits[-1] != room.countdown_number:
			digits.append(room.countdown_number)
		for peer in room.artwork.name_labels:
			var label: Label = room.artwork.name_labels[peer]
			var marker: Node2D = room.artwork.tank_markers[peer]
			if absf(label.position.x + label.size.x / 2.0 - marker.position.x) > 0.1 or absf(label.position.y + 86 - marker.position.y) > 0.1:
				frozen = false
		var state := {"positions":room.tank_world.positions.duplicate(), "ice":room.artwork.ice_count}
		if not sample.is_empty() and state != sample:
			frozen = false
		sample = state
		if not room.combat_input_allowed() and room.artwork.process_mode == Node.PROCESS_MODE_DISABLED:
			pass
		else:
			frozen = false
	if room.phase == "running" and began < 0:
		began = Time.get_ticks_msec()
func run() -> void:
	var args := OS.get_cmdline_user_args()
	var hosting := args.has("host")
	var count := 4 if args.has("four") else (3 if args.has("three") else 2)
	var scenario := "leave" if args.has("leave") else ("host-leaves" if args.has("host-leaves") else "normal")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = "countdown-%d-%s" % [count,scenario]
	probe = CountdownProbe.new()
	probe.name = "CountdownProbe"
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == count), "Roster ready"):
		return
	room = lobby.active_room
	process_frame.connect(observe)
	if not hosting:
		var deadline := Time.get_ticks_msec() + 25000
		while not probe.done and is_instance_valid(room) and Time.get_ticks_msec() < deadline:
			probe.report.rpc_id(1,{"phase":room.phase,"digits":digits,"frozen":frozen,"positions":room.tank_world.positions,"epoch":room.epoch})
			if room.phase == "countdown":
				fire_button(true)
				fire_button(false)
			await create_timer(0.03).timeout
		if probe.done and scenario == "leave" and is_instance_valid(room) and room.phase == "countdown":
			room.leave_room()
		else:
			if not check(await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Host closure notice"):
				return
		if not check(frozen, "Guest presentation frozen during countdown"):
			return
		print("PASS countdown guest: synchronized digits, frozen presentation and departure")
		quit()
		return
	if not check(await until(func(): return probe.observed.size() == count - 1), "All guests observing"):
		return
	var original_epoch: int = room.epoch
	var session = lobby.session
	room.tank_world.positions[1] += Vector2(60,0)
	aim(Vector2(208,540))
	await fire_once()
	var started := Time.get_ticks_msec()
	room.begin_game()
	var expected = room.TankWorld.new(count)
	for peer in room.player_names:
		expected.add_player(peer)
	if not check(room.phase == "countdown" and room.epoch > original_epoch and room.tank_world.positions == expected.positions and room.combat.bullets.is_empty() and room.combat.match_shots == 0 and lobby.match_started(), "Start resets all existing spawn slots, projectiles and stats and locks admission"):
		return
	var frozen_state: Dictionary = room.combat.snapshot().duplicate(true)
	var tick: int = room.tank_world.tick
	room.begin_game()
	room.accept_fire_request(1,room.epoch,Vector2.RIGHT,999999)
	room.accept_tank_input(1,room.epoch,Vector2.RIGHT,999999)
	if not check(await until(func(): return probe.observed.values().all(func(data): return data.phase == "countdown")), "All guests countdown"):
		return
	if args.has("render"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/integration/P124-countdown.png")
	if scenario == "host-leaves":
		room.leave_room()
		await create_timer(0.3).timeout
		print("PASS host departure during countdown")
		quit()
		return
	if scenario == "leave":
		var guest: int = lobby.multiplayer.get_peers()[-1]
		probe.depart.rpc_id(guest)
		if not check(await until(func(): return room.phase == "ready" and room.player_names.size() == count - 1), "Guest departure cancels countdown into safe preview"):
			return
		await create_timer(3.2).timeout
		if not check(room.phase == "ready" and not lobby.match_started() and room.countdown_number == 0 and not room.combat.interactions_enabled, "Old deadline cannot begin cancelled match"):
			return
	else:
		await create_timer(0.4).timeout
		if not check(room.combat.snapshot() == frozen_state and room.tank_world.tick == tick and room.combat.next_shot == 0, "World, hazards, clocks and vitals frozen; early inputs rejected"):
			return
		if not check(await until(func(): return room.phase == "running" and probe.observed.values().all(func(data): return data.phase == "running")), "All players begin after countdown"):
			return
		if not check(digits == [3,2,1] and frozen and began-started >= 3000 and began-started < 4500 and probe.observed.values().all(func(data): return data.digits == digits and data.frozen and data.epoch == room.epoch), "Ordered three-second authoritative countdown on every peer"):
			return
		room.accept_fire_request(1, original_epoch, Vector2.RIGHT, 999999)
		if not check(room.combat.next_shot == 0 and lobby.session == session, "Stale preview fire rejected across countdown boundary"):
			return
		if not check(await until(func(): return room.combat.match_elapsed > 0.1), "Gameplay clock resumes"):
			return
	probe.finish.rpc()
	await create_timer(0.15).timeout
	room.leave_room()
	await create_timer(0.3).timeout
	print("PASS %d-player countdown/reset/freeze/network %s" % [count, scenario])
	quit()
