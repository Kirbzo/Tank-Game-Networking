extends Node2D
## Host-only logical world. Reuses the imported client's projectile/brick/moose rules.
signal confirmed(kind: String, data: Dictionary)
const Bullet = preload("res://scripts/bullet.gd")
const Brick = preload("res://scripts/brick.gd")
const Moose = preload("res://scripts/moose.gd")
const TankWorld = preload("res://tank_world.gd")
const Player = preload("res://scripts/player.gd")
const Powerups = preload("res://scripts/powerups.gd")
const FIRE_INTERVAL = preload("res://scripts/player.gd").FIRE_INTERVAL
const CORNERS = preload("res://scripts/game.gd").CORNERS
const IcePatterns = preload("res://ice_respawn_patterns.gd")
const ICE_RESPAWN_DELAY := 0.0 # Adjustable later; current choice is instant.
const ICE_RETRY_INTERVAL := 0.1
const ICE_POWERUP_CHANCE := 8.0 / 35.0
var tanks: RefCounted
var controls: Dictionary = {}
var aims: Dictionary = {}
var cooldowns: Dictionary = {}
var proxies: Dictionary = {}
var bullets: Dictionary = {}
var moose: Array = []
var next_shot := 0
var fire_requests: Dictionary = {}
var interactions_enabled := true
var ended := false
var previous_lives: Dictionary = {}
var vitals_revision := 0
var match_elapsed := 0.0
var match_shots := 0
var next_ice := 35
var ice_revision := 0
var cleared_ice := 0
var ice_records: Dictionary = {}
var pending_ice: Dictionary = {}
var ice_retry_elapsed := 0.0
var ice_retry_scheduled := false

class LanPlayer extends "res://scripts/player.gd":
	func take_moose_hit(away_from_moose: Vector2 = Vector2.ZERO) -> bool:
		if respawn_protection > 0.0:
			return false
		return super.take_moose_hit(away_from_moose)

func _ready() -> void:
	# Authority coordinates never inherit the visual arena's viewport scaling.
	top_level = true
	global_position = Vector2.ZERO
	hide()
	for center in TankWorld.border_centers():
		add_brick(center, -1)
	var centers := TankWorld.ice_centers()
	for id in range(centers.size()):
		add_brick(centers[id], id)
	for peer in tanks.positions:
		# Reuse Local Duel's actual tank damage/life logic, but never its local input.
		var proxy := LanPlayer.new()
		proxy.position = tanks.positions[peer]
		proxy.damage_enabled = interactions_enabled
		add_child(proxy)
		proxy.set_physics_process(false)
		proxy.collision_mask = 0
		proxies[peer] = proxy
		previous_lives[peer] = proxy.lives
		proxy.vitals_changed.connect(report_vitals.bind(peer))
		proxy.damaged.connect(func(): confirmed.emit("tank_hit", {"peer": peer}))
		proxy.exploded.connect(func(): confirmed.emit("explosion", {"position": proxy.position, "peer": peer}))
		proxy.lives_depleted.connect(finish_duel)
		proxy.moose_hit.connect(func():
			tanks.hit_push[peer] = proxy.hit_push
			tanks.contact_cooldowns[peer] = proxy.moose_cooldown
			confirmed.emit("contact", {"peer": peer}))
		aims[peer] = Vector2.RIGHT
		cooldowns[peer] = 0.0
	for i in range(CORNERS.size()):
		var animal := Moose.new()
		animal.position = CORNERS[i]
		animal.heading = Vector2.RIGHT if i % 2 == 0 else Vector2.LEFT
		animal.emerge_delay = 0.6 + i * 0.25
		animal.tanks = proxies.values()
		# Logical host positions, not offline tank physics, determine contact here.
		animal.authoritative_contacts = true
		animal.provoked.connect(func(): confirmed.emit("moose_angry", {}))
		animal.emerged.connect(func(): confirmed.emit("moose_roar", {}))
		add_child(animal)
		animal.set_physics_process(interactions_enabled)
		moose.append(animal)

