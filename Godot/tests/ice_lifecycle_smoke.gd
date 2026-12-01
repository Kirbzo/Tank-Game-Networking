extends "res://tests/combined_smoke.gd"
const Combat = preload("res://combat_world.gd")
const Tanks = preload("res://tank_world.gd")
class BlockedCombat extends "res://combat_world.gd":
	var forced_block := false
	func ice_location_clear(at: Vector2) -> bool:
		return false if forced_block else super.ice_location_clear(at)
func find_brick(combat: Node, instance: int) -> Node:
	for child in combat.get_children():
		if child is Combat.Brick and int(child.get_meta("ice_id",-1)) == instance and not child.broken:
			return child
	return null
func run() -> void:
	seed(6789)
	var patterns = Combat.IcePatterns
	for stage in range(9):
		var cells: Array = patterns.cells(stage)
		var unique := {}
		for cell in cells:
			unique[cell] = true
		if not check(cells.size() == (35 if stage % 3 == 0 else 32) and unique.size() == cells.size(), "Original and replacement masks repeat every three stages"):
			return
	if not check(patterns.cells(1).has(Vector2i(5,7)) and not patterns.cells(1).has(Vector2i(5,8)) and patterns.cells(2).has(Vector2i(14,7)) and not patterns.cells(2).has(Vector2i(14,8)), "Staggered and Center mask boundaries"):
		return
	var combat := BlockedCombat.new()
	combat.tanks = Tanks.new(4)
	for peer in [1,22,33,44]:
		combat.tanks.add_player(peer)
	combat.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(combat)
	for peer in combat.proxies:
		combat.tanks.positions[peer] = Vector2(-1000,-1000)
		combat.proxies[peer].position = Vector2(-1000,-1000)
	for animal in combat.moose:
		animal.position = Vector2(-1000,-1000)
	combat.forced_block = true
	var original: Vector2 = combat.ice_records[0].position
	find_brick(combat,0).hit()
	await process_frame
	await process_frame
	if not check(combat.pending_ice.has(0) and combat.ice_records[0].destructions == 1 and combat.ice_records[0].instance == -1 and combat.cleared_ice == 1, "Blocked first replacement waits without losing the block or its destruction count"):
		return
	combat.set_interactions_enabled(false)
	combat.forced_block = false
	combat.retry_pending_ice()
	if not check(combat.pending_ice.has(0), "No replacement during disabled preview/countdown"):
		return
	combat.set_interactions_enabled(true)
	combat.process_mode = Node.PROCESS_MODE_INHERIT
	if not check(await until(func(): return not combat.ice_records[0].pending, 2.0), "Blocked queue automatically retries after space opens"):
		return
	combat.process_mode = Node.PROCESS_MODE_DISABLED
	var record: Dictionary = combat.ice_records[0]
	if not check(not record.pending and patterns.locations(1).has(record.position) and record.position.distance_to(original) >= 96, "First valid slot spawns immediately in Staggered Walls at required distance"):
		return
	var first: Vector2 = record.position
	find_brick(combat,record.instance).hit()
	await process_frame
	await process_frame
	if not check(record.destructions == 2 and not record.pending and patterns.locations(2).has(record.position) and record.position.distance_to(first) >= 96, "Same logical block's second replacement uses Center Cover"):
		return
	# Free original cells through real destruction before returning to that mask.
	for original_id in range(1,35):
		find_brick(combat,original_id).hit()
	await process_frame
	await process_frame
	var previous_instance: int = record.instance
	find_brick(combat,previous_instance).hit()
	await process_frame
	await process_frame
	if not check(not record.pending and patterns.locations(3).has(record.position) and record.destructions == 3 and combat.cleared_ice == 37, "Third destruction returns to Original while other blocks keep their own stages"):
		return
	combat.ice_destroyed(record.position,0,previous_instance)
	if not check(combat.cleared_ice == 37, "Duplicate old-instance destruction cannot count again or replace the new block"):
		return
	var at := Vector2(520,372)
	if not check(combat.ice_location_clear(at), "Safety fixture starts clear"):
		return
	combat.tanks.positions[22] = at+Vector2(89,0)
	if not check(not combat.ice_location_clear(at), "Current authoritative tank position enforces buffer"):
		return
	combat.tanks.positions[22] = Vector2(-1000,-1000)
	combat.moose[0].position = at+Vector2(0,89)
	if not check(not combat.ice_location_clear(at), "Moose buffer enforced"):
		return
	combat.moose[0].position = Vector2(-1000,-1000)
	if not check(not combat.ice_location_clear(combat.proxies[1].spawn_position), "Empty future tank spawn remains protected"):
		return
	combat.add_brick(at+Vector2(48,0),-1)
	if not check(combat.ice_location_clear(at) and not combat.ice_location_clear(at+Vector2(48,0)), "Adjacent cells may touch but cannot overlap"):
		return
	# Remove fixture-only obstacle before cycling all 35 logical blocks beyond the old 105-break limit.
	for child in combat.get_children():
		if child is Combat.Brick and child.position == at+Vector2(48,0):
			child.free()
	var replacements := 2
	var rewards := 0
	var passes := 0
	while not combat.ice_records.values().all(func(value): return value.destructions >= 6) and passes < 100:
		passes += 1
		combat.retry_pending_ice()
		for child in combat.get_children():
			if child is Combat.Brick and not child.reinforced and not child.broken:
				var id := int(child.get_meta("ice_id"))
				if id >= 35:
					replacements += 1
					if not child.powerup.is_empty():
						rewards += 1
				var logical: Dictionary = combat.ice_records[int(child.get_meta("original_ice_id"))]
				if id >= 35 and not check(patterns.locations(logical.destructions).has(child.position), "Every replacement belongs to its own stage mask"):
					return
				child.hit()
		await process_frame
		await process_frame
	if not check(combat.cleared_ice >= 210 and combat.ice_records.size() == 35 and combat.pending_ice.size()+combat.tanks.extra_ice.size() == 35 and combat.ice_records.values().all(func(value): return value.destructions >= 6), "Every block completes at least two cycles with bounded live/pending state"):
		return
	if not check(replacements == combat.cleared_ice - 35 and rewards > 0 and rewards < replacements and combat.next_ice > 210, "Replacement powerups and fresh instance IDs continue across cycles"):
		return
	if not check(not combat.ended, "Repeated ice cycles do not end the tank match"):
		return
	combat.free()
	var closing := BlockedCombat.new()
	closing.tanks = Tanks.new(2)
	closing.tanks.add_player(1)
	closing.tanks.add_player(22)
	closing.process_mode = Node.PROCESS_MODE_DISABLED
	closing.forced_block = true
	root.add_child(closing)
	find_brick(closing,0).hit()
	closing.proxies[22].lives = 1
	closing.proxies[22].take_damage(100)
	await process_frame
	await process_frame
	if not check(closing.ended and closing.pending_ice.is_empty() and closing.next_ice == 35 and not closing.ice_records[0].pending, "Match end cancels pending and deferred ice placements"):
		return
	print("PASS ice lifecycle: masks, blocked retry, buffers, adjacency, distance, repeated cycles beyond 210 breaks, powerups and bounded state")
	quit()
