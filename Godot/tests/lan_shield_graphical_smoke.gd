extends "res://tests/lan_shield_hit_smoke.gd"
var last_aim := Vector2.ZERO
var shot_step := 0
class GraphicalProbe extends Probe:
	var captures := {}
	@rpc("authority", "call_remote", "reliable")
	func capture(stage: String) -> void:
		await test.capture_local(stage)
		capture_done.rpc_id(1,stage)
	@rpc("any_peer", "call_remote", "reliable")
	func capture_done(stage: String) -> void:
		if multiplayer.is_server():
			captures[stage] = true
func make_probe() -> Node:
	return GraphicalProbe.new()
func test_protocol() -> String:
	return "heavy-shield-graphical-test"
func aim(at: Vector2) -> void:
	last_aim = at
	super.aim(at)
func fire_once() -> void:
	root.grab_focus()
	await create_timer(0.12).timeout
	super.aim(last_aim)
	await super.fire_once()
func capture_local(stage: String) -> void:
	await create_timer(0.06).timeout
	await RenderingServer.frame_post_draw
	var role := "host" if lobby.multiplayer.is_server() else "guest"
	root.get_texture().get_image().save_png("res://.godot/integration/P136-%s-%s.png" % [role,stage])
func capture_both(stage: String) -> void:
	var guest: int = lobby.multiplayer.get_peers()[0]
	probe.capture.rpc_id(guest,stage)
	await capture_local(stage)
	if not check(await until(func(): return probe.captures.has(stage)), "Both rendered windows captured " + stage):
		return
func shoot_at(shooter: int, target: int) -> void:
	shot_step += 1
	if shot_step == 1:
		await capture_both("initial-10s")
	await super.shoot_at(shooter,target)
	await create_timer(0.12).timeout
	var stage: String = ["normal-shot","heavy-shortening","shield-broken","damage-after-break","guest-heavy"][shot_step-1]
	await capture_both(stage)
