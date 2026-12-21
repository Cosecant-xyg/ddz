extends Control
## 魔女出牌特效层：飞机从左向右掠过出牌区上方，王炸在出牌区左侧播放火箭。
## 同一动作快照只触发一次；首次快照仅建立基线，headless 下只记录触发不绘制。

const ComboEffectModel = preload("res://scripts/ui/combo_effect_model.gd")

var _active: Array[Dictionary] = []
var _textures: Dictionary = {}
var _last_token := ""
var _initialized := false
var trigger_count := 0
var trigger_log: Array[String] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_process(false)


func reset() -> void:
	_active.clear()
	_last_token = ""
	_initialized = false
	set_process(false)
	queue_redraw()


func update_from_state(
	room_state: Dictionary,
	table_area: Control,
	felt_panel: Control
) -> void:
	var token := ComboEffectModel.action_token(room_state)
	if not _initialized:
		_initialized = true
		_last_token = token
		return
	if token.is_empty() or token == _last_token:
		return
	_last_token = token
	var effect := ComboEffectModel.effect_for_state(room_state)
	if effect.is_empty():
		return
	var area_size := table_area.size if table_area != null else size
	if area_size.x <= 1.0 or area_size.y <= 1.0:
		area_size = size
	var felt_rect := Rect2(
		area_size * 0.5 - Vector2(200.0, 75.0),
		Vector2(400.0, 150.0)
	)
	if felt_panel != null:
		felt_rect = Rect2(felt_panel.position, felt_panel.size)
	_trigger(effect, felt_rect, area_size)


func _trigger(effect: Dictionary, felt_rect: Rect2, area_size: Vector2) -> void:
	var kind := str(effect.get("effect", ""))
	if kind.is_empty():
		return
	trigger_count += 1
	trigger_log.append(kind)
	if DisplayServer.get_name() == "headless":
		return
	var config := ComboEffectModel.effect_config(kind)
	var texture := _texture_for(str(config.get("path", "")))
	var duration := maxf(ComboEffectModel.duration_for(kind), 0.1)
	var entry := {
		"effect": kind,
		"elapsed": 0.0,
		"duration": duration,
		"texture": texture,
		"frames": int(effect.get("frames", config.get("frames", 0))),
	}
	match kind:
		ComboEffectModel.EFFECT_FLY:
			entry.merge(ComboEffectModel.fly_geometry(felt_rect, area_size), true)
		ComboEffectModel.EFFECT_ROCKET:
			entry.merge(ComboEffectModel.rocket_geometry(felt_rect, area_size), true)
	_active.append(entry)
	set_process(true)
	queue_redraw()


func _texture_for(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	if _textures.has(path):
		return _textures[path] as Texture2D
	var loaded = load(path)
	var texture: Texture2D = loaded if loaded is Texture2D else null
	_textures[path] = texture
	return texture


func _process(delta: float) -> void:
	if _active.is_empty():
		set_process(false)
		return
	for index in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[index]
		entry.elapsed = float(entry.get("elapsed", 0.0)) + maxf(delta, 0.0)
		if float(entry.elapsed) >= float(entry.duration):
			_active.remove_at(index)
	set_process(not _active.is_empty())
	queue_redraw()


func _draw() -> void:
	for entry in _active:
		var kind := str(entry.get("effect", ""))
		if kind == ComboEffectModel.EFFECT_FLY:
			_draw_fly(entry)
		elif kind == ComboEffectModel.EFFECT_ROCKET:
			_draw_rocket(entry)


func _draw_fly(entry: Dictionary) -> void:
	var texture = entry.get("texture")
	if not texture is Texture2D:
		return
	var t := clampf(float(entry.elapsed) / maxf(float(entry.duration), 0.001), 0.0, 1.0)
	var size: Vector2 = entry.get("size", Vector2.ZERO)
	if size.x <= 0.0:
		return
	var start: Vector2 = entry.get("start", Vector2.ZERO)
	var finish: Vector2 = entry.get("end", Vector2.ZERO)
	var arc := float(entry.get("arc", 0.0))
	var alpha := smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(0.82, 1.0, t))
	if alpha <= 0.001:
		return
	var frames := int(entry.get("frames", 25))
	# 轻微拖尾，让飞越更流畅但不过度遮挡桌面。
	for trail_index in range(3, 0, -1):
		var lag := float(trail_index) * 0.035
		var tt := clampf(t - lag, 0.0, 1.0)
		if tt <= 0.0:
			continue
		var pos := start.lerp(finish, tt) + Vector2.UP * sin(PI * tt) * arc
		var region := ComboEffectModel.frame_region_for(ComboEffectModel.EFFECT_FLY, clampi(int(tt * frames), 0, frames - 1))
		draw_texture_rect_region(
			texture,
			Rect2(pos, size),
			region,
			Color(1.0, 0.78, 0.90, alpha * 0.10)
		)
	var fly_pos := start.lerp(finish, t) + Vector2.UP * sin(PI * t) * arc
	var frame := clampi(int(t * frames), 0, frames - 1)
	var region := ComboEffectModel.frame_region_for(ComboEffectModel.EFFECT_FLY, frame)
	draw_texture_rect_region(texture, Rect2(fly_pos, size), region, Color(1, 1, 1, alpha))


func _draw_rocket(entry: Dictionary) -> void:
	var texture = entry.get("texture")
	if not texture is Texture2D:
		return
	var t := clampf(float(entry.elapsed) / maxf(float(entry.duration), 0.001), 0.0, 1.0)
	var rect: Rect2 = entry.get("rect", Rect2())
	if rect.size.x <= 0.0:
		return
	var alpha := smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.88, 1.0, t))
	if alpha <= 0.001:
		return
	var frames := int(entry.get("frames", 64))
	var frame := clampi(int(t * frames), 0, frames - 1)
	var region := ComboEffectModel.frame_region_for(ComboEffectModel.EFFECT_ROCKET, frame)
	var lift := Vector2.UP * sin(PI * t) * 5.0
	# 轻微的淡粉光晕，与牌桌背景融合。
	draw_circle(rect.get_center() + lift, rect.size.x * 0.36, Color(1.0, 0.76, 0.88, 0.10 * alpha))
	draw_texture_rect_region(texture, Rect2(rect.position + lift, rect.size), region, Color(1, 1, 1, alpha))
