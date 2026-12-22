extends Control
## 单张扑克牌：自绘白底 + 点数/花色，可点击切换选中。

signal clicked(card_id: String)
signal interaction_requested(card_id: String, button: int, shift: bool)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")

const CARD_SIZE := Vector2(48, 72)
const JOKER_TEXTURES := {
	"SJ": preload("res://art/small king.png"),
	"BJ": preload("res://art/king.png"),
}
# 原图为 1024×1024 方图；居中裁成 2:3，避免塞进卡牌后被横向压扁。
const JOKER_SOURCE_RECT := Rect2(240.0, 35.0, 570.0, 855.0)
const SUIT_SYMBOL := { "S": "♠", "H": "♥", "C": "♣", "D": "♦" }
const SUIT_COLOR := {
	"S": Color("#262a2f"),
	"C": Color("#262a2f"),
	"H": Color("#c0392b"),
	"D": Color("#c0392b"),
	"SJ": Color("#262a2f"),
	"BJ": Color("#c0392b"),
}

var card: Dictionary = {}
var selected := false
var selectable := true
var view_size: Vector2 = CARD_SIZE
var selection_count := 0


func configure(p_card: Dictionary, p_selectable: bool, p_size: Vector2 = CARD_SIZE) -> void:
	card = p_card
	selectable = p_selectable
	view_size = p_size
	tooltip_text = "牌背" if is_hidden() else str(card.get("display", card.get("label", "")))


func is_hidden() -> bool:
	return bool(card.get("hidden", false))


func card_id() -> String:
	return str(card.get("id", ""))


func selection_ids() -> Array:
	var ids: Variant = card.get("group_ids", [])
	return ids if ids is Array and not ids.is_empty() else [card_id()]


func set_selected(value: bool) -> void:
	if selected == value:
		return
	selected = value
	queue_redraw()


func set_selection_count(value: int) -> void:
	if selection_count == value:
		return
	selection_count = value
	queue_redraw()


func _ready() -> void:
	custom_minimum_size = view_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if selectable else Control.CURSOR_ARROW


func _gui_input(event: InputEvent) -> void:
	if not selectable:
		return
	if event is InputEventMouseButton and event.pressed:
		var shift: bool = event.shift_pressed or (event.get_modifiers_mask() & KEY_MASK_SHIFT) != 0
		if bool(card.get("manual_group", false)):
			interaction_requested.emit(card_id(), event.button_index, shift)
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			selected = not selected
			queue_redraw()
			clicked.emit(card_id())

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, view_size)
	if is_hidden():
		_draw_back(rect)
		return
	var face := UiTheme.panel_style(UiTheme.CARD, UiTheme.CARD_LINE, 6)
	face.content_margin_left = 0.0
	face.content_margin_right = 0.0
	face.content_margin_top = 0.0
	face.content_margin_bottom = 0.0
	draw_style_box(face, rect)
	_draw_face()
	# 图片会覆盖卡面底色，因此边框最后补画，尺寸仍严格等于 view_size。
	var outline := UiTheme.panel_style(Color(0, 0, 0, 0), UiTheme.CARD_LINE, 6)
	draw_style_box(outline, rect)
	if selected:
		var glow := UiTheme.panel_style(Color(0, 0, 0, 0), UiTheme.TABLE_ACCENT, 7, 2)
		draw_style_box(glow, rect.grow(-1.0))


func art_assets_changed() -> void:
	queue_redraw()


func _draw_back(rect: Rect2) -> void:
	var style := UiTheme.panel_style(Color("#8f5560"), Color("#d9a7ad"), 6)
	style.content_margin_left = 0.0
	style.content_margin_right = 0.0
	style.content_margin_top = 0.0
	style.content_margin_bottom = 0.0
	draw_style_box(style, rect)
	var font := get_theme_default_font()
	var scale := view_size.y / CARD_SIZE.y
	draw_string(font, Vector2(16, 42) * scale, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * scale), Color("#fff1f2"))


func _draw_face() -> void:
	var custom_face := ArtAssetStore.get_card_texture(card)
	var suit := str(card.get("suit", ""))
	var original_joker: Texture2D = JOKER_TEXTURES.get(suit)
	if custom_face != null and (original_joker == null or custom_face.resource_path != original_joker.resource_path):
		draw_texture_rect(custom_face, Rect2(Vector2.ZERO, view_size), false)
		return
	var font := get_theme_default_font()
	var scale := view_size.y / CARD_SIZE.y
	var color: Color = SUIT_COLOR.get(suit, Color("#262a2f"))
	if JOKER_TEXTURES.has(suit):
		draw_texture_rect_region(
			JOKER_TEXTURES[suit],
			Rect2(Vector2.ZERO, view_size),
			JOKER_SOURCE_RECT
		)
		return
	var label := str(card.get("label", ""))
	var size := 16 if label.length() > 1 else 20
	draw_string(font, Vector2(6, 22) * scale, label, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size * scale), color)
	draw_string(font, Vector2(11, 54) * scale, str(SUIT_SYMBOL.get(suit, "?")), HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * scale), color)
	if bool(card.get("isLandlordMarker", false)):
		draw_string(font, Vector2(30, 68) * scale, "地", HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * scale), UiTheme.TABLE_ACCENT)
	var count := int(card.get("displayCount", 0))
	if count > 1:
		var badge := UiTheme.panel_style(UiTheme.TABLE_ACCENT, Color.TRANSPARENT, 8)
		badge.content_margin_left = 4.0
		badge.content_margin_right = 4.0
		badge.content_margin_top = 1.0
		badge.content_margin_bottom = 1.0
		draw_style_box(badge, Rect2(Vector2(view_size.x - 29, 3), Vector2(26, 17)))
		var badge_text := "%d/%d" % [selection_count, count] if bool(card.get("manual_group", false)) else "x%d" % count
		draw_string(font, Vector2(view_size.x - 26, 16) * scale, badge_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, int(10 * scale), UiTheme._table_ink(UiTheme.TABLE_ACCENT))
