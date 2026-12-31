extends PanelContainer
## 顶栏子场景根脚本：渲染房间身份、模式入口、阶段和单行关键状态。

signal rules_requested
signal settings_requested
signal leave_requested

const TableStatusView = preload("res://scripts/ui/table_status_view.gd")

@onready var _room_label: Label = %RoomLabel
@onready var _mode_button: Button = %ModeButton
@onready var _phase_label: Label = %PhaseLabel
@onready var _status_lines: Array = [%StatusLine1]
@onready var _resource_bar = %TableResourceBar
@onready var _settings_button: Button = %SettingsButton
@onready var _leave_button: Button = %LeaveButton


func _ready() -> void:
	_resource_bar.set_compact(true)
	_mode_button.pressed.connect(func() -> void: rules_requested.emit())
	_settings_button.pressed.connect(func() -> void: settings_requested.emit())
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())


func render_state(state: Dictionary, seat_name: Callable, format_score: Callable) -> void:
	_leave_button.text = "退出牌谱" if state.get("isReplay", false) else "退出房间"
	TableStatusView.render_topbar(_room_label, _mode_button, _phase_label, state)
	TableStatusView.render_overview(_status_lines, state, seat_name, format_score)


func render_resources(resources: Dictionary) -> void:
	_resource_bar.render(resources)


func get_resource_bar():
	return _resource_bar


func get_status_lines() -> Array:
	return _status_lines


func get_mode_button() -> Button:
	return _mode_button


func get_rules_button() -> Button:
	# 模式入口即规则入口，保留旧 getter 供测试和旧调用兼容。
	return _mode_button


func get_settings_button() -> Button:
	return _settings_button


func get_leave_button() -> Button:
	return _leave_button
