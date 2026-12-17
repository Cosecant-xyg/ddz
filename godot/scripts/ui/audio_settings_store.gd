extends RefCounted
## 本地音频设置存储：持久化出牌提示音音量（0～100），与界面节点解耦。

const CONFIG_PATH := "user://mfl_audio_settings.cfg"
const DEFAULT_VOLUME_PERCENT := 80


static func volume_db_from_percent(percent: int) -> float:
	var clamped := clampi(percent, 0, 100)
	if clamped <= 0:
		return -80.0
	return linear_to_db(float(clamped) / 100.0)


static func load_percent(path: String = CONFIG_PATH) -> int:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return DEFAULT_VOLUME_PERCENT
	var loaded := int(config.get_value("audio", "voiceVolumePercent", DEFAULT_VOLUME_PERCENT))
	return clampi(loaded, 0, 100)


static func save_percent(percent: int, path: String = CONFIG_PATH) -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "voiceVolumePercent", clampi(percent, 0, 100))
	config.save(path)
