extends "res://tests/lan_duel_smoke.gd"
func make_probe() -> Node:
	return Probe.new()
func test_protocol() -> String:
	return "lan-music-lifecycle-test"
func run() -> void:
	var hosting := OS.get_cmdline_user_args().has("host")
	app = load("res://application.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	lobby = app.lobby
	lobby.discovery.protocol = test_protocol()
	probe = make_probe()
	probe.name = "Probe"
	probe.test = self
	root.add_child(probe)
	enter_menu(hosting)
	if not hosting:
		if not check(await until(func(): return not lobby.discovery.games.is_empty()), "Discovery"):
			return
		lobby.game_id.text = lobby.discovery.games.keys()[0]
		lobby.join_game()
	if not check(await until(func(): return is_instance_valid(lobby.active_room) and lobby.active_room.phase == "ready" and lobby.active_room.player_names.size() == 2), "Ready peers"):
		return
	room = lobby.active_room

	if not hosting:
		var phases := {}
		var previous_phase := ""
		var deadline := Time.get_ticks_msec() + 25000
		while not probe.done and Time.get_ticks_msec() < deadline:
			phases[room.phase] = true
			if not check(room.room_music.playing == (room.phase not in ["countdown", "finished"]), "Guest phase controls music"):
				return
			if room.phase == "running" and previous_phase != "running":
				if not check(room.room_music.get_playback_position() < 0.5, "Guest match track restarts from beginning"):
					return
			previous_phase = room.phase
			probe.report.rpc_id(1, {"phase": room.phase, "music": room.room_music.playing})
			await create_timer(0.03).timeout
		if not check(probe.done and phases.has("countdown") and phases.has("running") and phases.has("finished"), "Guest covered full lifecycle"):
			return
		if not check(await until(func(): return is_instance_valid(lobby.disconnected_screen)), "Host departure"):
			return
		if not check(not is_instance_valid(room), "Disconnected room/audio freed"):
			return
		print("PASS LAN music guest: room/countdown/match/results/replay/disconnect")
		quit()
		return
	if not check(await until(func(): return probe.observed.get("music", false)), "Both room music players started"):
		return
	var original = room.room_music
	await create_timer(0.2).timeout
	app.client_menu.sound.set_volume(0)
	await create_timer(0.1).timeout
	if not check(not original.playing, "Mute stops room music"):
		return
	app.client_menu.sound.set_volume(0.4)
	await create_timer(0.1).timeout
	if not check(original.playing and absf(original.volume_db - (-27 + linear_to_db(0.4))) < 0.01, "Unmute resumes with inherited volume"):
		return
	await create_timer(1.1).timeout
	room.begin_game()
	if not check(await until(func(): return room.phase == "countdown" and probe.observed.get("phase") == "countdown"), "Both peers enter silent countdown"):
		return
	if not check(room.room_music == original and not original.playing and not probe.observed.get("music", true), "Countdown stops room music on both peers"):
		return
	if not check(await until(func(): return room.phase == "running" and probe.observed.get("phase") == "running"), "Running music on both peers"):
		return
	if not check(original.playing and original.get_playback_position() < 0.5 and probe.observed.get("music", false), "Match restarts same audio from beginning on both peers"):
		return
	var guest: int = lobby.multiplayer.get_peers()[0]
	room.combat.proxies[guest].active = false
	room.combat.proxies[guest].health = 0
	room.combat.proxies[guest].lives = 0
	room.combat.finish_duel()
	if not check(await until(func(): return room.phase == "finished" and probe.observed.get("phase") == "finished" and not probe.observed.get("music", true)), "Results stop both music players"):
		return
	if not check(not original.playing and room.combat_view.sound.voices.victory.playing, "Victory cue without music"):
		return
	room.request_start()
	if not check(await until(func(): return room.phase == "ready" and original.playing and probe.observed.get("phase") == "ready" and probe.observed.get("music", false)), "Replay restarts room music on both peers"):
		return
	room.begin_game()
	if not check(await until(func(): return room.phase == "countdown" and probe.observed.get("phase") == "countdown"), "Replay countdown"):
		return
	if not check(not original.playing and not probe.observed.get("music", true), "Replay countdown is silent"):
		return
	if not check(await until(func(): return room.phase == "running" and probe.observed.get("phase") == "running"), "Replay gameplay starts"):
		return
	if not check(original.playing and original.get_playback_position() < 0.5, "Replay starts fresh music loop"):
		return
	probe.finish.rpc_id(guest)
	await create_timer(0.15).timeout
	room.leave_room()
	await create_timer(0.15).timeout
	if not check(not is_instance_valid(original), "Leaving frees room-owned music"):
		return
	print("PASS LAN music host: waiting, mute/volume, countdown, match, result cue, replay, leave")
	quit()
