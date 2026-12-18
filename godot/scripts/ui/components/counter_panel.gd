extends PanelContainer
## 记牌器面板：管理自己的展开状态，并把点数计数渲染交给 TableCounterView。

const TableCounterView = preload("res://scripts/ui/table_counter_view.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")

@onready var _counter_grid: GridContainer = %CounterGrid
@onready var _counter_sub: Label = %CounterSub
@onready var _counter_toggle: Button = %CounterToggleButton


func _ready() -> void:
	_counter_toggle.pressed.connect(_toggle_expanded)
	_apply_expanded(true)


func render_counts(played_counts, decks: int, hand: Array) -> void:
	TableCounterView.render(_counter_grid, played_counts, decks, hand)


func set_expanded(expanded: bool) -> void:
	_apply_expanded(expanded)


func is_expanded() -> bool:
	return _counter_grid.visible


func _toggle_expanded() -> void:
	_apply_expanded(not _counter_grid.visible)


func _apply_expanded(expanded: bool) -> void:
	TableRailView.set_counter_expanded(
		_counter_grid,
		_counter_sub,
		_counter_toggle,
		expanded
	)
