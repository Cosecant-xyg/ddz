extends RefCounted
## 牌桌弹窗控制器：拥有计分榜缓存与导出流程，协调 ModalLayer / ExportDialog。
## 不创建界面节点；table.gd 保留同名兼容门面。

const RulesModel = preload("res://scripts/ui/rules_modal_model.gd")
const ScoreboardModel = preload("res://scripts/ui/scoreboard_model.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")

var _modal_component = null
var _export_dialog = null
var _play_voice = null
var _archives: Array = []
var _archives_loaded := false
var _archives_count := -1


func setup(modal_component, export_dialog, play_voice) -> void:
	_modal_component = modal_component
	_export_dialog = export_dialog
	_play_voice = play_voice


func handle_archives(data: Dictionary, room_state: Dictionary) -> void:
	var received = data.get("archives")
	_archives = received if typeof(received) == TYPE_ARRAY else []
	_archives_loaded = true
	_archives_count = int(room_state.get("archiveCount", _archives.size()))
	if _modal_component != null and _modal_component.is_open() \
			and _modal_component.get_mode() == "scoreboard":
		_modal_component.show_scoreboard(_archives, room_state.get("players", []))


func open_rules(room_state: Dictionary) -> void:
	if _modal_component != null:
		_modal_component.show_rules(room_state)


func open_scoreboard(room_state: Dictionary, send_action: Callable) -> void:
	if _modal_component == null:
		return
	if not _archives_loaded or _archives_count != int(room_state.get("archiveCount", -1)):
		_archives_loaded = false
		_modal_component.show_scoreboard_loading()
		send_action.call({ "action": "archives" })
		return
	_modal_component.show_scoreboard(_archives, room_state.get("players", []))


func render_scoreboard(room_state: Dictionary) -> void:
	if _modal_component != null:
		_modal_component.show_scoreboard(_archives, room_state.get("players", []))


func open_settings() -> void:
	if _modal_component == null:
		return
	var volume := 80
	if _play_voice != null:
		volume = int(_play_voice.get_volume_percent())
	var settings = _modal_component.show_settings(volume)
	if settings != null and settings.has_signal("volume_changed") and _play_voice != null:
		settings.connect("volume_changed", Callable(_play_voice, "set_volume_percent"))


func open_export_dialog(room_state: Dictionary, report_error: Callable) -> void:
	if str(room_state.get("phase", "")) != "ended" \
			or typeof(room_state.get("settlement")) != TYPE_DICTIONARY:
		report_error.call("本局结束后才能导出对局记录", true)
		return
	if _export_dialog != null:
		_export_dialog.open_for_room(room_state)


func save_export(
	path: String,
	room_state: Dictionary,
	history_entries: Array,
	report_status: Callable
) -> void:
	if _export_dialog == null:
		report_status.call("导出失败：导出窗口不可用", true)
		return
	var message: String = _export_dialog.write_text(
		path,
		build_export_text(room_state, history_entries)
	)
	report_status.call(message, message.begins_with("导出失败"))


func build_export_text(room_state: Dictionary, history_entries: Array) -> String:
	return TableExportModel.build_export_text(
		room_state,
		current_export_events(room_state, history_entries)
	)


func export_filename(room_state: Dictionary) -> String:
	return TableExportModel.export_filename(room_state)


## state.history 只是增量游标，导出必须使用界面自己累积的完整事件流。
func current_export_events(room_state: Dictionary, history_entries: Array) -> Array:
	var entries: Array = history_entries
	if entries.is_empty():
		entries = room_state.get("history", [])
	var result: Array = []
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int(entry.get("round", -1)) != int(room_state.get("round", -1)):
			continue
		if entry.get("event") != null:
			result.append(entry)
	return result


static func rules_sections(room_state: Dictionary) -> Array:
	return RulesModel.build_sections(room_state)


static func archive_player_key(player: Dictionary) -> String:
	return ScoreboardModel.archive_player_key(player)


static func scoreboard_players(archives: Array, room_players: Array) -> Array:
	return ScoreboardModel.scoreboard_players(archives, room_players)


static func archive_delta_for(archive: Dictionary, player: Dictionary) -> Variant:
	return ScoreboardModel.archive_delta_for(archive, player)


static func export_timestamp() -> String:
	return TableExportModel.export_timestamp()


static func export_mode_text(room_state: Dictionary) -> String:
	return TableExportModel.export_mode_text(room_state)


static func export_round_events(room_state: Dictionary) -> Array:
	return TableExportModel.export_round_events(room_state)


static func history_event_text(entry: Dictionary) -> String:
	return TableExportModel.history_event_text(entry)


static func setup_event_lines(event: Dictionary) -> PackedStringArray:
	return TableExportModel.setup_event_lines(event)


static func ai_preference_event_text(event: Dictionary) -> String:
	return TableExportModel.ai_preference_event_text(event)


static func cards_display_text(cards) -> String:
	return TableExportModel.cards_display_text(cards)


static func suit_order_of(card) -> int:
	return TableExportModel.suit_order_of(card)
