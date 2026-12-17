extends PanelContainer
## 顶部栏子场景根脚本：渲染房间、模式、阶段与对局概览，只发出界面意图信号。

signal rules_requested
signal scoreboard_requested
signal export_requested
signal settings_requested
signal leave_requested

const TableStatusView = preload("res://scripts/ui/table_status_view.gd")

@onready var _room_label: Label = %RoomLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _latency_label: Label = %LatencyLabel
@onready var _status_lines: Array = [%StatusLine1, %StatusLine2, %StatusLine3]
@onready var _rules_button: Button = %RulesButton
@onready var _scoreboard_button: Button = %ScoreboardButton
@onready var _export_button: Button = %ExportButton
@onready var _settings_button: Button = %SettingsButton
@onready var _leave_button: Button = %LeaveButton


func _ready() -> void:
	_rules_button.pressed.connect(func() -> void: rules_requested.emit())
	_scoreboard_button.pressed.connect(func() -> void: scoreboard_requested.emit())
	_export_button.pressed.connect(func() -> void: export_requested.emit())
	_settings_button.pressed.connect(func() -> void: settings_requested.emit())
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())


func render_state(state: Dictionary, seat_name: Callable, format_score: Callable) -> void:
	TableStatusView.render_topbar(_room_label, _mode_label, _phase_label, state)
	TableStatusView.render_overview(_status_lines, state, seat_name, format_score)


func set_latency(ms: int) -> void:
	_latency_label.text = "延迟 %d ms" % ms if ms >= 0 else "延迟 --"


func set_export_enabled(enabled: bool) -> void:
	_export_button.disabled = not enabled


func get_status_lines() -> Array:
	return _status_lines


func get_rules_button() -> Button:
	return _rules_button


func get_scoreboard_button() -> Button:
	return _scoreboard_button


func get_export_button() -> Button:
	return _export_button


func get_settings_button() -> Button:
	return _settings_button


func get_leave_button() -> Button:
	return _leave_button
