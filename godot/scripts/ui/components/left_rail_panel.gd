extends PanelContainer
## 左侧栏子场景根脚本：默认收起，覆盖在牌桌左侧，只管理记牌器。

signal expanded_changed(expanded: bool)

const UiMotion = preload("res://scripts/ui/ui_motion.gd")

const TableCounterPanel = preload("res://scripts/ui/components/counter_panel.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")

@onready var _left_rail_wrapper: PanelContainer = self
@onready var _left_rail: VBoxContainer = %LeftRail
@onready var _left_rail_body: VBoxContainer = %LeftBody
@onready var _left_rail_title: Label = %LeftRailTitle
@onready var _left_rail_collapse: Button = %LeftRailCollapseButton
@onready var _counter_panel: TableCounterPanel = %CounterPanel

var _expanded := false
var _reveal: Tween


func _ready() -> void:
	_left_rail_collapse.pressed.connect(func() -> void: set_expanded(not _expanded))
	set_expanded(false)


func set_expanded(expanded: bool) -> void:
	var opening := expanded and not _expanded
	_expanded = expanded
	TableRailView.set_left_expanded(
		_left_rail_wrapper,
		_left_rail_body,
		_left_rail_title,
		_left_rail_collapse,
		expanded
	)
	if opening:
		_reveal = UiMotion.reveal(_left_rail_body, _reveal)
	expanded_changed.emit(expanded)


func is_expanded() -> bool:
	return _expanded


func render_counter(played_counts, decks: int, hand: Array) -> void:
	if _counter_panel != null:
		_counter_panel.render_counts(played_counts, decks, hand)


func get_counter_panel() -> TableCounterPanel:
	return _counter_panel


func get_left_rail() -> VBoxContainer:
	return _left_rail


func get_left_rail_body() -> VBoxContainer:
	return _left_rail_body


func get_left_rail_title() -> Label:
	return _left_rail_title


func get_collapse_button() -> Button:
	return _left_rail_collapse


func get_left_rail_wrapper() -> PanelContainer:
	return _left_rail_wrapper
