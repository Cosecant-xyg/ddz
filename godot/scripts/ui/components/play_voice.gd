extends Node
## 出牌语音组件：监听牌局快照中的最新出牌，把牌型映射成有序本地语音片段并播放。
## 只负责音频播放与去重；牌型到语音的映射由 play_voice_model.gd 负责。

const PlayVoiceModel = preload("res://scripts/ui/play_voice_model.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")

@onready var effects = %TableSounds
@onready var _player: AudioStreamPlayer = %Player

var _room_code := ""
var _has_synced := false
var _last_signature := ""
var _current_plan: Array[String] = []
var _pending_clips: Array[String] = []
var _announcement_count := 0
var _volume_percent: int = AudioSettingsStore.DEFAULT_VOLUME_PERCENT
var _effects_volume_percent: int = AudioSettingsStore.DEFAULT_EFFECTS_PERCENT


func _ready() -> void:
	_volume_percent = AudioSettingsStore.load_percent()
	_effects_volume_percent = AudioSettingsStore.load_effects_percent()
	_apply_volume()
	_apply_effects_volume()
	if effects != null:
		effects.reset()
	if _player != null:
		_player.finished.connect(_on_player_finished)


## 离开房间或重新进入新房间时清空语音会话，避免把旧牌局的最后一张牌当成新出牌。
func reset_session() -> void:
	_room_code = ""
	_has_synced = false
	_last_signature = ""
	_current_plan.clear()
	_pending_clips.clear()
	_announcement_count = 0
	if effects != null:
		effects.reset()
	if _player != null:
		_player.stop()
		_player.stream = null


## 每次收到权威状态快照时调用。首次快照只记录基线，不补播加入前已经出现的牌。
func sync_state(state: Dictionary) -> void:
	var next_room := str(state.get("roomCode", ""))
	# 主界面的牌桌节点会跨房间复用（离开房间只隐藏），空房间或不同房间都必须清空会话。
	if next_room != _room_code:
		reset_session()
	_room_code = next_room
	var signature: String = str(PlayVoiceModel.play_signature(state))
	if not _has_synced:
		_has_synced = true
		_last_signature = signature
		return
	if signature == "":
		# 一圈都不要或新一局开始：清空当前签名，下一手同牌型仍能正常播报。
		_last_signature = ""
		return
	if signature == _last_signature:
		return
	_last_signature = signature
	var action = state.get("lastAction")
	if (action is Dictionary and action.get("type") == "play") or (not action is Dictionary and state.get("currentCombo") != null):
		play_effect("card")
	_current_plan = PlayVoiceModel.clip_plan(state)
	if _current_plan.is_empty():
		return
	_announcement_count += 1
	_pending_clips = _current_plan.duplicate()
	if _player != null and _player.playing:
		_player.stop()
	_play_next_clip()


func _play_next_clip() -> void:
	if _player == null:
		return
	while not _pending_clips.is_empty():
		var clip_name: String = _pending_clips.pop_front()
		var stream := ArtAssetStore.load_voice(clip_name)
		if stream == null:
			continue
		_player.stream = stream
		# 无头测试或无音频输出设备时仍保留计划与计数，但不等待 finished 信号。
		if DisplayServer.get_name() == "headless":
			_pending_clips.clear()
			return
		_player.play()
		return


func _on_player_finished() -> void:
	_play_next_clip()


func get_last_plan() -> Array:
	return _current_plan.duplicate()


func get_announcement_count() -> int:
	return _announcement_count


func get_last_signature() -> String:
	return _last_signature

## 设置出牌提示音音量（0～100），立即应用到播放器并写入持久化配置。
func set_volume_percent(percent: int) -> void:
	_volume_percent = clampi(percent, 0, 100)
	_apply_volume()
	AudioSettingsStore.save_percent(_volume_percent)


func get_volume_percent() -> int:
	return _volume_percent


func play_effect(item: String) -> void:
	if effects != null:
		effects.play_effect(item)


func set_effect_volume_percent(percent: int) -> void:
	_effects_volume_percent = clampi(percent, 0, 100)
	_apply_effects_volume()
	AudioSettingsStore.save_effects_percent(_effects_volume_percent)


func get_effect_volume_percent() -> int:
	return _effects_volume_percent


func _apply_effects_volume() -> void:
	if effects != null:
		effects._apply(_effects_volume_percent)


func get_volume_db() -> float:
	if _player == null:
		return AudioSettingsStore.volume_db_from_percent(_volume_percent)
	return _player.volume_db


func _apply_volume() -> void:
	if _player != null:
		_player.volume_db = AudioSettingsStore.volume_db_from_percent(_volume_percent)
