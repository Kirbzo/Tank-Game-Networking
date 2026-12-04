extends AudioStreamPlayer
const Sound = preload("res://scripts/sound.gd")

func _ready() -> void:
	name = "LANRoomMusic"
	var track = preload("res://assets/audio/music.wav").duplicate()
	track.loop_mode = AudioStreamWAV.LOOP_FORWARD
	track.loop_begin = 0
	track.loop_end = track.data.size() / 2
	stream = track

func update_playback(enabled: bool, volume: float) -> void:
	volume = clampf(volume, 0.0, 1.0)
	volume_db = Sound.LEVELS.music + linear_to_db(maxf(volume, 0.00001))
	if enabled and volume > 0:
		if not playing:
			play()
	else:
		stop()