func set_interactions_enabled(enabled: bool) -> void:
	interactions_enabled = enabled
	for proxy in proxies.values():
		proxy.damage_enabled = enabled and not ended
	for child in get_children():
		if child is Brick:
			child.reinforced = int(child.get_meta("ice_id", -1)) < 0 or not enabled
	for animal in moose:
		animal.set_physics_process(enabled)

func clear_shots() -> void:
	for bullet in bullets.values():
		bullet.free()
	controls.clear()

func add_brick(at: Vector2, id: int, original_id := -1) -> void:
	var brick := Brick.new()
	brick.position = at
	brick.reinforced = id < 0 or not interactions_enabled
	brick.set_meta("ice_id", id)
	if id >= 0:
		if original_id < 0:
			original_id = id
		brick.set_meta("original_ice_id", original_id)
		if not ice_records.has(original_id):
			ice_records[original_id] = {"destructions": 0, "instance": id, "position": at, "pending": false, "ready_at": 0.0}
		if id < 32 and id % 4 == 2:
			brick.powerup = Powerups.TYPES[(id / 4) % Powerups.TYPES.size()]
		elif id >= 35 and randf() < ICE_POWERUP_CHANCE:
			brick.powerup = Powerups.TYPES.pick_random()
		brick.powerup_released.connect(award_powerup.bind(at))
		brick.destroyed.connect(ice_destroyed.bind(original_id, id))
	add_child(brick)

func ice_destroyed(at: Vector2, original_id: int, id: int) -> void:
	if ended or not interactions_enabled or not ice_records.has(original_id):
		return
	var record: Dictionary = ice_records[original_id]
	if int(record.instance) != id or record.pending:
		return
	record.destructions += 1
	record.instance = -1
	record.position = at
	record.pending = true
	record.ready_at = match_elapsed + ICE_RESPAWN_DELAY
	if id < 35:
		tanks.removed_ice[id] = true
	tanks.extra_ice.erase(id)
	cleared_ice += 1
	ice_revision += 1
	confirmed.emit("ice", {"id": id, "revision": ice_revision})
	pending_ice[original_id] = true
	request_ice_retry()

func request_ice_retry() -> void:
	if not ice_retry_scheduled:
		ice_retry_scheduled = true
		retry_pending_ice.call_deferred()

func retry_pending_ice() -> void:
	ice_retry_scheduled = false
	if ended or not interactions_enabled:
		return
	for original_id in pending_ice.keys():
		var record: Dictionary = ice_records[original_id]
		if match_elapsed >= float(record.ready_at):
			replace_brick(original_id)

func award_powerup(kind: String, recipient: Node, at: Vector2) -> void:
	if not interactions_enabled or ended or recipient not in proxies.values() or not recipient.active:
		return
	recipient.apply_powerup(kind)
	confirmed.emit("powerup", {"kind": kind, "position": at})

func heavy_blast(at: Vector2, shooter: Node) -> void:
	if not interactions_enabled or ended:
		return
	for brick in get_children():
		if brick is Brick and not brick.reinforced and not brick.broken and brick.position.distance_to(at) <= Powerups.BLAST_RADIUS:
			brick.hit(shooter)

func replace_brick(original_id: int) -> void:
	if not interactions_enabled or ended or not pending_ice.has(original_id):
		return
	var record: Dictionary = ice_records[original_id]
	var locations := IcePatterns.locations(int(record.destructions))
	locations.shuffle()
	for location in locations:
		if location.distance_to(record.position) < 96.0 or not ice_location_clear(location):
			continue
		var id := next_ice
		next_ice += 1
		record.position = location
		record.instance = id
		record.pending = false
		pending_ice.erase(original_id)
		tanks.extra_ice[id] = location
		add_brick(location, id, original_id)
		ice_revision += 1
		confirmed.emit("ice_spawn", {"id": id, "position": location, "revision": ice_revision})
		return

