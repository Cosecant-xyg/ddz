extends RefCounted
## 本地音频设置存储：分别持久化语音、音效和背景音乐音量（0～100），与界面节点解耦。

const CONFIG_PATH := "user://mfl_audio_settings.cfg"
const DEFAULT_VOLUME_PERCENT := 80
const DEFAULT_EFFECTS_PERCENT := 55
const DEFAULT_MUSIC_PERCENT := 20


static func volume_db_from_percent(percent: int) -> float:
	var clamped := clampi(percent, 0, 100)
	if clamped <= 0:
		return -80.0
	return linear_to_db(float(clamped) / 100.0)


static func load_percent(path: String = CONFIG_PATH) -> int:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return DEFAULT_VOLUME_PERCENT
	return _voice_percent(config)


static func save_percent(percent: int, path: String = CONFIG_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	# 旧配置只有语音值，首次改动之前记住迁移出的音效值，避免滑块联动。
	config.set_value("audio", "effectsVolumePercent", _effects_percent(config))
	config.set_value("audio", "musicVolumePercent", _music_percent(config))
	config.set_value("audio", "voiceVolumePercent", clampi(percent, 0, 100))
	config.save(path)


static func _voice_percent(config: ConfigFile) -> int:
	return clampi(int(config.get_value("audio", "voiceVolumePercent", DEFAULT_VOLUME_PERCENT)), 0, 100)


static func _effects_percent(config: ConfigFile) -> int:
	var voice := _voice_percent(config)
	return clampi(int(config.get_value("audio", "effectsVolumePercent", voice)), 0, 100)


static func _music_percent(config: ConfigFile) -> int:
	return clampi(int(config.get_value("audio", "musicVolumePercent", DEFAULT_MUSIC_PERCENT)), 0, 100)


static func load_effects_percent(path: String = CONFIG_PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	return _effects_percent(config)


static func save_effects_percent(percent: int, path: String = CONFIG_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("audio", "voiceVolumePercent", _voice_percent(config))
	config.set_value("audio", "effectsVolumePercent", clampi(percent, 0, 100))
	config.set_value("audio", "musicVolumePercent", _music_percent(config))
	config.save(path)


static func load_music_percent(path: String = CONFIG_PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	return _music_percent(config)


static func save_music_percent(percent: int, path: String = CONFIG_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("audio", "voiceVolumePercent", _voice_percent(config))
	config.set_value("audio", "effectsVolumePercent", _effects_percent(config))
	config.set_value("audio", "musicVolumePercent", clampi(percent, 0, 100))
	config.save(path)
