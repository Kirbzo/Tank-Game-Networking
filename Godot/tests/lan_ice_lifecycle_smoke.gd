extends "res://tests/combat_smoke.gd"
const Brick = preload("res://scripts/brick.gd")
var room: Control
var probe: IceProbe
func desired_players() -> int:
	return 4 if OS.get_cmdline_user_args().has("four") else 2
class IceProbe extends Node:
	var members := {}
	var done := false
	@rpc("any_peer", "call_remote", "reliable")
	func report(data: Dictionary) -> void:
		if multiplayer.is_server():
			members[multiplayer.get_remote_sender_id()] = data
	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		done = true
func result_texts() -> Array[String]:
	var result: Array[String] = []
	if is_instance_valid(room.result_overlay):
		for node in room.result_overlay.find_children("*","Label",true,false):
			result.append(node.text)
	return result
func shared_ice(count: int) -> bool:
	return room.artwork.ice_count == count and probe.members.size() == desired_players()-1 and probe.members.values().all(func(data): return data.count == count and data.extra == room.tank_world.extra_ice and data.removed == room.tank_world.removed_ice and data.epoch == room.epoch)
func brick(instance: int) -> Node:
	for child in room.combat.get_children():
		if child is Brick and int(child.get_meta("ice_id",-1)) == instance and not child.broken:
			return child
	return null
func capture(stage: String) -> void:
	if OS.get_cmdline_user_args().has("render"):
		await create_timer(0.05).timeout
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.godot/integration/P133-%s.png" % stage)
func run() -> void:
	var args := OS.get_cmdline_user_args()
	var hosting := args.has("host")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = "ice-cycle-%d-%s" % [desired_players(),"render" if args.has("render") else "headless"]
	probe = IceProbe.new()
	probe.name = "IceProbe"
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == desired_players()), "Roster ready"):
		return
	room = lobby.active_room
	if not hosting:
		var deadline := Time.get_ticks_msec()+40000
		while not probe.done and Time.get_ticks_msec()<deadline:
			if not check(is_instance_valid(room), "Room stays connected"):
				return
			probe.report.rpc_id(1,{"count":room.artwork.ice_count,"extra":room.tank_world.extra_ice,"removed":room.tank_world.removed_ice,"phase":room.phase,"epoch":room.epoch,"labels":result_texts()})
			await create_timer(0.03).timeout
		if not check(probe.done, "Completed lifecycle before deadline"):
			return
		if not check(await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Host closure after reset"):
			return
		print("PASS client: host ice placements/removals/snapshots, cyclic destruction results and replay")
		quit()
		return
	if not check(await until(func(): return probe.members.size() == desired_players()-1), "All clients observing"):
		return
	room.begin_game()
	if not check(await until(func(): return room.phase == "running" and shared_ice(35)), "Countdown starts intact field"):
		return
	for animal in room.combat.moose:
		animal.set_physics_process(false)
		animal.position = Vector2(-1000,-1000)
	var corners := [Vector2(232,650),Vector2(1072,650),Vector2(208,200),Vector2(1072,200)]
	var slot := 0
	for peer in room.player_names:
		room.tank_world.positions[peer] = corners[slot]
		slot += 1
	await create_timer(0.3).timeout
	# First destruction is a real host projectile through the normal fire path.
	var target := 17
	aim(room.combat.ice_records[target].position)
	await fire_once()
	if not check(await until(func(): return room.combat.ice_records[target].destructions == 1 and not room.combat.ice_records[target].pending and shared_ice(35)), "Real shot triggers first-stage relocation on all peers"):
		return
	var record: Dictionary = room.combat.ice_records[target]
	var first: Vector2 = record.position
	await capture("first-relocation")
	brick(record.instance).hit()
	if not check(await until(func(): return record.destructions == 2 and not record.pending and shared_ice(35)), "Second-stage relocation shared"):
		return
	if not check(room.combat.IcePatterns.locations(2).has(record.position) and record.position.distance_to(first) >= 96, "Center mask and 96px rule"):
		return
	brick(record.instance).hit()
	if not check(await until(func(): return record.destructions == 3 and not record.pending and shared_ice(35)), "Third destruction returns to Original on every peer"):
		return
	if not check(room.combat.cleared_ice == 3 and room.phase == "running", "Each break counted without ending match"):
		return
	if args.has("render"):
		await capture("third-original")
	var passes := 0
	while not room.combat.ice_records.values().all(func(value): return value.destructions >= 6) and passes < 100:
		passes += 1
		room.combat.retry_pending_ice()
		for child in room.combat.get_children():
			if child is Brick and not child.reinforced and not child.broken:
				child.hit()
		await create_timer(0.05).timeout
		if passes == 1:
			await capture("staggered-placements")
	if not check(await until(func(): return shared_ice(room.artwork.ice_count)) and room.combat.cleared_ice >= 210 and room.combat.ice_records.size() == 35 and room.combat.pending_ice.size()+room.tank_world.extra_ice.size() == 35 and room.phase == "running", "Multiple complete rotations converge beyond the old 105 limit without losing blocks"):
		return
	if not check(room.tank_world.removed_ice.size() <= 35 and room.tank_world.extra_ice.size() <= 35 and probe.members.values().all(func(data): return data.removed.size() <= 35 and data.extra.size() <= 35), "Repeated cycles do not grow client tombstones or live geometry"):
		return
	var total_breaks: int = room.combat.cleared_ice
	await capture("cycled-field")
	for peer in room.combat.proxies:
		if peer != 1:
			room.combat.proxies[peer].lives = 1
			room.combat.proxies[peer].take_damage(100)
	if not check(await until(func(): return room.phase == "finished" and probe.members.values().all(func(data): return data.phase == "finished" and data.labels == result_texts())), "Shared winner/results"):
		return
	if not check(result_texts()[2].contains("%d bricks destroyed" % total_breaks), "LAN results count breaks across unlimited rotations"):
		return
	var epoch: int = room.epoch
	room.play_again_button.pressed.emit()
	if not check(await until(func(): return room.phase == "ready" and room.epoch > epoch and shared_ice(35)), "Replay restores original field on every peer"):
		return
	if not check(room.combat.cleared_ice == 0 and room.combat.ice_records.size() == 35 and room.combat.pending_ice.is_empty() and room.combat.ice_records.values().all(func(value): return value.destructions == 0), "No prior block history survives reset"):
		return
	probe.finish.rpc()
	await create_timer(0.15).timeout
	room.leave_room()
	await create_timer(0.3).timeout
	print("PASS %d-player LAN ice: real shot, both masks, return to Original, multiple cycles beyond 210 breaks, results and reset" % desired_players())
	quit()
