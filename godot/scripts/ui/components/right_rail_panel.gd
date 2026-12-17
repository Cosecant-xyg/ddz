extends HBoxContainer
## 右侧栏子场景根脚本：默认收起，聚合历史、聊天与手牌一览，不直接访问牌局状态。

signal expanded_changed(expanded: bool)
signal chat_message_submitted(text: String)

const TableChatPanel = preload("res://scripts/ui/components/chat_panel.gd")
const TableHistoryPanel = preload("res://scripts/ui/components/history_panel.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")

@onready var _right_rail_wrapper: HBoxContainer = self
@onready var _right_rail: VBoxContainer = %RightRail
@onready var _info_tabs: TabContainer = %InfoTabs
@onready var _rail_title: Label = %RailTitle
@onready var _rail_collapse: Button = %RailCollapseButton
@onready var _history_panel: TableHistoryPanel = %HistoryPanel
@onready var _chat_panel: TableChatPanel = %ChatPanel
@onready var _hand_inspect_box: VBoxContainer = %HandInspectBox

var _expanded := false


func _ready() -> void:
	if _info_tabs.get_tab_count() >= 2:
		_info_tabs.set_tab_title(0, "历史记录")
		_info_tabs.set_tab_title(1, "聊天")
	_rail_collapse.pressed.connect(func() -> void: set_expanded(not _expanded))
	_chat_panel.message_submitted.connect(_on_chat_message_submitted)
	set_expanded(false)


func set_expanded(expanded: bool) -> void:
	_expanded = expanded
	TableRailView.set_info_expanded(
		_right_rail_wrapper,
		_info_tabs,
		_rail_title,
		_rail_collapse,
		expanded
	)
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


func render_hand_inspect(entries: Array) -> void:
	if _hand_inspect_box == null:
		return
	_clear_container(_hand_inspect_box)
	if entries.is_empty():
		_hand_inspect_box.add_child(UiTheme.make_label("暂无玩家信息", 13, UiTheme.MUTED))
		return
	_hand_inspect_box.add_child(UiTheme.make_label("各玩家手牌一览", 13, UiTheme.ACCENT))
	for entry in entries:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		head.add_child(UiTheme.make_label(
			"%d · %s（%s）" % [int(entry["seat"]) + 1, str(entry["name"]), str(entry["role"])],
			13,
			UiTheme.LANDLORD if str(entry["role"]) == "地主" else UiTheme.TEXT
		))
		head.add_child(_spacer())
		head.add_child(UiTheme.make_label(
			"剩 %d 张" % int(entry["count"]), 12,
			UiTheme.ACCENT_2 if entry["cards"] != null else UiTheme.MUTED
		))
		box.add_child(head)
		if entry["cards"] != null:
			var cards_label := UiTheme.make_label(str(entry["cards_text"]), 11, UiTheme.MUTED)
			cards_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(cards_label)
		else:
			var hidden := UiTheme.make_label("牌面不可见（调试身份可查看 AI 手牌）", 10, UiTheme.MUTED.darkened(0.2))
			hidden.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(hidden)
		_hand_inspect_box.add_child(box)


func get_history_panel() -> TableHistoryPanel:
	return _history_panel


func get_chat_panel() -> TableChatPanel:
	return _chat_panel


func get_hand_inspect_box() -> VBoxContainer:
	return _hand_inspect_box


func get_info_tabs() -> TabContainer:
	return _info_tabs


func get_right_rail() -> VBoxContainer:
	return _right_rail


func get_rail_title() -> Label:
	return _rail_title


func get_collapse_button() -> Button:
	return _rail_collapse


func get_right_rail_wrapper() -> HBoxContainer:
	return _right_rail_wrapper


func _on_chat_message_submitted(text: String) -> void:
	chat_message_submitted.emit(text)


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


func _clear_container(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