func ice_location_clear(location: Vector2) -> bool:
	if tanks.spawn_points.any(func(spawn): return location.distance_to(spawn) < 90.0):
		return false
	for peer in proxies:
		if location.distance_to(proxies[peer].spawn_position) < 90.0 or location.distance_to(tanks.positions[peer]) < 90.0:
			return false
	for body in get_children():
		if body is Brick and not body.broken:
			# Adjacent grid cells may touch, as in the pictured walls, but never overlap.
			if absf(body.position.x - location.x) < 48.0 and absf(body.position.y - location.y) < 40.0:
				return false
		elif body is Moose and body.position.distance_to(location) < 90.0:
			return false
	return true

func accept_input(peer: int, direction: Vector2, fire: bool, sequence: int, now: int) -> bool:
	if ended or not proxies.has(peer) or not proxies[peer].active:
		return false
	if not aims.has(peer) or not direction.is_finite() or absf(direction.length_squared() - 1.0) > 0.001:
		return false
	if sequence <= int(controls.get(peer, {}).get("sequence", 0)) or sequence > 2147483647:
		return false
	controls[peer] = {"sequence": sequence, "at": now, "fire": fire}
	aims[peer] = direction.normalized()
	return true

func refresh_collision_bodies() -> void:
	tanks.moose_positions.clear()
	for animal in moose:
		tanks.moose_positions.append(animal.position)
	tanks.inactive_peers.clear()
	for peer in proxies:
		tanks.speed_multipliers[peer] = Powerups.SPEED_MULTIPLIER if proxies[peer].speed_time > 0.0 else 1.0
		if not proxies[peer].active:
			tanks.inactive_peers.append(peer)

func _physics_process(delta: float) -> void:
	if ended:
		return
	if interactions_enabled:
		match_elapsed += delta
	for peer in proxies:
		proxies[peer].position = tanks.positions[peer]
		proxies[peer].advance_vitals(delta)
		# Keep the existing shared movement/contact cooldown in sync with player.gd.
		proxies[peer].moose_cooldown = maxf(proxies[peer].moose_cooldown, float(tanks.contact_cooldowns.get(peer, 0.0)))
		cooldowns[peer] = maxf(0.0, cooldowns[peer] - delta)
		var input: Dictionary = controls.get(peer, {})
		if input.get("fire", false) and Time.get_ticks_msec() - int(input.get("at", 0)) <= 250 and cooldowns[peer] <= 0:
			shoot(peer)
	if interactions_enabled and not pending_ice.is_empty():
		ice_retry_elapsed += delta
		if ice_retry_elapsed >= ICE_RETRY_INTERVAL:
			ice_retry_elapsed = 0.0
			request_ice_retry()

func request_fire(peer: int, direction: Vector2, sequence: int) -> bool:
	if ended or not proxies.has(peer) or not proxies[peer].active:
		return false
	if not aims.has(peer) or not direction.is_finite() or absf(direction.length_squared() - 1.0) > 0.001:
		return false
	if sequence <= int(fire_requests.get(peer, 0)) or sequence > 2147483647:
		return false
	fire_requests[peer] = sequence
	if cooldowns[peer] > 0:
		return false
	aims[peer] = direction.normalized()
	shoot(peer)
	return true

