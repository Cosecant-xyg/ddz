extends Control
## 实时观战栏：放在手牌上方的原操作按钮区，显示当前观看席位并提供视角切换与退出按钮。
## 回放由回放控制条处理，本组件不接管回放。

signal view_seat_requested(seat: int)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

var _title: Label = null
var _seats_row: HBoxContainer = null
var _leave_button: Button = null
var _seat_buttons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layout := CenterContainer.new()
	layout.name = "SpectatorBarLayout"
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(layout)
	var panel := UiTheme.make_panel()
	panel.theme_type_variation = &"TableHeaderPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	layout.add_child(panel)
	layout.resized.connect(func() -> void:
		if layout.get_child_count() == 0:
			return
		var resized_panel := layout.get_child(0) as PanelContainer
		if resized_panel != null and resized_panel.size.x > layout.size.x:
			resized_panel.size.x = maxf(0.0, layout.size.x)
	)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	_title = UiTheme.make_label("正在观战", 14, UiTheme.TABLE_TEXT)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_title)
	_seats_row = HBoxContainer.new()
	_seats_row.add_theme_constant_override("separation", 6)
	row.add_child(_seats_row)
	_leave_button = UiTheme.make_table_button("退出观战", "soft")
	_leave_button.focus_mode = Control.FOCUS_NONE
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())
	row.add_child(_leave_button)
	visible = false


func render_state(state: Dictionary) -> void:
	var live_spectator := bool(state.get("isSpectator", false)) \
		and not bool(state.get("isReplay", false))
	visible = live_spectator
	if not live_spectator:
		_clear_seat_buttons()
		return
	var current_seat := int(state.get("spectatorViewSeat", state.get("viewerSeat", -1)))
	var current_name := "未选择"
	_clear_seat_buttons()
	for player in state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
			continue
		var seat := int(player.get("seat", -1))
		if seat < 0:
			continue
		var player_name := str(player.get("name", "座位 %d" % (seat + 1)))
		if seat == current_seat:
			current_name = player_name
		var button := UiTheme.make_table_button(player_name, "primary" if seat == current_seat else "outline")
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = "切换到 %s 的视角" % player_name
		button.pressed.connect(_on_seat_pressed.bind(seat))
		_seats_row.add_child(button)
		_seat_buttons[seat] = button
	_title.text = "正在观看：%s" % current_name


func get_seat_buttons() -> Dictionary:
	return _seat_buttons


func get_leave_button() -> Button:
	return _leave_button


func is_shown() -> bool:
	return visible


func _on_seat_pressed(seat: int) -> void:
	view_seat_requested.emit(seat)


func _clear_seat_buttons() -> void:
	for child in _seats_row.get_children():
		_seats_row.remove_child(child)
		child.queue_free()
	_seat_buttons.clear()