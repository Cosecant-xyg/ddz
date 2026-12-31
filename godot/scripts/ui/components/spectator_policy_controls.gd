extends Control
## 观战策略与等待阶段离座入口：房主配置策略，非房主玩家可离座观战。

signal policy_selected(policy: String)
signal leave_seat_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const POLICY_LABELS := {
	"open": "允许申请",
	"host_only": "仅房主批准",
	"disabled": "禁止观战",
}
const POLICY_ORDER: Array = ["open", "host_only", "disabled"]

var _center: CenterContainer = null
var _panel: PanelContainer = null
var _title: Label = null
var _policy_row: HBoxContainer = null
var _leave_button: Button = null
var _policy_buttons: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center = CenterContainer.new()
	_center.name = "SpectatorPolicyCenter"
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.anchor_right = 1.0
	_center.offset_top = 10.0
	_center.offset_bottom = 62.0
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_center)
	_panel = UiTheme.make_panel()
	_panel.theme_type_variation = &"TableInfoPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_center.add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_panel.add_child(row)
	_title = UiTheme.make_label("观战权限", 13, UiTheme.TABLE_TEXT)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_title)
	_policy_row = HBoxContainer.new()
	_policy_row.add_theme_constant_override("separation", 6)
	row.add_child(_policy_row)
	_leave_button = UiTheme.make_table_button("离座观战", "soft")
	_leave_button.focus_mode = Control.FOCUS_NONE
	_leave_button.tooltip_text = "离开座位并以观战身份留在房间"
	_leave_button.pressed.connect(func() -> void: leave_seat_requested.emit())
	row.add_child(_leave_button)
	visible = false


func render_state(state: Dictionary) -> void:
	var can_policy := bool(state.get("canSetSpectatorPolicy", false))
	var can_leave := bool(state.get("canLeaveSeatToSpectate", false))
	visible = can_policy or can_leave
	if not visible:
		_clear_policy_buttons()
		return
	_title.visible = true
	_leave_button.visible = false
	_policy_row.visible = can_policy
	_clear_policy_buttons()
	if can_policy:
		_title.text = "观战权限"
		var current := str(state.get("spectatorPolicy", "host_only"))
		for policy in POLICY_ORDER:
			var button := UiTheme.make_table_button(
				str(POLICY_LABELS.get(policy, policy)),
				"primary" if policy == current else "outline"
			)
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_on_policy_pressed.bind(str(policy)))
			_policy_row.add_child(button)
			_policy_buttons[str(policy)] = button
	elif can_leave:
		_title.text = "当前为玩家"
		_leave_button.visible = true


func get_policy_buttons() -> Dictionary:
	return _policy_buttons


func get_leave_button() -> Button:
	return _leave_button


func is_shown() -> bool:
	return visible


func _on_policy_pressed(policy: String) -> void:
	policy_selected.emit(policy)


func _clear_policy_buttons() -> void:
	for child in _policy_row.get_children():
		_policy_row.remove_child(child)
		child.queue_free()
	_policy_buttons.clear()