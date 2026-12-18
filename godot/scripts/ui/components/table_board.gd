extends VBoxContainer
## 中央圆桌牌区子场景根脚本：管理席位布局、底牌、出牌区、结算、倒计时与轻量动画。

signal action_requested(body: Dictionary)
signal gift_impact(item: String)
signal bot_rename_requested(player: Dictionary)
signal group_claim_requested(group_id: String)
signal combo_choice_requested(key: String)
signal seat_right_clicked(seat: int, anchor: Vector2)

const SeatPanelFactory = preload("res://scripts/ui/seat_panel_factory.gd")
const TableBoardFx = preload("res://scripts/ui/table_board_fx.gd")
const TableBoardInteraction = preload("res://scripts/ui/table_board_interaction.gd")
const TableCountdownController = preload("res://scripts/ui/table_countdown_controller.gd")
const TableRoundView = preload("res://scripts/ui/table_round_view.gd")
const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
const TableOpenHandView = preload("res://scripts/ui/table_open_hand_view.gd")
const TableComboChoiceView = preload("res://scripts/ui/table_combo_choice_view.gd")

@onready var _table_area: Control = %TableArea
@onready var _table_ring: Control = %TableRing
@onready var _seat_layer: Control = %SeatLayer
@onready var _felt_panel: PanelContainer = %FeltPanel
@onready var _bottom_row: HBoxContainer = %BottomRow
@onready var _bottom_box: ScrollContainer = %BottomBox
@onready var _bottom_toggle: Button = %BottomToggleButton
@onready var _played_name: Label = %PlayedName
@onready var _played_row: HBoxContainer = %PlayedRow
@onready var _played_combo: Label = %PlayedCombo
@onready var _turn_timer_panel: PanelContainer = %TurnTimerPanel
@onready var _turn_prompt: Label = %TurnPrompt
@onready var _turn_seconds: Label = %TurnSeconds
@onready var _turn_timer_bar: ProgressBar = %TurnTimerBar
@onready var _group_box: VBoxContainer = %GroupBox
@onready var _settlement_overlay: Control = %SettlementOverlay
@onready var _settlement_panel: PanelContainer = %SettlementPanel
@onready var _settlement_close_button: Button = %SettlementCloseButton
@onready var _settlement_box: VBoxContainer = %SettlementBox
@onready var _combo_box: VBoxContainer = %ComboBox
@onready var _open_hand_popup: PanelContainer = %OpenHandPopup
@onready var _open_hand_title: Label = %OpenHandTitle
@onready var _open_hand_cards: HBoxContainer = %OpenHandCards

var _state: Dictionary = {}
var _bottom_expanded := false
var _countdown_controller := TableCountdownController.new()
var _fx_controller := TableBoardFx.new()
var _interaction := TableBoardInteraction.new()


func _ready() -> void:
	_bottom_toggle.pressed.connect(toggle_bottom_cards)
	_settlement_close_button.pressed.connect(_dismiss_settlement)
	_table_area.resized.connect(_layout_round_seats)
	_table_ring.draw.connect(_draw_table_ring)
	_set_bottom_cards_expanded(false)
	_fx_controller.build_fx_layer(_table_area)
	_fx_controller.gifts.impact.connect(gift_impact.emit)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_fx_controller.gifts.reset())
	_layout_round_seats.call_deferred()


func render_state(
	state: Dictionary,
	seat_name: Callable,
	player_name_by_id: Callable,
	format_score: Callable
) -> void:
	if state.get("roomCode") != _state.get("roomCode") or state.get("round") != _state.get("round"):
		_fx_controller.gifts.reset()
	_state = state
	_hide_open_hand()
	TableRoundView.render(
		_seat_layer,
		_table_area,
		_felt_panel,
		_state,
		_emit_action,
		_show_open_hand,
		_hide_open_hand,
		_emit_seat_right_clicked,
		bot_rename_requested.emit
	)
	_refresh_bottom_and_groups(seat_name)
	_refresh_played(seat_name)
	_refresh_settlement(player_name_by_id, format_score)
	_fx_controller.update_bomb_detection(_state, self)
	_fx_controller.update_deal_animation(_state, self, _table_area, _seat_layer)
	_fx_controller.has_rendered_state = true
	_layout_round_seats.call_deferred()


func refresh_scores(state: Dictionary) -> void:
	_state = state
	for player in state["players"]:
		if not player.get("empty", false):
			var panel := get_seat_panel(int(player["seat"]))
			if panel:
				SeatPanelFactory.update_score(panel, player, int(state["viewerSeat"]))


func play_gift(data: Dictionary) -> void:
	var source := get_seat_panel(int(data.get("fromSeat", -1)))
	var target := get_seat_panel(int(data.get("toSeat", -1)))
	_fx_controller.gifts.launch(data, source, target)


func update_countdowns() -> void:
	_countdown_controller.update_turn(
		_state,
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		_seat_name_from_state
	)


func show_open_hand(seat: int, seat_panel: Control) -> void:
	_show_open_hand(seat, seat_panel)


func hide_open_hand() -> void:
	_hide_open_hand()


func show_combo_choices(combos: Array) -> void:
	TableComboChoiceView.render(_combo_box, combos, _emit_combo_choice)


