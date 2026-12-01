extends "res://tests/combined_smoke.gd"
const Tanks = preload("res://tank_world.gd")
const Combat = preload("res://combat_world.gd")
func run() -> void:
	var tanks = Tanks.new()
	var peers := [1,22,33,44]
	for peer in peers:
		tanks.add_player(peer)
	for i in range(peers.size()):
		var at: Vector2 = tanks.positions[peers[i]]
		if not check(at == Tanks.SPAWN_POINTS[i] and Tanks.CENTER_BOUNDS.has_point(at), "Distinct assigned slot within arena"):
			return
		for other in peers:
			if other != peers[i] and not check(at.distance_to(tanks.positions[other]) >= 280, "Separated diamond slots"):
				return
		for corner in Combat.CORNERS:
			if not check(at.distance_to(corner) > 330, "No spawn near moose corner"):
				return
		for ice in Tanks.ice_centers():
			var offset: Vector2 = (at-ice).abs()
			if not check(offset.x >= 48 or offset.y >= 44, "No spawn overlaps ice"):
				return
		for direction in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			var moved: Vector2 = tanks.move_body(peers[i],at,direction*2).position
			if not check(moved.distance_to(at+direction*2) < 0.01, "Each spawn has immediate movement clearance"):
				return
	var combat = Combat.new()
	combat.tanks = tanks
	combat.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(combat)
	await physics_frame
	await physics_frame
	for peer in peers:
		var proxy = combat.proxies[peer]
		proxy.position += Vector2(15,0)
		proxy.take_damage(100)
		if not check(proxy.lives == 2 and proxy.position == tanks.positions[peer] and proxy.position == proxy.spawn_position and proxy.spawn_position == Tanks.SPAWN_POINTS[peers.find(peer)], "Each life respawns at its assigned safe anchor"):
			return
	for iteration in range(40):
		combat.replace_brick(Vector2(0,0))
	if not check(not tanks.extra_ice.is_empty(), "Replacement probe actually places ice"):
		return
	for at in tanks.extra_ice.values():
		if not check(Tanks.SPAWN_POINTS.all(func(spawn): return spawn.distance_to(at) >= 90), "Replacement ice reserves every spawn zone"):
			return
	print("PASS spawn safety: Rica first pair, four unique slots, movement clearance, moose distance, respawn and replacement ice")
	quit()
