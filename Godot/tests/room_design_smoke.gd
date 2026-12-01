extends "res://tests/combat_smoke.gd"
const Brick = preload("res://scripts/brick.gd")
var room: Control
var probe: Probe
class Probe extends Node:
	var observed := {}
	var done := false
	var test
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server(): observed = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
	@rpc("authority", "call_remote", "reliable")
	func capture() -> void:
		await test.capture("guest")

func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.godot/P120-" + label + ".png")

func run() -> void:
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	if OS.get_cmdline_user_args().has("solo"):
		lobby.username = "SoloPlayerWithALongerName"
		app.client_menu.player_name = lobby.username
		button("Solo").pressed.emit()
		await process_frame
		var game = app.client_menu
		if not check(game.state == "playing" and game.player_hud.identity.text == lobby.username, "Normal Solo menu uses actual username"): return
		for animal in get_nodes_in_group("moose"): animal.set_physics_process(false)
		game.player.take_damage(40)
		game.player.apply_powerup("speed")
		await process_frame
		if not check(game.player_hud.vitals.text == "60 HEALTH     3 LIVES" and game.player_hud.icons.speed.visible, "Solo live damage and power logo"): return
		await capture("solo")
		game.player.advance_vitals(11.0)
		await process_frame
		if not check(await until(func(): return game.player_hud.power_label.text == "Power-up: None"), "Solo expiry clears HUD"): return
		game.show_menu()
		print("PASS Solo normal menu, actual name, damage, power icon and expiry")
		quit()
		return
	var hosting := OS.get_cmdline_user_args().has("host")
	lobby.username = "MapleHostWithALongerName" if hosting else "SnowGuestWithALongerName"
	lobby.discovery.protocol = "moooze-design-test-1"
	probe = Probe.new()
	probe.name = "DesignProbe"
	probe.test = self
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"): return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_button.pressed.emit()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.player_names.size() == 2), "Host/Join room"): return
	room = lobby.active_room
	if not check(await until(func(): return room.phase == "ready"), "Ready"): return
	if not check(not room.settings_button.visible and room.room_logo.texture.resource_path == "res://assets/menu_logo.png", "Exact logo and no multiplayer Pause button"): return
	await capture("waiting-host" if hosting else "waiting-guest")
	if hosting:
		await create_timer(0.5).timeout
		room.bottom_start_button.pressed.emit()
	if not check(await until(func(): return room.phase == "running"), "Host-only Start/countdown"): return
	if not hosting:
		var deadline := Time.get_ticks_msec() + 30000
		while not probe.done and Time.get_ticks_msec() < deadline:
			probe.report.rpc_id(1, {"name": room.player_hud.identity.text, "stats": room.player_hud.vitals.text, "power": room.player_hud.power_label.text, "shield": room.player_hud.icons.shield.visible, "speed": room.player_hud.icons.speed.visible, "removed": room.tank_world.removed_ice})
			await create_timer(0.03).timeout
		if not check(probe.done, "Host fixture completed"): return
		print("PASS guest HUD identity, confirmed stats and reward/expiry")
		quit()
		return
	var guest: int = lobby.multiplayer.get_peers()[0]
	for animal in room.combat.moose: animal.set_physics_process(false)
	var host_tank = room.combat.proxies[1]
	var guest_tank = room.combat.proxies[guest]
	guest_tank.take_damage(40)
	host_tank.take_damage(20)
	if not check(await until(func(): return probe.observed.get("stats") == "60 HEALTH     3 LIVES" and room.player_hud.vitals.text == "80 HEALTH     3 LIVES"), "Damage updates only each player's HUD"): return
	if not check(probe.observed.name == "SnowGuestWithALongerName" and room.player_hud.identity.text == "MapleHostWithALongerName", "Different names in each window"): return
	# Two same-tick hit callbacks on one reward: the brick's broken guard awards once.
	var target: Node
	for brick in room.combat.get_children():
		if brick is Brick and brick.powerup == "speed":
			target = brick
			break
	var id: int = target.get_meta("ice_id")
	var awards := [0]
	target.powerup_released.connect(func(_kind, _recipient): awards[0] += 1)
	target.hit(guest_tank)
	target.hit(host_tank)
	if not check(awards[0] == 1 and guest_tank.speed_time == 10.0 and host_tank.speed_time == 0.0, "Contested reward awards exactly once"): return
	if not check(await until(func(): return probe.observed.get("speed", false) and probe.observed.get("removed", {}).has(id) and not room.artwork.ice_sprites[id].visible), "Both peers remove reward ice and guest alone shows power"): return
	guest_tank.apply_powerup("shield")
	guest_tank.take_projectile_hit(40, true)
	if not check(guest_tank.shield_time == 5.0 and guest_tank.health == 60, "Heavy hit shortens shield without health damage"): return
	if not check(await until(func(): return probe.observed.get("shield", false)), "Shield reaches guest HUD"): return
	probe.capture.rpc_id(guest)
	await capture("host")
	await create_timer(10.2).timeout
	if not check(await until(func(): return probe.observed.get("power") == "Power-up: None" and room.tank_world.speed_multipliers[guest] == 1.0), "Real-time expiry clears guest HUD and speed effect"): return
	guest_tank.apply_powerup("heavy")
	guest_tank.take_damage(100)
	if not check(await until(func(): return probe.observed.get("stats") == "100 HEALTH     2 LIVES" and probe.observed.get("power") == "Power-up: None"), "Life loss clears power and updates correct HUD"): return
	probe.finish.rpc_id(guest)
	await create_timer(0.2).timeout
	print("PASS host design: own HUDs, contested reward, shield penalty, expiry, life loss")
	quit()
