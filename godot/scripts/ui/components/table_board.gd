extends VBoxContainer
## 中央圆桌牌区子场景根脚本：管理席位布局、底牌、出牌区、结算、倒计时与轻量动画。

signal action_requested(body: Dictionary)
signal gift_impact(item: String)
signal group_claim_requested(group_id: String)
signal combo_choice_requested(key: String)
signal seat_right_clicked(seat: int, anchor: Vector2)
signal scoreboard_requested

const SeatPanelFactory = preload("res://scripts/ui/seat_panel_factory.gd")
const TableBoardFx = preload("res://scripts/ui/table_board_fx.gd")
const TableBoardInteraction = preload("res://scripts/ui/table_board_interaction.gd")
const TableCountdownController = preload("res://scripts/ui/table_countdown_controller.gd")
const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")
const TableSpectatorView = preload("res://scripts/ui/table_spectator_view.gd")
const TableRoundView = preload("res://scripts/ui/table_round_view.gd")
const TableStatusView = preload("res://scripts/ui/table_status_view.gd")
const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
const TableOpenHandView = preload("res://scripts/ui/table_open_hand_view.gd")
const TableComboChoiceView = preload("res://scripts/ui/table_combo_choice_view.gd")
const AvatarAnimation = preload("res://scripts/ui/avatar_animation.gd")
const ComboEffectModel = preload("res://scripts/ui/combo_effect_model.gd")

@onready var _table_area: Control = %TableArea
@onready var _seat_spectator_layer: Control = %SeatSpectatorLayer
@onready var _seat_layer: Control = %SeatLayer
@onready var _felt_panel: PanelContainer = %FeltPanel
@onready var _bottom_panel: PanelContainer = %BottomCardsPanel
@onready var _bottom_row: HBoxContainer = %BottomRow
@onready var _bottom_box: ScrollContainer = %BottomBox
@onready var _bottom_toggle: Button = %BottomToggleButton
@onready var _played_name: Label = %PlayedName
@onready var _played_verb: Label = %PlayedVerb
@onready var _played_row: HBoxContainer = %PlayedRow
@onready var _played_combo: Label = %PlayedCombo
@onready var _played_center: Control = %PlayedCenter
@onready var _current_actor: Label = %CurrentActor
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
var _witch_avatars: Dictionary = {}
var _left_inset := RoundTableLayout.COLLAPSED_RAIL_INSET
var _right_inset := RoundTableLayout.COLLAPSED_RAIL_INSET
var _has_rendered_state := false
var _last_avatar_action_seq := 0
var _hover_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_hover_rng.randomize()
	_bottom_toggle.pressed.connect(toggle_bottom_cards)
	_settlement_close_button.pressed.connect(_dismiss_settlement)
	%SettlementDetailsButton.pressed.connect(func() -> void:
		_dismiss_settlement()
		scoreboard_requested.emit())
	_table_area.resized.connect(_layout_round_seats)
	_felt_panel.resized.connect(_layout_spectator_tags)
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
		_fx_controller.reset_combo_effects()
		for entry in _witch_avatars.values():
			entry.animation.reset()
		_last_avatar_action_seq = 0
		_has_rendered_state = false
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
		_left_inset,
		_right_inset
	)
	TableSpectatorView.render(_seat_spectator_layer, _state)
	_fx_controller.update_combo_effects(_state, _table_area, _felt_panel)
	_sync_witch_avatars()
	_update_avatar_action()
	_has_rendered_state = true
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


func update_countdowns(delta: float = 0.0) -> void:
	_countdown_controller.update_turn(
		_state,
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		_seat_name_from_state
	)
	_interaction.tick(_state, _settlement_overlay, delta)
	for entry in _witch_avatars.values():
		if entry.animation.tick(delta):
			_apply_avatar_frame(entry)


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
	if _bottom_panel != null:
		_bottom_panel.visible = _bottom_box.visible
		_layout_bottom_cards.call_deferred()
	TableCenterView.render_groups(
		_group_box,
		_state,
		seat_name,
		func(group_id: String) -> void: group_claim_requested.emit(group_id)
	)


