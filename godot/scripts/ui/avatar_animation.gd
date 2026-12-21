extends RefCounted
## 房主头像动作状态机：只管理动作、帧进度和贴图区域，不持有任何界面节点。
## 每个动作只播放一次，结束后自动回到 idle；悬停随机动作只在空闲时触发。

const FPS := 25.0
const IDLE_CLIP := "idle"
const HOVER_CLIPS: Array[String] = ["act1", "act2"]
const CLIP_CONFIG := {
	"idle": {
		"path": "res://art/hero/Demon Princess/idle.png",
		"columns": 1,
		"rows": 1,
		"frames": 1,
		"frameSize": Vector2(1024.0, 1024.0),
	},
	"act1": {
		"path": "res://art/hero/Demon Princess/act1.png",
		"columns": 8,
		"rows": 8,
		"frames": 64,
		"frameSize": Vector2(256.0, 256.0),
	},
	"act2": {
		"path": "res://art/hero/Demon Princess/act2.png",
		"columns": 8,
		"rows": 8,
		"frames": 64,
		"frameSize": Vector2(256.0, 256.0),
	},
	"over": {
		"path": "res://art/hero/Demon Princess/over.png",
		"columns": 8,
		"rows": 8,
		"frames": 64,
		"frameSize": Vector2(256.0, 256.0),
	},
	"come": {
		"path": "res://art/hero/Demon Princess/come.png",
		"columns": 5,
		"rows": 5,
		"frames": 25,
		"frameSize": Vector2(256.0, 256.0),
	},
	"no": {
		"path": "res://art/hero/Demon Princess/no.png",
		"columns": 5,
		"rows": 5,
		"frames": 25,
		"frameSize": Vector2(256.0, 256.0),
	},
}

var _clip := IDLE_CLIP
var _frame := 0
var _elapsed := 0.0
var _playing := false


static func has_clip(clip: String) -> bool:
	return CLIP_CONFIG.has(clip)


static func texture_path_for(clip: String) -> String:
	if not CLIP_CONFIG.has(clip):
		return ""
	return str(CLIP_CONFIG[clip].get("path", ""))


static func frame_count_for(clip: String) -> int:
	if not CLIP_CONFIG.has(clip):
		return 0
	return int(CLIP_CONFIG[clip].get("frames", 0))


static func frame_region_for(clip: String, frame: int) -> Rect2:
	if not CLIP_CONFIG.has(clip):
		return Rect2()
	var config: Dictionary = CLIP_CONFIG[clip]
	var columns := maxi(1, int(config.get("columns", 1)))
	var frames := maxi(1, int(config.get("frames", 1)))
	var frame_size: Vector2 = config.get("frameSize", Vector2.ZERO)
	var safe_frame := clampi(frame, 0, frames - 1)
	var column := safe_frame % columns
	var row := int(safe_frame / columns)
	return Rect2(Vector2(column * frame_size.x, row * frame_size.y), frame_size)


func play(clip: String, force: bool = false) -> bool:
	if not has_clip(clip):
		return false
	if clip == IDLE_CLIP:
		var changed := not is_idle()
		reset()
		return changed
	if not force and _playing and _clip == clip:
		return false
	_clip = clip
	_frame = 0
	_elapsed = 0.0
	_playing = true
	return true


func play_hover(random: RandomNumberGenerator) -> bool:
	if not is_idle() or random == null:
		return false
	var index := random.randi_range(0, HOVER_CLIPS.size() - 1)
	return play(HOVER_CLIPS[index], true)


func is_idle() -> bool:
	return _clip == IDLE_CLIP and not _playing


func is_playing() -> bool:
	return _playing


func tick(delta: float) -> bool:
	if not _playing or delta <= 0.0:
		return false
	var frame_seconds := 1.0 / FPS
	var frames := frame_count_for(_clip)
	if frames <= 0:
		reset()
		return true
	_elapsed += delta
	var changed := false
	while _elapsed >= frame_seconds:
		_elapsed -= frame_seconds
		_frame += 1
		changed = true
		if _frame >= frames:
			reset()
			return true
	return changed


func reset() -> void:
	_clip = IDLE_CLIP
	_frame = 0
	_elapsed = 0.0
	_playing = false


func frame_region() -> Rect2:
	return frame_region_for(_clip, _frame)


func get_clip() -> String:
	return _clip


func get_frame() -> int:
	return _frame