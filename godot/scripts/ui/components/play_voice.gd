extends Node
## 出牌语音组件：监听牌局快照中的最新出牌，把牌型映射成有序本地语音片段并播放。
## 只负责音频播放与去重；牌型到语音的映射由 play_voice_model.gd 负责。

const PlayVoiceModel = preload("res://scripts/ui/play_voice_model.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const VOICE_DIR := "res://audio/voice/"

var _variant_cache: Dictionary = {}  # clip_name → 最大变体编号

@onready var effects = %TableSounds
@onready var _player: AudioStreamPlayer = %Player

var _room_code := ""
var _has_synced := false
var _last_signature := ""
var _current_plan: Array[String] = []
var _pending_clips: Array[String] = []
var _announcement_count := 0
var _stream_cache: Dictionary = {}
var _volume_percent: int = AudioSettingsStore.DEFAULT_VOLUME_PERCENT
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_volume_percent = AudioSettingsStore.load_percent()
	_apply_volume()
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
		effects.play_effect("card")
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
		var stream = _load_clip(clip_name)
		if stream == null:
			continue
		_player.stream = stream
		# 无头测试或无音频输出设备时仍保留计划与计数，但不等待 finished 信号。
		if DisplayServer.get_name() == "headless":
			_pending_clips.clear()
			return
		_player.play()
		return


func _load_clip(clip_name: String):
	## 动态发现 clip_name 有多少个变体文件，然后随机选一个。
	## 每种音频可以有不同数量的文件——放多少个就用多少个。
	var max_n := _discover_variant_count(clip_name)
	if max_n <= 0:
		push_warning("PlayVoice: no variants found for " + clip_name)
		return null

	var variant := _rng.randi_range(1, max_n)
	var path := VOICE_DIR + clip_name + "_" + str(variant) + ".wav"
	if _stream_cache.has(path):
		return _stream_cache[path]

	# 不使用 load(path) 因为 Godot headless 模式下新文件不会被导入缓存。
	# 改用 FileAccess 直接读取 WAV 字节并构造 AudioStreamWAV。
	var stream := _load_wav_direct(path)
	if stream != null:
		_stream_cache[path] = stream
	return stream


## 扫描 VOICE_DIR 目录，找出 clip_name_*.wav 的最大编号。
## 结果缓存到 _variant_cache，每个 clip_name 只扫一次。
## 每种音频允许不同数量的文件——pass 可以只有 2 个变体，bid_1 可以有 6 个，互不影响。
func _discover_variant_count(clip_name: String) -> int:
	if _variant_cache.has(clip_name):
		return _variant_cache[clip_name]

	var dir_path := ProjectSettings.globalize_path(VOICE_DIR)
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_warning("PlayVoice: cannot open voice dir " + dir_path)
		_variant_cache[clip_name] = 0
		return 0

	var prefix := clip_name + "_"
	var max_n := 0
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.begins_with(prefix) and fname.ends_with(".wav"):
			# 提取 clip_name_N.wav 中的 N
			var suffix := fname.trim_prefix(prefix).trim_suffix(".wav")
			var n := int(suffix)
			if n > max_n:
				max_n = n
		fname = dir.get_next()
	dir.list_dir_end()

	if max_n <= 0:
		push_warning("PlayVoice: no file matching " + prefix + "N.wav in voice dir")
	_variant_cache[clip_name] = max_n
	return max_n


## 直接读取 WAV 文件（PCM 16-bit mono）字节，不依赖 Godot 资源导入系统。
func _load_wav_direct(path: String) -> AudioStreamWAV:
	var dir := ProjectSettings.globalize_path(path.get_base_dir())
	var fname := path.get_file()
	var full_path := dir.path_join(fname)
	var f := FileAccess.open(full_path, FileAccess.READ)
	if f == null:
		push_warning("PlayVoice: cannot open " + full_path)
		return null

	var bytes := f.get_buffer(f.get_length())
	f.close()
	if bytes.size() < 44:
		return null

	# 跳过 RIFF/WAVE 头，寻找 data 块
	var offset := 12
	var data_start := -1
	var data_size := 0
	while offset < bytes.size() - 8:
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_len := bytes.decode_s32(offset + 4)
		if chunk_id == "data":
			data_start = offset + 8
			data_size = chunk_len
			break
		offset += 8 + chunk_len

	if data_start < 0 or data_start + data_size > bytes.size():
		return null

	var result := AudioStreamWAV.new()
	# 16-bit mono PCM; format=0 表示 PCM
	result.format = AudioStreamWAV.FORMAT_16_BITS
	result.mix_rate = 24000
	result.stereo = false
	result.data = bytes.slice(data_start, data_start + data_size)
	return result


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


func get_volume_db() -> float:
	if _player == null:
		return AudioSettingsStore.volume_db_from_percent(_volume_percent)
	return _player.volume_db


func _apply_volume() -> void:
	if _player != null:
		_player.volume_db = AudioSettingsStore.volume_db_from_percent(_volume_percent)