func _refresh_played(seat_name: Callable) -> void:
	var phase := str(_state.get("phase", "waiting"))
	%PlayedCenter.visible = phase != "waiting" and phase != "landlordCardSelection"
	var has_cards := not (_state.get("currentCards", []) as Array).is_empty()
	TableCenterView.render_played(
		_played_name,
		_played_verb,
		_played_row,
		_played_combo,
		_state,
		seat_name
	)
	_played_name.add_theme_font_size_override("font_size", 18 if not has_cards else 14)
	_played_center.pivot_offset = _played_center.size * 0.5
	_played_center.scale = Vector2(0.92, 0.92)
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_played_center, "scale", Vector2.ONE, 0.24)
	_sync_turn_countdown(seat_name)
	var actor_text := TableStatusView.current_actor_text(_state, seat_name)
	_current_actor.visible = not _turn_timer_panel.visible and not actor_text.is_empty()
	_current_actor.text = actor_text
	_current_actor.tooltip_text = actor_text


func _refresh_settlement(player_name_by_id: Callable, format_score: Callable) -> void:
	%SettlementDetailsButton.visible = not bool(_state.get("isReplay", false))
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
		_state,
		true
	)


func _hide_open_hand() -> void:
	TableOpenHandView.hide(_open_hand_popup, _open_hand_cards)


func _host_seat() -> int:
	for player in _state.get("players", []):
		if bool(player.get("isHost", false)):
			return int(player.get("seat", -1))
	return -1


func _sync_witch_avatars() -> void:
	var previous := _witch_avatars
	_witch_avatars = {}
	var viewer_id := str(_state.get("viewerId", ""))
	for player in _state.get("players", []):
		if not ComboEffectModel.is_demon_princess(player):
			continue
		var seat := int(player.get("seat", -1))
		var panel := get_seat_panel(seat)
		if panel == null or not panel.has_meta("avatar"):
			continue
		var player_id := str(player.get("id", ""))
		var avatar: Control = panel.get_meta("avatar")
		var old: Dictionary = previous.get(seat, {})
		var animation = old.animation if old.get("playerId") == player_id else AvatarAnimation.new()
		var entry := {"playerId": player_id, "avatar": avatar, "animation": animation}
		_witch_avatars[seat] = entry
		if player_id != viewer_id:
			avatar.mouse_entered.connect(_on_witch_hover.bind(seat))
		_apply_avatar_frame(entry)


## 首次快照仅建立基线，之后只有实际出牌或过牌的魔女席位播放动作。
func _update_avatar_action() -> void:
	var action = _state.get("lastAction", {})
	var action_data: Dictionary = action if typeof(action) == TYPE_DICTIONARY else {}
	var seq := int(action_data.get("seq", _state.get("lastActionSeq", 0)))
	if not _has_rendered_state:
		_last_avatar_action_seq = seq
		return
	if seq <= _last_avatar_action_seq:
		return
	_last_avatar_action_seq = seq
	var seat := int(action_data.get("seat", -1))
	var entry: Dictionary = _witch_avatars.get(seat, {})
	if entry.is_empty():
		return
	var clip := ""
	match str(action_data.get("type", "")):
		"pass":
			clip = "no"
		"play":
			clip = "over" if _seat_finished_after_play(seat) else "come"
	if not clip.is_empty():
		entry.animation.play(clip, true)
		_apply_avatar_frame(entry)


func _seat_finished_after_play(seat: int) -> bool:
	var finished_seats = _state.get("finishedSeats", [])
	if typeof(finished_seats) == TYPE_ARRAY and finished_seats.has(seat):
		return true
	for player in _state.get("players", []):
		if int(player.get("seat", -1)) == seat:
			return int(player.get("cardCount", 0)) <= 0 or player.get("finishedPosition") != null
	return false


func _apply_avatar_frame(entry: Dictionary) -> void:
	var avatar: Control = entry.avatar
	if is_instance_valid(avatar):
		avatar.call("apply_animation_state", entry.animation.get_clip(), entry.animation.get_frame())


func _on_witch_hover(seat: int) -> void:
	var entry: Dictionary = _witch_avatars.get(seat, {})
	if not entry.is_empty() and entry.animation.play_hover(_hover_rng):
		_apply_avatar_frame(entry)