func shoot(peer: int) -> void:
	if ended or not proxies.has(peer) or not proxies[peer].active:
		return
	if interactions_enabled:
		match_shots += 1
	cooldowns[peer] = FIRE_INTERVAL
	next_shot += 1
	var id := next_shot
	var bullet := Bullet.new()
	# Preview shots pass through tanks/moose; matches reuse local swept hit rules.
	bullet.hits_moose = interactions_enabled
	bullet.hits_tanks = interactions_enabled
	bullet.shooter = proxies[peer]
	bullet.heavy = interactions_enabled and proxies[peer].heavy_time > 0.0
	bullet.heavy_impact = heavy_blast
	bullet.origin = tanks.positions[peer]
	bullet.direction = aims[peer]
	bullet.position = bullet.origin + bullet.direction * 50.0
	bullet.impact = func(at): confirmed.emit("impact", {"id": id, "position": at})
	bullet.tree_exiting.connect(func():
		bullets.erase(id)
		if is_inside_tree() and not is_queued_for_deletion():
			confirmed.emit("remove", {"id": id}))
	bullets[id] = bullet
	add_child(bullet)
	confirmed.emit("shot", {"id": id, "peer": peer, "position": bullet.position, "direction": bullet.direction, "heavy": bullet.heavy})

func snapshot() -> Dictionary:
	var shots := {}
	for id in bullets:
		shots[id] = bullets[id].position
	var animals := []
	for animal in moose:
		animals.append({"position": animal.position, "heading": animal.heading, "gait": animal.gait, "anger": animal.anger_remaining, "sprite_position": animal.sprite.position, "sprite_rotation": animal.sprite.rotation})
	return {"aims": aims.duplicate(), "shots": shots, "moose": animals, "vitals": vitals(), "revision": vitals_revision, "ice_revision": ice_revision, "removed_ice": tanks.removed_ice.duplicate(), "extra_ice": tanks.extra_ice.duplicate()}

func vitals() -> Dictionary:
	var result := {}
	for peer in proxies:
		var proxy = proxies[peer]
		result[peer] = {"health": proxy.health, "lives": proxy.lives, "active": proxy.active, "protection": proxy.respawn_protection, "heavy": proxy.heavy_time, "shield": proxy.shield_time, "speed": proxy.speed_time, "recovery": proxy.recovery_time}
	return result

func report_vitals(peer: int) -> void:
	vitals_revision += 1
	var proxy = proxies[peer]
	var respawned: bool = proxy.lives < int(previous_lives[peer]) and proxy.active
	if not proxy.active:
		controls.erase(peer)
		proxy.set_deferred("collision_layer", 0)
		tanks.directions[peer] = Vector2.ZERO
		tanks.hit_push.erase(peer)
		tanks.bounce_push.erase(peer)
	previous_lives[peer] = proxy.lives
	if respawned:
		tanks.positions[peer] = proxy.position
		tanks.directions[peer] = Vector2.ZERO
		tanks.hit_push.erase(peer)
		tanks.bounce_push.erase(peer)
		tanks.input_times.erase(peer)
	confirmed.emit("vitals", {"vitals": vitals(), "revision": vitals_revision, "positions": tanks.positions.duplicate(), "tick": tanks.tick, "acks": tanks.processed_sequences.duplicate(), "respawn": peer if respawned else 0})

func remove_player(peer: int) -> void:
	if not proxies.has(peer):
		return
	var proxy: Node = proxies[peer]
	for bullet in bullets.values():
		if bullet.shooter == proxy:
			bullet.free()
	proxies.erase(peer)
	for values in [controls, aims, cooldowns, previous_lives, fire_requests]:
		values.erase(peer)
	tanks.remove_player(peer)
	for animal in moose:
		animal.tanks = proxies.values()
	proxy.free()
	vitals_revision += 1

func finish_duel() -> void:
	if ended or not interactions_enabled:
		return
	var survivors: Array[int] = []
	for peer in proxies:
		if proxies[peer].active and proxies[peer].lives > 0:
			survivors.append(peer)
	if survivors.size() > 1:
		return
	ended = true
	pending_ice.clear()
	for record in ice_records.values():
		record.pending = false
	var winner: int = survivors[0] if survivors.size() == 1 else 0
	set_interactions_enabled(false)
	controls.clear()
	confirmed.emit("result", {"winner": winner, "vitals": vitals(), "revision": vitals_revision, "summary": {"elapsed": match_elapsed, "shots": match_shots, "cleared": cleared_ice}})
	clear_shots.call_deferred()
