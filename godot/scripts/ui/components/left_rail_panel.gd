extends HBoxContainer
## 左侧栏子场景根脚本：默认收起，管理记牌器与测试配置，并把测试配置变更交给父场景。

signal expanded_changed(expanded: bool)
signal test_config_submitted(config: Dictionary)

const TableCounterPanel = preload("res://scripts/ui/components/counter_panel.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")
const TableTestConfigView = preload("res://scripts/ui/table_test_config_view.gd")

@onready var _left_rail_wrapper: HBoxContainer = self
@onready var _left_rail: VBoxContainer = %LeftRail
@onready var _left_rail_body: VBoxContainer = %LeftBody
@onready var _left_rail_title: Label = %LeftRailTitle
@onready var _left_rail_collapse: Button = %LeftRailCollapseButton
@onready var _counter_panel: TableCounterPanel = %CounterPanel
@onready var _test_panel: PanelContainer = %TestPanel
@onready var _test_box: VBoxContainer = %TestBox

var _expanded := false
var _test_built := false
var _test_controls: Dictionary = {}


func _ready() -> void:
	_left_rail_collapse.pressed.connect(func() -> void: set_expanded(not _expanded))
	set_expanded(false)


func set_expanded(expanded: bool) -> void:
	_expanded = expanded
	TableRailView.set_left_expanded(
		_left_rail_wrapper,
		_left_rail_body,
		_left_rail_title,
		_left_rail_collapse,
		expanded
	)
	expanded_changed.emit(expanded)


func is_expanded() -> bool:
	return _expanded


func render_counter(played_counts, decks: int, hand: Array) -> void:
	if _counter_panel != null:
		_counter_panel.render_counts(played_counts, decks, hand)


func render_test_panel(state: Dictionary) -> void:
	var editable := bool(state.get("canEditTestConfig", false))
	_test_panel.visible = editable
	if not editable or _test_built:
		return
	_test_built = true
	TableTestConfigView.render(
		_test_panel,
		_test_box,
		state,
		_test_controls,
		func() -> void:
			test_config_submitted.emit(TableTestConfigView.payload(_test_controls))
	)


func invalidate_test_panel() -> void:
	_test_built = false


func get_counter_panel() -> TableCounterPanel:
	return _counter_panel


func get_test_panel() -> PanelContainer:
	return _test_panel


func get_test_box() -> VBoxContainer:
	return _test_box


func get_left_rail() -> VBoxContainer:
	return _left_rail


func get_left_rail_body() -> VBoxContainer:
	return _left_rail_body


func get_left_rail_title() -> Label:
	return _left_rail_title


func get_collapse_button() -> Button:
	return _left_rail_collapse


func get_left_rail_wrapper() -> HBoxContainer:
	return _left_rail_wrapper
