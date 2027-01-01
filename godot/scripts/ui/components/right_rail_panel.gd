extends PanelContainer
## 右侧栏子场景根脚本：默认收起，覆盖在牌桌右侧，聚合历史、聊天与计分榜。

signal expanded_changed(expanded: bool)
signal chat_message_submitted(text: String)
signal scoreboard_requested
signal export_requested

const UiMotion = preload("res://scripts/ui/ui_motion.gd")

const TableChatPanel = preload("res://scripts/ui/components/chat_panel.gd")
const TableHistoryPanel = preload("res://scripts/ui/components/history_panel.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")

@onready var _right_rail_wrapper: PanelContainer = self
@onready var _right_rail: VBoxContainer = %RightRail
@onready var _info_tabs: TabContainer = %InfoTabs
@onready var _rail_title: Label = %RailTitle
@onready var _rail_collapse: Button = %RailCollapseButton
@onready var _history_panel: TableHistoryPanel = %HistoryPanel
@onready var _chat_panel: TableChatPanel = %ChatPanel
@onready var _scoreboard_panel = %ScoreboardPanel
@onready var _scoreboard_export_button: Button = %ScoreboardExportButton

const SCOREBOARD_TAB := 2

var _expanded := false
var _reveal: Tween


func _ready() -> void:
	_info_tabs.set_tab_title(0, "历史记录")
	_info_tabs.set_tab_title(1, "聊天")
	_info_tabs.set_tab_title(2, "计分榜")
	_info_tabs.tab_changed.connect(_on_info_tab_changed)
	_rail_collapse.pressed.connect(func() -> void: set_expanded(not _expanded))
	_chat_panel.message_submitted.connect(_on_chat_message_submitted)
	_scoreboard_export_button.disabled = true
	_scoreboard_export_button.pressed.connect(func() -> void: export_requested.emit())
	set_expanded(false)


func set_expanded(expanded: bool) -> void:
	var opening := expanded and not _expanded
	_expanded = expanded
	TableRailView.set_info_expanded(
		_right_rail_wrapper,
		_info_tabs,
		_rail_title,
		_rail_collapse,
		expanded
	)
	if opening:
		_reveal = UiMotion.reveal(_info_tabs, _reveal)
	expanded_changed.emit(expanded)


func is_expanded() -> bool:
	return _expanded


func reset_history() -> void:
	_history_panel.reset()


func append_history(entries: Array) -> void:
	_history_panel.append_entries(entries)


func get_history_entries() -> Array:
	return _history_panel.get_entries()


func render_chat(messages: Array) -> void:
	if _chat_panel != null:
		_chat_panel.render_messages(messages)


func set_chat_enabled(enabled: bool) -> void:
	if _chat_panel != null:
		_chat_panel.set_input_enabled(enabled)


func render_scoreboard_loading() -> void:
	if _scoreboard_panel != null:
		_scoreboard_panel.render_loading()


func render_scoreboard(
		archives: Array,
		room_players: Array,
		favorite_handler: Callable = Callable(),
		replay_handler: Callable = Callable()
) -> void:
	if _scoreboard_panel != null:
		_scoreboard_panel.render(archives, room_players, favorite_handler, replay_handler)


func set_scoreboard_export_enabled(enabled: bool) -> void:
	if _scoreboard_export_button != null:
		_scoreboard_export_button.disabled = not enabled


func select_scoreboard_tab() -> void:
	if _info_tabs == null or _info_tabs.get_tab_count() <= SCOREBOARD_TAB:
		return
	var already_selected := _info_tabs.current_tab == SCOREBOARD_TAB
	if not _expanded:
		set_expanded(true)
	_info_tabs.current_tab = SCOREBOARD_TAB
	if already_selected:
		scoreboard_requested.emit()


func get_history_panel() -> TableHistoryPanel:
	return _history_panel


func get_chat_panel() -> TableChatPanel:
	return _chat_panel


func get_scoreboard_panel():
	return _scoreboard_panel


func get_scoreboard_export_button() -> Button:
	return _scoreboard_export_button


func get_info_tabs() -> TabContainer:
	return _info_tabs


func get_right_rail() -> VBoxContainer:
	return _right_rail


func get_rail_title() -> Label:
	return _rail_title


func get_collapse_button() -> Button:
	return _rail_collapse


func get_right_rail_wrapper() -> PanelContainer:
	return _right_rail_wrapper


func _on_chat_message_submitted(text: String) -> void:
	chat_message_submitted.emit(text)


func _on_info_tab_changed(tab: int) -> void:
	if tab == SCOREBOARD_TAB:
		scoreboard_requested.emit()
