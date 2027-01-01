extends PanelContainer
## 手牌区子场景根脚本：封装手牌选牌、操作按钮、提示文字与托管预览倒计时。

signal selection_changed(ids: Array)
signal preview_cancel_requested

const HandView = preload("res://scripts/ui/hand_view.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const TableActionsView = preload("res://scripts/ui/table_actions_view.gd")
const TableCountdownView = preload("res://scripts/ui/table_countdown_view.gd")

@onready var _hand_view: HandView = %HandView
@onready var _spectator_bar: Control = %SpectatorBar
@onready var _preview_bar: HBoxContainer = %PreviewBar
@onready var _preview_label: Label = %PreviewLabel
@onready var _cancel_preview_button: Button = %CancelPreviewButton
@onready var _actions: HFlowContainer = %ActionRow
@onready var _footer: HBoxContainer = %Footer
@onready var _tip_label: Label = %TipLabel

var _play_button: Button = null
var _preview_deadline := 0
var _preview_server_deadline := 0
var _preview_base_text := ""
var _spectator_mode := false
var _tip_seconds := 0.0


func _ready() -> void:
	_actions.alignment = FlowContainer.ALIGNMENT_CENTER
	_hand_view.selection_changed.connect(func(ids: Array) -> void: selection_changed.emit(ids))
	_cancel_preview_button.pressed.connect(func() -> void: preview_cancel_requested.emit())


func set_cards(cards: Array, selectable: bool = true) -> void:
	_hand_view.set_display_mode(ArtAssetStore.hand_display_mode())
	_hand_view.set_cards(cards, selectable and not _spectator_mode)


func set_spectator_mode(enabled: bool) -> void:
	_spectator_mode = enabled
	if _spectator_mode:
		_actions.visible = false
		_preview_bar.visible = false
		for child in _actions.get_children():
			child.queue_free()
		_play_button = null
	else:
		_actions.visible = true


func get_selected_ids() -> Array:
	return _hand_view.selected_ids()


func clear_selection() -> void:
	_hand_view.clear_selection()


func set_selection(ids: Array) -> void:
	_hand_view.set_selection(ids)


func render_actions(
	state: Dictionary,
	selected_ids: Array,
	seat_name: Callable,
	send_action: Callable,
	send_hint: Callable,
	send_play: Callable,
	clear_selection: Callable,
	toggle_autoplay: Callable,
	experimental_ai: Array = []
) -> Button:
	_play_button = TableActionsView.build(
		_actions,
		state,
		selected_ids,
		seat_name,
		send_action,
		send_hint,
		send_play,
		clear_selection,
		toggle_autoplay,
		experimental_ai
	)
	for child in _actions.get_children():
		if child is Label:
			child.theme_type_variation = &"TableTag"
	return _play_button


func refresh_play_button(selected_ids: Array) -> void:
	if is_instance_valid(_play_button):
		_play_button.disabled = selected_ids.is_empty()


func sync_preview(state: Dictionary) -> void:
	if _spectator_mode:
		_preview_bar.visible = false
		return
	var result := TableCountdownView.sync_preview(
		_preview_bar,
		_preview_label,
		state,
		_preview_server_deadline,
		_preview_deadline
	)
	_preview_deadline = int(result["clientDeadline"])
	_preview_server_deadline = int(result["serverDeadline"])
	_preview_base_text = str(result["baseText"])
	_preview_label.tooltip_text = _preview_base_text


func update_preview_countdown() -> void:
	TableCountdownView.update_preview(
		_preview_label,
		_preview_bar,
		_preview_base_text,
		_preview_deadline
	)


func set_tip(text: String, is_error: bool = false) -> void:
	_tip_seconds = 6.0 if is_error else 3.5
	_tip_label.text = text
	_tip_label.visible = not text.strip_edges().is_empty()
	_tip_label.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"


func _process(delta: float) -> void:
	if not _tip_label.visible:
		return
	_tip_seconds -= delta
	_tip_label.visible = _tip_seconds > 0.0
	var text_width := _tip_label.get_theme_font("font").get_string_size(_tip_label.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, _tip_label.get_theme_font_size("font_size")).x
	var width := minf(text_width + 28.0, minf(420.0, _hand_view.size.x))
	_tip_label.size = Vector2(width, 0.0)
	_tip_label.position = Vector2((_hand_view.size.x - width) * 0.5, _hand_view.size.y - _tip_label.size.y)


func art_assets_changed() -> void:
	_hand_view.set_display_mode(ArtAssetStore.hand_display_mode())


func get_hand_view() -> HandView:
	return _hand_view


func get_spectator_bar() -> Control:
	return _spectator_bar


func get_tip_label() -> Label:
	return _tip_label


func get_preview_bar() -> HBoxContainer:
	return _preview_bar


func get_preview_label() -> Label:
	return _preview_label


func get_cancel_preview_button() -> Button:
	return _cancel_preview_button


func get_actions() -> HFlowContainer:
	return _actions


func get_play_button() -> Button:
	return _play_button


func get_footer() -> HBoxContainer:
	return _footer
