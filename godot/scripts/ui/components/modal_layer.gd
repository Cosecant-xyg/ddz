extends Control
## 弹窗壳子场景：统一遮罩、居中面板、标题栏、关闭按钮和滚动内容区。
## 固定结构来自 modal_layer.tscn，调用方只负责标题、模式和动态内容。


const UiMotion = preload("res://scripts/ui/ui_motion.gd")

@onready var _dim: ColorRect = %Dim
@onready var _panel: PanelContainer = %Panel
@onready var _title: Label = %Title
@onready var _close_button: Button = %CloseButton
@onready var _body: VBoxContainer = %Body
@onready var _scroll: ScrollContainer = %Scroll
@onready var _layout: VBoxContainer = _scroll.get_parent()

var _mode := ""
var _reveal: Tween
var _previous_focus: Control
var _requested_size := Vector2(760, 560)
const DEFAULT_PANEL_SIZE := Vector2(760, 560)


func _ready() -> void:
	_dim.gui_input.connect(_on_dim_input)
	_close_button.pressed.connect(close)
	resized.connect(_fit_panel)
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()


func open(title_text: String, mode: String = "") -> VBoxContainer:
	var opening := not visible
	if opening:
		_previous_focus = get_viewport().gui_get_focus_owner()
	_mode = mode
	_requested_size = DEFAULT_PANEL_SIZE
	_fit_panel()
	_title.text = title_text
	clear_body()
	# 设置页签各自滚动。共享弹窗的滚动容器只用于规则等单页内容。
	var use_outer_scroll := mode != "settings"
	var body_parent: Control = _scroll if use_outer_scroll else _layout
	if _body.get_parent() != body_parent:
		_body.reparent(body_parent, false)
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL if not use_outer_scroll else Control.SIZE_FILL
	_scroll.visible = use_outer_scroll
	visible = true
	if opening:
		_reveal = UiMotion.reveal(self, _reveal)
	%Scroll.set_deferred("scroll_vertical", 0)
	_close_button.grab_focus()
	return _body


func _fit_panel() -> void:
	var available := (size - Vector2(36, 36)).max(Vector2.ZERO)
	_panel.custom_minimum_size = _requested_size.min(available)


func close() -> void:
	visible = false
	_mode = ""
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	_previous_focus = null


func is_open() -> bool:
	return visible


func get_mode() -> String:
	return _mode


func get_layer() -> Control:
	return self


func get_panel() -> PanelContainer:
	return _panel


func get_title_label() -> Label:
	return _title


func get_body() -> VBoxContainer:
	return _body


func get_close_button() -> Button:
	return _close_button


func clear_body() -> void:
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()


func show_rules(room_state: Dictionary) -> void:
	open("规则说明", "rules")
	var rules := preload("res://scenes/components/table/rules_modal.tscn").instantiate()
	_body.add_child(rules)
	rules.render(room_state)


func show_scoreboard(
		archives: Array,
		room_players: Array,
		favorite_handler: Callable = Callable(),
		replay_handler: Callable = Callable()
) -> void:
	open("计分榜", "scoreboard")
	var board := preload("res://scenes/components/table/scoreboard_modal.tscn").instantiate()
	_body.add_child(board)
	board.render(archives, room_players, favorite_handler, replay_handler)


func show_scoreboard_loading() -> void:
	open("计分榜", "scoreboard")
	var board := preload("res://scenes/components/table/scoreboard_modal.tscn").instantiate()
	_body.add_child(board)
	board.render_loading()


func show_bot_name(player: Dictionary, send_action: Callable) -> void:
	open("修改 AI 名字", "renameBot")
	_requested_size = Vector2(426, 246)
	_fit_panel()
	var form := preload("res://scenes/components/table/bot_name_modal.tscn").instantiate()
	_body.add_child(form)
	form.cancelled.connect(close)
	form.submitted.connect(send_action)
	form.render(player)


func sync_bot_name(state: Dictionary) -> void:
	if _mode != "renameBot":
		return
	var form = _body.get_child(0)
	if state.get("isHost", false):
		for player in state.get("players", []):
			if player.get("isBot", false) and player.id == form.target_id:
				return
	close()


func bot_name_result(data: Dictionary, message: String = "") -> void:
	if _mode != "renameBot":
		return
	var form = _body.get_child(0)
	if message != "":
		form.show_error(message)
	elif data.get("targetId") == form.target_id:
		close()


func show_settings(
	volume_percent: int,
	effects_percent: int,
	latency_ms: int = -1,
	room_state: Dictionary = {},
	auto_hint_enabled: bool = false,
	music_percent: int = -1
) -> Control:
	open("设置", "settings")
	_requested_size = Vector2(650, 510)
	_fit_panel()
	var settings := preload("res://scenes/components/table/settings_modal.tscn").instantiate()
	_body.add_child(settings)
	settings.render(volume_percent, effects_percent, latency_ms, room_state, auto_hint_enabled, music_percent)
	return settings


func set_settings_latency(ms: int) -> void:
	var settings = get_settings_component()
	if settings != null and settings.has_method("set_latency"):
		settings.set_latency(ms)


func render_settings_test_config(room_state: Dictionary) -> void:
	var settings = get_settings_component()
	if settings != null and settings.has_method("render_test_config"):
		settings.render_test_config(room_state)


func invalidate_settings_test_config() -> void:
	var settings = get_settings_component()
	if settings != null and settings.has_method("invalidate_test_panel"):
		settings.invalidate_test_panel()


func get_settings_component():
	if _mode != "settings" or _body.get_child_count() == 0:
		return null
	return _body.get_child(0)
