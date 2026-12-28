extends Node
## 落牌独占一路，送礼复用三路播放器。音效不打断语音，连点同类礼物时合并密集的撞击声。
const Settings = preload("res://scripts/ui/audio_settings_store.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
## 运行时读取，避免缺少本机导入缓存时阻断牌桌和设置。导出包另行保留原始 WAV。
const DEFAULT_CLIP_PATHS := {
	"card": "res://audio/effects/card.wav",
	"egg": "res://audio/effects/egg.wav",
	"tomato": "res://audio/effects/tomato.wav",
	"flower": "res://audio/effects/flower.wav",
	"silver": "res://audio/effects/silver.wav",
	"gold": "res://audio/effects/gold.wav",
	"diamond": "res://audio/effects/diamond.wav",
}

var volume_percent := Settings.DEFAULT_EFFECTS_PERCENT
var _channels: Array[AudioStreamPlayer] = []
var _last_hit := {}
var _cursor := 0


func has_default_clips() -> bool:
	for item in DEFAULT_CLIP_PATHS:
		var stream := _load_default_clip(item)
		if stream == null or stream.get_length() <= 0.0:
			return false
	return true


func _load_default_clip(item: String) -> AudioStream:
	if not DEFAULT_CLIP_PATHS.has(item):
		return null
	var path: String = str(DEFAULT_CLIP_PATHS[item])
	var stream: AudioStream = ArtAssetStore._load_audio_path(path)
	return stream if stream != null and stream.get_length() > 0.0 else null


func _ready() -> void:
	for i in 4:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_channels.append(player)
	_apply(Settings.load_effects_percent())


func reset() -> void:
	_last_hit.clear()
	_cursor = 0
	_stop_channels()


func art_assets_changed() -> void:
	_stop_channels()


func _stop_channels() -> void:
	for channel in _channels:
		channel.stop()
		channel.stream = null


func _apply(percent: int) -> void:
	volume_percent = clampi(percent, 0, 100)
	for channel in _channels:
		channel.volume_db = Settings.volume_db_from_percent(volume_percent)
		if volume_percent == 0:
			channel.stop()


func set_volume_percent(percent: int) -> void:
	_apply(percent)
	Settings.save_effects_percent(volume_percent)


func play_effect(item: String) -> void:
	if volume_percent == 0 or not DEFAULT_CLIP_PATHS.has(item):
		return
	var stream = ArtAssetStore.load_effect(item)
	if stream == null:
		stream = _load_default_clip(item)
	# 自定义主题缺样本时回退到内置音效；没有可读音频则安全跳过。
	if stream == null or _channels.is_empty():
		return
	var index := 0
	if item != "card":
		var now := Time.get_ticks_msec()
		if now - int(_last_hit.get(item, -100)) < 70:
			return
		_last_hit[item] = now
		_cursor = _cursor % 3 + 1
		index = _cursor
	var player := _channels[index]
	player.stream = stream
	if DisplayServer.get_name() != "headless":
		player.play()
