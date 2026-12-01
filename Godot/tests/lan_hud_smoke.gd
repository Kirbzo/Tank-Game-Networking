extends "res://tests/combat_smoke.gd"
var room: Control
var probe: HudProbe
func desired_players() -> int:
	var args := OS.get_cmdline_user_args()
	return 4 if args.has("four") else (3 if args.has("three") else 2)
class HudProbe extends Node:
	var observed := {}
	var members := {}
	var done := false
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server():
			observed = data
			members[multiplayer.get_remote_sender_id()] = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
func texts() -> Array[String]:
	var result: Array[String] = []
	for label in room.player_hud.find_children("*", "Label", true, false):
		result.append(label.text)
	return result
func shared_text(text: String) -> bool:
	return texts().has(text) and probe.members.size() == desired_players()-1 and probe.members.values().all(func(data): return data.texts.has(text))
func effect_state() -> Dictionary:
	var result := {}
	for i in range(room.player_hud.peer_order.size()):
		var peer: int = room.player_hud.peer_order[i]
		result[peer] = {"icons":{},"timers":{}}
		for kind in ["heavy","shield","speed"]:
			result[peer].icons[kind] = room.player_hud.icons[i][kind].visible
			result[peer].timers[kind] = room.player_hud.timer_labels[i][kind].text
	return result
func shared_icons(peer: int, shield := true) -> bool:
	return effect_state()[peer].icons == {"heavy":true,"shield":shield,"speed":true} and probe.members.values().all(func(data): return data.effects.has(peer) and data.effects[peer].icons == effect_state()[peer].icons)
func run() -> void:
	var hosting := OS.get_cmdline_user_args().has("host")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = "hud-%d-%s" % [desired_players(), "render" if OS.get_cmdline_user_args().has("render") else "headless"]
	probe = HudProbe.new()
	probe.name = "HudProbe"
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == desired_players()), "Full roster ready"):
		return
	room = lobby.active_room
	if not check(room.player_hud.is_visible_in_tree() and not room.player_hud.rows.visible and room.host_label.visible and room.status_message.visible, "Permanent panel with original waiting-room information"):
		return
	if not hosting:
		var deadline := Time.get_ticks_msec()+30000
		while not probe.done and Time.get_ticks_msec()<deadline:
			if not check(room.player_hud.visible, "Background remains visible"):
				return
			probe.report.rpc_id(1,{"texts":texts(),"effects":effect_state(),"order":room.player_hud.peer_order,"rows":room.player_hud.rows.visible,"phase":room.phase,"old_text":room.host_label.visible or room.status_message.visible or room.vitals_panel.visible})
			await create_timer(0.03).timeout
		if not check(probe.done, "Host completes HUD scenario"):
			return
		if not check(await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Host close notice"):
			return
		print("PASS guest HUD: shared usernames, health/lives/powerup timers and permanent panel")
		quit()
		return
	if not check(await until(func(): return probe.members.size() == desired_players()-1), "Guests observing preview"):
		return
	room.begin_game()
	if not check(await until(func(): return probe.observed.get("phase") == "countdown" and probe.observed.get("rows", false)), "Countdown replaces top text with roster"):
		return
	if not check(not room.host_label.visible and not room.status_message.visible and not room.vitals_panel.visible and not probe.observed.old_text, "Old top and duplicate vitals text replaced on both peers"):
		return
	if not check(await until(func(): return room.phase == "running" and probe.members.values().all(func(data): return data.phase == "running")), "Match starts"):
		return
	for animal in room.combat.moose:
		animal.set_physics_process(false)
		animal.position = Vector2(-1000,-1000)
	for username in room.player_names.values():
		if not check(shared_text(username), "Both usernames shown"):
			return
	if not check(await until(func(): return room.player_hud.effects[0].is_visible_in_tree() and room.player_hud.effects[0].size.x > 0), "No-powerup status is visible with allocated width"):
		return
	if not check(room.player_hud.peer_order[0] == 1 and room.player_hud.peer_order == room.player_names.keys() and probe.members.values().all(func(data): return data.order == room.player_hud.peer_order), "Host first, guests retain roster join order on every peer"):
		return
	room.combat.proxies[1].take_damage(20)
	var guest: int = lobby.multiplayer.get_peers()[0]
	room.combat.proxies[guest].apply_powerup("heavy")
	room.combat.proxies[guest].apply_powerup("shield")
	room.combat.proxies[guest].apply_powerup("speed")
	room.combat.proxies[guest].apply_powerup("health")
	if not check(await until(func(): return shared_text("80 HEALTH     3 LIVES") and shared_icons(guest)), "Damage and all power-up icons replicated into HUD"):
		return
	var guest_slot: int = room.player_hud.peer_order.find(guest)
	if not check(await until(func(): return room.player_hud.timer_labels[guest_slot].heavy.size.x > 0 and room.player_hud.timer_labels[guest_slot].heavy.is_visible_in_tree()), "Numeric timer has visible layout space beside its icon"):
		return
	if not check(room.combat.proxies[guest].recovery_time > 0 and not room.player_hud.icons[guest_slot].has("health") and texts().all(func(text): return not text.contains("HEALED")), "Healing gameplay retained but omitted from header"):
		return
	var previous_timer: String = room.player_hud.timer_labels[guest_slot].heavy.text
	await create_timer(1.1).timeout
	if not check(await until(func(): return room.player_hud.timer_labels[guest_slot].heavy.text != previous_timer and probe.members.values().all(func(data): return data.effects[guest].timers.heavy == room.player_hud.timer_labels[guest_slot].heavy.text)), "Power-up seconds count down together"):
		return
	if OS.get_cmdline_user_args().has("render"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/integration/P128-hud-%d.png" % desired_players())
	room.combat.proxies[guest].shield_time = 0.1
	if not check(await until(func(): return shared_icons(guest, false)), "Expired effect hides only its own icon and timer"):
		return
	room.combat.proxies[guest].take_damage(100)
	if not check(await until(func(): return shared_text("100 HEALTH     2 LIVES") and room.player_hud.effects[guest_slot].text == "No power-up" and effect_state()[guest].icons.values().all(func(active): return not active) and probe.members.values().all(func(data): return data.effects[guest].icons.values().all(func(active): return not active))), "Life loss resets powerup counter and updates lives"):
		return
	room.combat.proxies[guest].respawn_protection = 0
	room.combat.proxies[guest].lives = 1
	room.combat.proxies[guest].take_damage(100)
	if not check(await until(func(): return shared_text("Eliminated")), "Eliminated roster entry stays visible"):
		return
	for peer in room.combat.proxies:
		if peer != 1 and peer != guest:
			room.combat.proxies[peer].lives = 1
			room.combat.proxies[peer].take_damage(100)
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
	print("PASS %d-player HUD: roster order, permanent panel, outlined names, shared icons/timers, damage/lives, hidden healing, elimination and replay" % desired_players())
	quit()