func clear_combo_choices() -> void:
	TableComboChoiceView.clear(_combo_box)


func toggle_bottom_cards() -> void:
	_set_bottom_cards_expanded(not _bottom_expanded)


func _emit_action(body: Dictionary) -> void:
	action_requested.emit(body)


func _emit_combo_choice(key: String) -> void:
	combo_choice_requested.emit(key)


func _emit_seat_right_clicked(seat: int, anchor: Vector2) -> void:
	seat_right_clicked.emit(seat, anchor)


func _refresh_bottom_and_groups(seat_name: Callable) -> void:
	_bottom_expanded = TableCenterView.render_bottom_cards(
		_bottom_box,
		_bottom_toggle,
		_bottom_row,
		_state.get("bottomCards", []),
		_bottom_expanded
	)
	TableCenterView.render_groups(
		_group_box,
		_state,
		seat_name,
		func(group_id: String) -> void: group_claim_requested.emit(group_id)
	)


func _refresh_played(seat_name: Callable) -> void:
	TableCenterView.render_played(
		_played_name,
		_played_row,
		_played_combo,
		_state,
		seat_name
	)
	_sync_turn_countdown(seat_name)


func _refresh_settlement(player_name_by_id: Callable, format_score: Callable) -> void:
	_interaction.refresh_settlement(
		_state,
		_settlement_overlay,
		_settlement_box,
		player_name_by_id,
		format_score
	)


func _dismiss_settlement() -> void:
	_interaction.dismiss(_state, _settlement_overlay)


func _sync_turn_countdown(seat_name: Callable) -> void:
	_countdown_controller.sync_turn(
		_state,
		_turn_timer_panel,
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		seat_name
	)


func _seat_name_from_state(seat: int) -> String:
	return TableCountdownController.seat_name_from_state(_state, seat)


func _show_open_hand(seat: int, seat_panel: Control) -> void:
	TableOpenHandView.show_for_seat(
		_open_hand_popup,
		_open_hand_title,
		_open_hand_cards,
		_table_area,
		seat_panel,
		seat,
		_state
	)


func _hide_open_hand() -> void:
	TableOpenHandView.hide(_open_hand_popup, _open_hand_cards)


func _layout_round_seats() -> void:
	TableRoundView.layout(_seat_layer, _table_area, _felt_panel, _state)
	_queue_table_ring_redraw()


func _queue_table_ring_redraw() -> void:
	if _table_ring != null:
		_table_ring.queue_redraw()


func _draw_table_ring() -> void:
	TableRoundView.draw(_table_ring, _seat_layer, _table_area, _state)


func _set_bottom_cards_expanded(expanded: bool) -> void:
	_bottom_expanded = expanded
	TableCenterView.set_bottom_expanded(_bottom_box, _bottom_toggle, expanded)


# ---------------------------------------------------------------------------
# 动画兼容接口（实现位于 TableBoardFx）
# ---------------------------------------------------------------------------

static func bomb_signature_of(room_state: Dictionary) -> String:
	return TableBoardFx.bomb_signature_of(room_state)


# ---------------------------------------------------------------------------
# 测试与组合根 getter
# ---------------------------------------------------------------------------

func get_seat_layer() -> Control:
	return _seat_layer


func seat_at_global_point(global_point: Vector2) -> int:
	if _seat_layer == null:
		return -1
	for panel in _seat_layer.get_children():
		var control := panel as Control
		if control != null and control.get_global_rect().has_point(global_point):
			return int(control.get_meta("seat", -1))
	return -1


func get_seat_panel(seat: int) -> Control:
	if _seat_layer == null:
		return null
	for panel in _seat_layer.get_children():
		var control := panel as Control
		if control != null and int(control.get_meta("seat", -1)) == seat:
			return control
	return null


func get_felt_panel() -> PanelContainer:
	return _felt_panel


func get_table_area() -> Control:
	return _table_area


func get_table_ring() -> Control:
	return _table_ring


func get_bottom_toggle() -> Button:
	return _bottom_toggle


func get_bottom_box() -> ScrollContainer:
	return _bottom_box


func get_group_box() -> VBoxContainer:
	return _group_box


func get_played_name() -> Label:
	return _played_name


func get_played_row() -> HBoxContainer:
	return _played_row


func get_played_combo() -> Label:
	return _played_combo


func get_turn_timer_panel() -> PanelContainer:
	return _turn_timer_panel


func get_turn_prompt() -> Label:
	return _turn_prompt


func get_turn_seconds() -> Label:
	return _turn_seconds


func get_turn_timer_bar() -> ProgressBar:
	return _turn_timer_bar


func get_combo_box() -> VBoxContainer:
	return _combo_box


func get_settlement_box() -> VBoxContainer:
	return _settlement_box


func get_settlement_overlay() -> Control:
	return _settlement_overlay


func get_settlement_panel() -> PanelContainer:
	return _settlement_panel


func get_settlement_close_button() -> Button:
	return _settlement_close_button


func is_settlement_visible() -> bool:
	return _settlement_overlay != null and _settlement_overlay.visible


func get_open_hand_popup() -> PanelContainer:
	return _open_hand_popup


func get_open_hand_title() -> Label:
	return _open_hand_title


func get_open_hand_cards() -> HBoxContainer:
	return _open_hand_cards
