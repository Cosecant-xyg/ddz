extends Control
## 牌桌头像模块：所有玩家使用方形头像；魔女皮肤（当前默认房主）显示 Demon Princess 贴图。
## 组件只负责绘制和贴图缓存，播放状态由 TableBoard 的 AvatarAnimation 统一管理。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const AccountAvatar = preload("res://scripts/house/account_avatar.gd")
const AvatarAnimation = preload("res://scripts/ui/avatar_animation.gd")
const ComboEffectModel = preload("res://scripts/ui/combo_effect_model.gd")

var _player: Dictionary = {}
var _display_size := 30.0
var _accent := UiTheme.TABLE_ACCENT
var _is_witch := false
var _hero_textures: Dictionary = {}
var _account_texture: Texture2D = null
var _animation_clip := "idle"
var _animation_frame := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	resized.connect(queue_redraw)


func configure(player: Dictionary, display_size: float) -> void:
	_player = player.duplicate(true)
	_account_texture = AccountAvatar.texture(str(player.get("avatar", "")))
	_display_size = maxf(12.0, display_size)
	_is_witch = ComboEffectModel.is_demon_princess(_player)
	name = "AvatarView"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(_display_size, _display_size)
	size = custom_minimum_size
	var identity := str(player.get("id", "")) + str(player.get("name", "")) + str(player.get("seat", 0))
	var palette := [UiTheme.TABLE_ACCENT, Color("#c86b7a"), Color("#a95b73"), Color("#b86575")]
	_accent = palette[posmod(identity.hash(), palette.size())]
	if _is_witch:
		_ensure_texture("idle")
	queue_redraw()


func is_hero_avatar() -> bool:
	return _is_witch


func get_animation_clip() -> String:
	return _animation_clip


func get_animation_frame() -> int:
	return _animation_frame


func apply_animation_state(clip: String, frame: int) -> void:
	if not _is_witch:
		return
	var target_clip := clip if AvatarAnimation.has_clip(clip) else "idle"
	_ensure_texture(target_clip)
	_animation_clip = target_clip
	_animation_frame = frame
	queue_redraw()


func art_assets_changed() -> void:
	queue_redraw()


func _draw() -> void:
	var side := minf(size.x, size.y)
	if side <= 1.0:
		return
	var box := Rect2(Vector2.ZERO, Vector2(side, side))
	if _is_witch and _draw_hero_avatar(side):
		_draw_double_marker(side)
		return
	if _account_texture != null:
		draw_texture_rect(_account_texture, box, false)
		_draw_double_marker(side)
		return
	var avatar_kind := "bot" if bool(_player.get("isLandlord", false)) else "farmer"
	var custom_avatar := ArtAssetStore.get_avatar_texture(avatar_kind)
	if custom_avatar != null:
		draw_texture_rect(custom_avatar, box, false)
	else:
		_draw_default_avatar(side)
	_draw_double_marker(side)


func _draw_hero_avatar(side: float) -> bool:
	var texture: Texture2D = _ensure_texture(_animation_clip)
	if texture == null:
		return false
	var region := AvatarAnimation.frame_region_for(_animation_clip, _animation_frame)
	if region.size.x <= 0.0 or region.size.y <= 0.0:
		return false
	var inset := 2.0
	var available := side - inset * 2.0
	var source_aspect := region.size.x / maxf(region.size.y, 1.0)
	var target_size := Vector2(available, available / source_aspect)
	if target_size.x > available:
		target_size = Vector2(available, available / maxf(source_aspect, 0.001))
	# 动作帧是 256 方形，静态图是 1024 方形；保持比例并居中。
	target_size = Vector2(available, available)
	var target := Rect2(Vector2(inset, inset), target_size)
	draw_texture_rect_region(texture, target, region)
	return true


func _ensure_texture(clip: String) -> Texture2D:
	if not _is_witch:
		return null
	var normalized := clip if AvatarAnimation.has_clip(clip) else "idle"
	if _hero_textures.has(normalized):
		var cached = _hero_textures[normalized]
		return cached as Texture2D
	var path := AvatarAnimation.texture_path_for(normalized)
	var texture: Texture2D = null
	if not path.is_empty() and ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is Texture2D:
			texture = loaded
	if texture == null and normalized != "idle":
		texture = _ensure_texture("idle")
	_hero_textures[normalized] = texture
	return texture


func _draw_default_avatar(side: float) -> void:
	var cx := side * 0.5
	var line_width := maxf(1.25, side * 0.055)
	var person_color := Color(_accent, 0.92)
	var head_radius := side * 0.135
	var head_center := Vector2(cx, side * 0.34)
	draw_arc(head_center, head_radius, 0.0, TAU, 20, person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.48), Vector2(cx, side * 0.70), person_color, line_width, true)
	draw_line(Vector2(side * 0.28, side * 0.55), Vector2(side * 0.72, side * 0.55), person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.70), Vector2(side * 0.34, side * 0.86), person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.70), Vector2(side * 0.66, side * 0.86), person_color, line_width, true)


func _draw_double_marker(side: float) -> void:
	if bool(_player.get("isDoubleCard", false)):
		draw_circle(Vector2(side * 0.80, side * 0.82), side * 0.10, UiTheme.LANDLORD)
