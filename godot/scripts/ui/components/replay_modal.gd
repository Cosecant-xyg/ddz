extends HBoxContainer
## 牌谱控制条。牌桌本体由 TableScreen 统一渲染，这里只负责推进牌谱状态。

signal close_requested
signal step_changed(step: int)
signal viewer_changed(seat: int)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ReplayIconButton = preload("res://scripts/ui/components/replay_icon_button.gd")

var _archive: Dictionary = {}
var _events: Array = []
var _round_boundaries: Array[int] = [0]
var _step := 0
var _selected_seat := -1
var _progress_label: Label
var _auto_timer: Timer
var _auto_button: Button

func render_controls(archive: Dictionary) -> void:
	_archive = archive.duplicate(true)
	_events = _archive.get("events", [])
	_round_boundaries.assign(_archive.get("trickBoundaries", [0]))
	_step = 0
	_selected_seat = _first_seat(_archive.get("players", []))
	_build_view()
	_emit_state()

func render(archive: Dictionary) -> void:
	render_controls(archive)

func _build_view() -> void:
	for child in get_children():
		child.queue_free()
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var perspective := OptionButton.new()
	perspective.name = "ReplayPerspective"
	perspective.theme_type_variation = &"TableOptionButton"
	perspective.custom_minimum_size = Vector2(190, 40)
	for player in _archive.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		perspective.add_item(str(player.get("name", "玩家")))
		perspective.set_item_metadata(perspective.item_count - 1, int(player.get("seat", -1)))
	if perspective.item_count > 0:
		perspective.select(0)
		perspective.item_selected.connect(func(index: int) -> void:
			_selected_seat = int(perspective.get_item_metadata(index))
			viewer_changed.emit(_selected_seat)
		)
	add_child(perspective)

	_add_control_button("previous_round", "上一圈", _previous_round)
	_add_control_button("previous_step", "上一步", _previous_step)
	_auto_button = _add_control_button("play", "自动播放", _toggle_auto)
	_add_control_button("next_step", "下一步", _next_step)
	_add_control_button("next_round", "下一圈", _next_round)

	_progress_label = UiTheme.make_label("", 13, UiTheme.TABLE_MUTED)
	_progress_label.custom_minimum_size = Vector2(92, 0)
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_progress_label)
	_add_control_button("close", "关闭牌谱", func() -> void: close_requested.emit())

	_auto_timer = Timer.new()
	_auto_timer.wait_time = 0.8
	_auto_timer.one_shot = false
	_auto_timer.timeout.connect(_on_auto_tick)
	add_child(_auto_timer)

func _add_control_button(icon: String, hint: String, callback: Callable) -> Button:
	var button := ReplayIconButton.new()
	button.theme = UiTheme.make_theme()
	button.configure(icon, hint)
	button.theme_type_variation = &"TableSoftButton"
	button.custom_minimum_size = Vector2(46, 42)
	button.pressed.connect(callback)
	add_child(button)
	return button

func select_seat(seat: int) -> void:
	var perspective := get_node("ReplayPerspective") as OptionButton
	for index in perspective.item_count:
		if int(perspective.get_item_metadata(index)) == seat:
			perspective.select(index)
			_selected_seat = seat
			return


func _previous_step() -> void:
	_step = maxi(0, _step - 1)
	_emit_state()

func _next_step() -> void:
	_step = mini(_events.size(), _step + 1)
	_emit_state()
	if _step >= _events.size():
		_stop_auto()

func _previous_round() -> void:
	for index in range(_round_boundaries.size() - 1, -1, -1):
		if _round_boundaries[index] < _step:
			_step = _round_boundaries[index]
			break
	_emit_state()

func _next_round() -> void:
	var target := _events.size()
	for boundary in _round_boundaries:
		if int(boundary) > _step:
			target = int(boundary)
			break
	_step = target
	_emit_state()

func _toggle_auto() -> void:
	if _auto_timer.is_stopped():
		if _step >= _events.size():
			_step = 0
		_auto_timer.start()
		_auto_button.configure("pause", "暂停自动播放")
		_auto_button.tooltip_text = "暂停自动播放"
	else:
		_stop_auto()

func _stop_auto() -> void:
	_auto_timer.stop()
	if is_instance_valid(_auto_button):
		_auto_button.configure("play", "自动播放")

func _on_auto_tick() -> void:
	if _step >= _events.size():
		_stop_auto()
		return
	_step += 1
	_emit_state()

func _emit_state() -> void:
	if is_instance_valid(_progress_label):
		_progress_label.text = "%d / %d" % [_step, _events.size()]
	step_changed.emit(_step)

func _first_seat(players: Array) -> int:
	for player in players:
		if typeof(player) == TYPE_DICTIONARY:
			return int(player.get("seat", -1))
	return -1
