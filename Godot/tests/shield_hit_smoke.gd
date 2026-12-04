extends "res://tests/combined_smoke.gd"
func run() -> void:
	var tank = preload("res://scripts/player.gd").new()
	root.add_child(tank)
	tank.set_physics_process(false)
	tank.damage_enabled = true
	tank.apply_powerup("shield")
	if not check(tank.shield_time == 10, "Shield starts at ten seconds"):
		return
	tank.take_projectile_hit(40)
	if not check(tank.shield_time == 10 and tank.health == 100 and not tank.take_moose_hit(), "Ordinary shots and moose do not shorten shield"):
		return
	tank.respawn_protection = 2
	tank.take_projectile_hit(40,true)
	if not check(tank.shield_time == 10, "Respawn protection also rejects heavy shield penalty"):
		return
	tank.respawn_protection = 0
	for expected in [8,6,4,2,0]:
		tank.take_projectile_hit(40,true)
		if not check(tank.shield_time == expected and tank.health == 100, "Each heavy hit removes two seconds; exhausting hit is absorbed"):
			return
	tank.take_projectile_hit(40,true)
	if not check(tank.health == 60, "Later heavy hit damages unshielded tank"):
		return
	tank.apply_powerup("shield")
	tank.advance_vitals(7)
	tank.apply_powerup("shield")
	if not check(tank.shield_time == 10, "Repeat shield refreshes rather than stacks"):
		return
	tank.apply_powerup("heavy")
	tank.apply_powerup("speed")
	tank.advance_vitals(10)
	if not check(tank.shield_time == 0 and tank.heavy_time == 20 and tank.speed_time == 20, "Natural ten-second expiry leaves other durations unchanged"):
		return
	print("PASS shield: ten seconds, normal/moose immunity, heavy reductions, exhausting-hit absorption, refresh and natural expiry")
	quit()
