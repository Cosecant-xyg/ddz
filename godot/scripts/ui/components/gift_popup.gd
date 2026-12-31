extends Control
## 席位头像信息与送礼面板：轻量浮层，按头像位置就近展开并限制在屏幕范围内。
## 只负责展示个人信息、礼物目录与发出选择信号，不直接发送网络动作。

signal gift_selected(target_seat: int, item_id: String)
signal avatar_change_requested(target_seat: int)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableNumberFormat = preload("res://scripts/ui/table_number_format.gd")

const PANEL_WIDTH := 236.0
const MARGIN := 8.0
const GAP := 8.0
const ITEM_WIDTH := 62.0
const ITEM_HEIGHT := 26.0

@onready var _panel: PanelContainer = %Panel
@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _profile_panel: PanelContainer = %ProfilePanel
@onready var _profile_rows: GridContainer = %ProfileRows
@onready var _change_avatar_button: Button = %ChangeAvatarButton
@onready var _score_value: Label = %ScoreValue
@onready var _gift_bar: PanelContainer = %GiftBar
@onready var _gift_scroll: ScrollContainer = %GiftScroll
@onready var _items_row: HBoxContainer = %ItemsRow

var _target_seat := -1
var _target_name := ""
var _items: Array = []
var _items_rendered := false
var _can_gift := true
var _can_change_avatar := false
var _disable_reason := ""
var _opened_frame := -1
var _closed_frame := -1


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_close_button.pressed.connect(hide_popup)
	_change_avatar_button.pressed.connect(_on_change_avatar_pressed)
	_panel.gui_input.connect(_on_panel_input)
	var close_style := StyleBoxFlat.new()
	close_style.bg_color = Color(0, 0, 0, 0)
	close_style.border_color = Color(0, 0, 0, 0)
	close_style.set_border_width_all(0)
	close_style.content_margin_left = 5.0
	close_style.content_margin_right = 5.0
	close_style.content_margin_top = 0.0
	close_style.content_margin_bottom = 0.0
	_close_button.add_theme_stylebox_override("normal", close_style.duplicate())
	_close_button.add_theme_stylebox_override("hover", close_style.duplicate())
	_close_button.add_theme_stylebox_override("pressed", close_style.duplicate())
	_close_button.add_theme_stylebox_override("focus", close_style.duplicate())
	_install_scrollbar_style()


func show_for(
	target_seat: int,
	target_name: String,
	items: Array,
	anchor_global: Vector2,
	target_player: Dictionary = {},
	can_gift: bool = true,
	can_change_avatar: bool = false,
	disable_reason: String = ""
) -> void:
	_target_seat = target_seat
	_target_name = target_name
	_can_gift = can_gift
	_can_change_avatar = can_change_avatar
	_disable_reason = disable_reason
	_change_avatar_button.visible = can_change_avatar
	_title.text = "%s 的个人信息" % target_name
	_score_value.text = TableNumberFormat.format_score(target_player.get("score", 0))
	if not _items_rendered or _items != items:
		_items = items.duplicate(true)
		_render_items(_items)
	else:
		_refresh_items_state()
	_gift_bar.visible = not _items.is_empty()
	_opened_frame = Engine.get_process_frames()
	visible = true
	_panel.reset_size()
	_panel.size = Vector2(PANEL_WIDTH, 0.0)
	_position_near(anchor_global)
	call_deferred("_position_near", anchor_global)


func hide_popup() -> void:
	visible = false
	_target_seat = -1
	_target_name = ""
	_closed_frame = Engine.get_process_frames()


func was_closed_this_frame() -> bool:
	return _closed_frame == Engine.get_process_frames()


func is_open() -> bool:
	return visible


func get_target_seat() -> int:
	return _target_seat


func get_panel() -> PanelContainer:
	return _panel


func get_title_label() -> Label:
	return _title


func get_items_grid() -> Control:
	return _items_row


func get_profile_panel() -> PanelContainer:
	return _profile_panel


func get_profile_rows() -> GridContainer:
	return _profile_rows


func get_score_label() -> Label:
	return _score_value


func get_gift_bar() -> PanelContainer:
	return _gift_bar


func get_gift_scroll() -> ScrollContainer:
	return _gift_scroll


func get_close_button() -> Button:
	return _close_button


func get_change_avatar_button() -> Button:
	return _change_avatar_button


