extends Control
## 席位右键送礼面板：轻量浮层，按席位位置就近展开并限制在屏幕范围内。
## 只负责展示礼物目录与发出选择信号，不直接发送网络动作。

signal gift_selected(target_seat: int, item_id: String)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableNumberFormat = preload("res://scripts/ui/table_number_format.gd")

const PANEL_WIDTH := 236.0
const MARGIN := 8.0
const GAP := 8.0

@onready var _panel: PanelContainer = %Panel
@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _items_grid: GridContainer = %ItemsGrid

var _target_seat := -1
var _target_name := ""
var _items: Array = []


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_close_button.pressed.connect(hide_popup)
	_panel.gui_input.connect(_on_panel_input)
	gui_input.connect(_on_root_input)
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


func show_for(target_seat: int, target_name: String, items: Array, anchor_global: Vector2) -> void:
	_target_seat = target_seat
	_target_name = target_name
	_items = items
	_render_items(items)
	_title.text = "送给 %s" % target_name
	visible = true
	_panel.reset_size()
	_panel.size = Vector2(PANEL_WIDTH, 0.0)
	_position_near(anchor_global)
	call_deferred("_position_near", anchor_global)
	_close_button.grab_focus.call_deferred()


func hide_popup() -> void:
	visible = false
	_target_seat = -1
	_target_name = ""
	_items.clear()


func is_open() -> bool:
	return visible


func get_target_seat() -> int:
	return _target_seat


func get_panel() -> PanelContainer:
	return _panel


func get_title_label() -> Label:
	return _title


func get_items_grid() -> GridContainer:
	return _items_grid


func get_close_button() -> Button:
	return _close_button


func _render_items(items: Array) -> void:
	for child in _items_grid.get_children():
		_items_grid.remove_child(child)
		child.queue_free()
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = item
		var item_id := str(data.get("id", ""))
		if item_id == "":
			continue
		var button := UiTheme.make_button("")
		button.theme_type_variation = &"GhostButton"
		button.custom_minimum_size = Vector2(100, 26)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 11)
		var name_text := str(data.get("name", "?"))
		var price_text := TableNumberFormat.format_score(data.get("price", 0))
		button.text = "%s · %s分" % [name_text, price_text]
		button.tooltip_text = "赠送 %s（%s 分）" % [name_text, price_text]
		button.pressed.connect(func() -> void: _on_item_pressed(item_id))
		_items_grid.add_child(button)


func _on_item_pressed(item_id: String) -> void:
	var seat := _target_seat
	if seat < 0:
		return
	hide_popup()
	gift_selected.emit(seat, item_id)


func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		get_viewport().set_input_as_handled()


func _on_root_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()
			hide_popup()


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
		if not _panel.get_global_rect().has_point(event.position):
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
