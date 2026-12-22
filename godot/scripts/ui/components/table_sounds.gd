extends Node
## 落牌独占一路，送礼复用三路播放器。音效不打断语音，连点同类礼物时合并密集的撞击声。
const Settings = preload("res://scripts/ui/audio_settings_store.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const DEFAULT_CLIPS := {
	"card": preload("res://audio/effects/card.wav"),
	"egg": preload("res://audio/effects/egg.wav"),
	"tomato": preload("res://audio/effects/tomato.wav"),
	"flower": preload("res://audio/effects/flower.wav"),
	"silver": preload("res://audio/effects/silver.wav"),
	"gold": preload("res://audio/effects/gold.wav"),
	"diamond": preload("res://audio/effects/diamond.wav"),
}
# 保留测试与旧调用读取的公开常量名。
const CLIPS := DEFAULT_CLIPS

var volume_percent := Settings.DEFAULT_EFFECTS_PERCENT
var _channels: Array[AudioStreamPlayer] = []
var _last_hit := {}
var _cursor := 0


func _ready() -> void:
	for i in 4:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_channels.append(player)
	_apply(Settings.load_effects_percent())


func reset() -> void:
	_last_hit.clear()
	_cursor = 0
	for channel in _channels:
		channel.stop()
		channel.stream = null


func art_assets_changed() -> void:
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
	if volume_percent == 0 or not DEFAULT_CLIPS.has(item):
		return
	var stream = ArtAssetStore.load_effect(item)
	if stream == null:
		stream = DEFAULT_CLIPS[item]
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