## 侧栏展开时只内收席位和公共区，不改变牌桌节点尺寸，避免整块桌布被挤压。
func set_rail_insets(left: float, right: float) -> void:
	var next_left := maxf(0.0, left)
	var next_right := maxf(0.0, right)
	if is_equal_approx(next_left, _left_inset) and is_equal_approx(next_right, _right_inset):
		return
	_left_inset = next_left
	_right_inset = next_right
	_layout_round_seats()


func get_rail_insets() -> Vector2:
	return Vector2(_left_inset, _right_inset)


func refresh_seat_layout() -> void:
	_layout_round_seats()


func _layout_round_seats() -> void:
	TableRoundView.layout(
		_seat_layer, _table_area, _felt_panel, _state, _left_inset, _right_inset
	)
	_layout_spectator_tags()
	_layout_bottom_cards()


func _layout_spectator_tags() -> void:
	TableSpectatorView.layout(_seat_spectator_layer, _seat_layer, _felt_panel, _left_inset, _right_inset)


func _set_bottom_cards_expanded(expanded: bool) -> void:
	_bottom_expanded = expanded
	TableCenterView.set_bottom_expanded(_bottom_box, _bottom_toggle, expanded)
	if _bottom_panel != null:
		_bottom_panel.visible = _bottom_box.visible
		_layout_bottom_cards()


func _layout_bottom_cards() -> void:
	if _bottom_panel == null or _felt_panel == null or _table_area == null:
		return
	var area_size := _table_area.size
	if area_size.x <= 1.0 or area_size.y <= 1.0:
		return
	var card_count := 0
	for child in _bottom_row.get_children():
		if child is Control and not child.is_queued_for_deletion():
			card_count += 1
	var row_width := 0.0
	if card_count > 0:
		row_width = float(card_count) * 30.0 + float(card_count - 1) * 2.0
	var panel_width := clampf(row_width + 28.0, 64.0, 240.0)
	var panel_height := maxf(70.0, _bottom_panel.get_combined_minimum_size().y)
	var actual_size := Vector2(panel_width, panel_height)
	var felt_rect := Rect2(_felt_panel.position, _felt_panel.size)
	var right_limit := maxf(10.0, area_size.x - actual_size.x - 10.0)
	var preferred_x := felt_rect.end.x + 10.0
	# 桌面足够宽时贴在出牌区右侧；窄到放不下时改为出牌区下方，绝不压回出牌区。
	var below_felt := preferred_x > right_limit
	var x := preferred_x if not below_felt else clampf(
		felt_rect.position.x + (felt_rect.size.x - actual_size.x) * 0.5,
		10.0,
		right_limit
	)
	var y := clampf(
		felt_rect.position.y + (felt_rect.size.y - actual_size.y) * 0.5,
		10.0,
		maxf(10.0, area_size.y - actual_size.y - 10.0)
	)
	if below_felt:
		y = clampf(
			felt_rect.end.y + 10.0,
			10.0,
			maxf(10.0, felt_rect.position.y + (felt_rect.size.y - actual_size.y) * 0.5)
		)
	_bottom_panel.size = actual_size
	_bottom_panel.position = Vector2(x, y)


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


func get_host_avatar() -> Control:
	return _witch_avatars.get(_host_seat(), {}).get("avatar")


func get_avatar_animation():
	return _witch_avatars.get(_host_seat(), {}).get("animation")


func get_combo_fx():
	return _fx_controller.combo_fx


func get_felt_panel() -> PanelContainer:
	return _felt_panel


func get_table_area() -> Control:
	return _table_area


func get_bottom_toggle() -> Button:
	return _bottom_toggle


func get_bottom_box() -> ScrollContainer:
	return _bottom_box


func get_bottom_panel() -> PanelContainer:
	return _bottom_panel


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


func get_settlement_auto_close_remaining() -> float:
	return _interaction.auto_close_remaining


func get_open_hand_popup() -> PanelContainer:
	return _open_hand_popup


func get_open_hand_title() -> Label:
	return _open_hand_title


func get_open_hand_cards() -> HBoxContainer:
	return _open_hand_cards