func _render_items(items: Array) -> void:
	for child in _items_row.get_children():
		_items_row.remove_child(child)
		child.queue_free()
	_items_rendered = true
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = item
		var item_id := str(data.get("id", ""))
		if item_id == "":
			continue
		var button := UiTheme.make_table_button("", "soft")
		button.custom_minimum_size = Vector2(ITEM_WIDTH, ITEM_HEIGHT)
		button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 10)
		var name_text := str(data.get("name", "?"))
		var price_text := TableNumberFormat.format_score(data.get("price", 0))
		button.text = "%s · %s分" % [name_text, price_text]
		button.tooltip_text = "赠送 %s（%s 分）" % [name_text, price_text]
		button.set_meta("gift_tooltip", button.tooltip_text)
		button.pressed.connect(func() -> void: _on_item_pressed(item_id))
		_items_row.add_child(button)
	_gift_bar.visible = not _items.is_empty()
	_refresh_items_state()


func _refresh_items_state() -> void:
	for child in _items_row.get_children():
		var button := child as Button
		if button == null:
			continue
		button.tooltip_text = str(button.get_meta("gift_tooltip", button.tooltip_text))
		button.disabled = not _can_gift
		if not _can_gift:
			button.tooltip_text = _disable_reason if not _disable_reason.is_empty() else "不能给自己送礼"


func _install_scrollbar_style() -> void:
	var scroll_style := StyleBoxFlat.new()
	scroll_style.bg_color = Color(0, 0, 0, 0)
	scroll_style.border_color = Color(0, 0, 0, 0)
	scroll_style.set_border_width_all(0)
	scroll_style.content_margin_top = 2.0
	scroll_style.content_margin_bottom = 2.0
	var grabber_style := StyleBoxFlat.new()
	grabber_style.bg_color = Color(UiTheme.TABLE_ACCENT, 0.42)
	grabber_style.set_corner_radius_all(4)
	grabber_style.content_margin_top = 2.0
	grabber_style.content_margin_bottom = 2.0
	var grabber_hover := grabber_style.duplicate() as StyleBoxFlat
	grabber_hover.bg_color = Color(UiTheme.TABLE_ACCENT, 0.68)
	var grabber_pressed := grabber_style.duplicate() as StyleBoxFlat
	grabber_pressed.bg_color = UiTheme.TABLE_ACCENT
	var bar := _gift_scroll.get_h_scroll_bar()
	for key in ["scroll", "scroll_focus"]:
		bar.add_theme_stylebox_override(key, scroll_style.duplicate())
	for key in ["grabber", "grabber_highlight"]:
		bar.add_theme_stylebox_override(key, grabber_style.duplicate())
	bar.add_theme_stylebox_override("grabber_hover", grabber_hover)
	bar.add_theme_stylebox_override("grabber_pressed", grabber_pressed)


func _on_change_avatar_pressed() -> void:
	var seat := _target_seat
	if seat < 0:
		return
	hide_popup()
	avatar_change_requested.emit(seat)


func _on_item_pressed(item_id: String) -> void:
	if not _can_gift:
		return
	var seat := _target_seat
	if seat < 0:
		return
	hide_popup()
	gift_selected.emit(seat, item_id)


func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	# 左键点击面板外时先于底层控件关闭浮层；面板内点击继续交给按钮和滚动条。
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT \
			and Engine.get_process_frames() > _opened_frame \
			and not _panel.get_global_rect().has_point(event.position):
		hide_popup()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			hide_popup()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed \
			and (event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT):
		# 全屏透明捕获层会优先消费面板外点击；这里兜底未命中 Control 的输入。
		if Engine.get_process_frames() > _opened_frame \
				and not _panel.get_global_rect().has_point(event.position):
			hide_popup()


func _position_near(anchor_global: Vector2) -> void:
	if not visible or _panel == null:
		return
	var viewport_size := get_viewport_rect().size
	if viewport_size.x <= 1.0 or viewport_size.y <= 1.0:
		return
	var panel_size := _panel.get_combined_minimum_size()
	panel_size.x = maxf(panel_size.x, PANEL_WIDTH)
	panel_size.y = maxf(panel_size.y, 1.0)
	_panel.size = panel_size
	var x := anchor_global.x + GAP
	if x + panel_size.x > viewport_size.x - MARGIN:
		x = anchor_global.x - panel_size.x - GAP
	x = clampf(x, MARGIN, maxf(MARGIN, viewport_size.x - panel_size.x - MARGIN))
	var y := anchor_global.y - panel_size.y * 0.5
	y = clampf(y, MARGIN, maxf(MARGIN, viewport_size.y - panel_size.y - MARGIN))
	_panel.position = Vector2(x, y)
