extends "res://tests/combat_smoke.gd"
var room: Control
var probe: HudProbe
class HudProbe extends Node:
	var observed := {}
	var done := false
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server():
			observed = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
func texts() -> Array[String]:
	var result: Array[String] = []
	for label in room.player_hud.find_children("*", "Label", true, false):
		result.append(label.text)
	return result
func shared_text(text: String) -> bool:
	return texts().has(text) and probe.observed.get("texts", []).has(text)
func run() -> void:
	var hosting := OS.get_cmdline_user_args().has("host")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = "two-player-hud-test"
	probe = HudProbe.new()
	probe.name = "HudProbe"
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == 2), "Two ready players"):
		return
	room = lobby.active_room
	if not check(room.player_hud.is_visible_in_tree() and not room.player_hud.rows.visible and room.host_label.visible and room.status_message.visible, "Permanent panel with original waiting-room information"):
		return
	if not hosting:
		var deadline := Time.get_ticks_msec()+30000
		while not probe.done and Time.get_ticks_msec()<deadline:
			if not check(room.player_hud.visible, "Background remains visible"):
				return
			probe.report.rpc_id(1,{"texts":texts(),"rows":room.player_hud.rows.visible,"phase":room.phase,"old_text":room.host_label.visible or room.status_message.visible or room.vitals_panel.visible})
			await create_timer(0.03).timeout
		if not check(probe.done, "Host completes HUD scenario"):
			return
		if not check(await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Host close notice"):
			return
		print("PASS guest HUD: shared usernames, health/lives/powerup timers and permanent panel")
		quit()
		return
	if not check(await until(func(): return not probe.observed.is_empty()), "Guest observing preview"):
		return
	room.begin_game()
	if not check(await until(func(): return probe.observed.get("phase") == "countdown" and probe.observed.get("rows", false)), "Countdown replaces top text with roster"):
		return
	if not check(not room.host_label.visible and not room.status_message.visible and not room.vitals_panel.visible and not probe.observed.old_text, "Old top and duplicate vitals text replaced on both peers"):
		return
	if not check(await until(func(): return room.phase == "running" and probe.observed.get("phase") == "running"), "Match starts"):
		return
	for animal in room.combat.moose:
		animal.set_physics_process(false)
		animal.position = Vector2(-1000,-1000)
	for username in room.player_names.values():
		if not check(shared_text(username), "Both usernames shown"):
			return
	room.combat.proxies[1].take_damage(20)
	var guest: int = lobby.multiplayer.get_peers()[0]
	room.combat.proxies[guest].apply_powerup("heavy")
	room.combat.proxies[guest].apply_powerup("speed")
	if not check(await until(func(): return shared_text("80 HEALTH     3 LIVES") and texts().any(func(text): return text.contains("HEAVY") and text.contains("SPEED")) and probe.observed.texts.any(func(text): return text.contains("HEAVY") and text.contains("SPEED"))), "Damage and power-up countdowns replicated into HUD"):
		return
	var previous_timer: String = room.player_hud.effects[1].text
	await create_timer(1.1).timeout
	if not check(await until(func(): return room.player_hud.effects[1].text != previous_timer and probe.observed.texts.has(room.player_hud.effects[1].text)), "Power-up seconds count down together"):
		return
	if OS.get_cmdline_user_args().has("render"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/integration/P126-hud.png")
	room.combat.proxies[guest].take_damage(100)
	if not check(await until(func(): return shared_text("100 HEALTH     2 LIVES") and room.player_hud.effects[1].text == "No power-up" and probe.observed.texts[-1] == "No power-up"), "Life loss resets powerup counter and updates lives"):
		return
	room.combat.proxies[guest].respawn_protection = 0
	room.combat.proxies[guest].lives = 1
	room.combat.proxies[guest].take_damage(100)
	if not check(await until(func(): return room.phase == "finished" and shared_text("0 HEALTH     0 LIVES")), "Final elimination retained in HUD"):
		return
	room.play_again_button.pressed.emit()
	if not check(await until(func(): return room.phase == "ready" and probe.observed.get("phase") == "ready" and not probe.observed.rows), "Replay restores waiting text but retains panel"):
		return
	if not check(room.player_hud.visible and not room.player_hud.rows.visible and room.host_label.visible and room.status_message.visible, "Permanent background across replay"):
		return
	probe.finish.rpc()
	await create_timer(0.15).timeout
	room.leave_room()
	await create_timer(0.3).timeout
	print("PASS host two-player HUD: permanent panel, usernames, authoritative damage/lives/powerups, elimination and replay")
	quit()
