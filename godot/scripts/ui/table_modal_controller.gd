extends RefCounted
## 牌桌弹窗控制器：拥有计分榜缓存与导出流程，协调 ModalLayer / ExportDialog。
## 不创建界面节点；table.gd 保留同名兼容门面。

signal replay_requested(archive: Dictionary)
signal music_volume_changed(percent: int)

const RulesModel = preload("res://scripts/ui/rules_modal_model.gd")
const ScoreboardModel = preload("res://scripts/ui/scoreboard_model.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const ReplayArchiveStore = preload("res://scripts/ui/replay_archive_store.gd")

var _modal_component = null
var _export_dialog = null
var _play_voice = null
var _right_rail = null
var _archives: Array = []
var _archives_loaded := false
var _archives_count := -1
var _archives_revision := -1
var _send_action := Callable()


func setup(modal_component, export_dialog, play_voice, right_rail = null, send_action: Callable = Callable()) -> void:
	_modal_component = modal_component
	_export_dialog = export_dialog
	_play_voice = play_voice
	_right_rail = right_rail
	_send_action = send_action


func handle_archives(data: Dictionary, room_state: Dictionary) -> void:
	var received = data.get("archives")
	_archives = ReplayArchiveStore.merge(str(room_state.get("roomCode", "")), received if typeof(received) == TYPE_ARRAY else [])
	_archives_loaded = true
	_archives_count = int(room_state.get("archiveCount", _archives.size()))
	_archives_revision = int(room_state.get("archiveRevision", -1))
	if _right_rail != null:
		_right_rail.render_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)
	elif _modal_component != null and _modal_component.is_open() \
			and _modal_component.get_mode() == "scoreboard":
		_modal_component.show_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)


func open_rules(room_state: Dictionary) -> void:
	if _modal_component != null:
		_modal_component.show_rules(room_state)


func open_scoreboard(room_state: Dictionary, send_action: Callable) -> void:
	if _right_rail != null:
		if not _archives_loaded or _archives_count != int(room_state.get("archiveCount", -1)) or _archives_revision != int(room_state.get("archiveRevision", -1)):
			_archives_loaded = false
			_right_rail.render_scoreboard_loading()
			send_action.call({ "action": "archives" })
			return
		_right_rail.render_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)
		return
	if _modal_component == null:
		return
	if not _archives_loaded or _archives_count != int(room_state.get("archiveCount", -1)) or _archives_revision != int(room_state.get("archiveRevision", -1)):
		_archives_loaded = false
		_modal_component.show_scoreboard_loading()
		send_action.call({ "action": "archives" })
		return
	_modal_component.show_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)


func render_scoreboard(room_state: Dictionary) -> void:
	if _right_rail != null:
		_right_rail.render_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)
		return
	if _modal_component != null:
		_modal_component.show_scoreboard(_archives, room_state.get("players", []), _favorite_archive, _replay_archive)


func _favorite_archive(archive_id: String, favorite: bool) -> void:
	if _send_action.is_valid():
		_send_action.call({
			"action": "favoriteArchive" if favorite else "unfavoriteArchive",
			"archiveId": archive_id,
		})


func _replay_archive(archive: Dictionary) -> void:
	replay_requested.emit(archive)


func open_settings(
	layer: Control,
	latency_ms: int = -1,
	room_state: Dictionary = {},
	auto_hint_enabled: bool = false,
	on_auto_hint_changed: Callable = Callable(),
	on_test_config_submitted: Callable = Callable(),
	on_appearance_changed: Callable = Callable(),
	on_replay_limit_changed: Callable = Callable(),
	on_show_hand_to_spectators_changed: Callable = Callable(),
	on_avatar_mode_changed: Callable = Callable(),
	on_seat_layout_changed: Callable = Callable()
) -> void:
	if layer == null:
		return
	var settings = layer.show_settings(
		_play_voice.get_volume_percent() if _play_voice != null else AudioSettingsStore.load_percent(),
		_play_voice.get_effect_volume_percent() if _play_voice != null else AudioSettingsStore.load_effects_percent(),
		latency_ms,
		room_state,
		auto_hint_enabled,
		AudioSettingsStore.load_music_percent()
	)
	settings.volume_changed.connect(_on_volume_changed)
	settings.effects_changed.connect(_on_effects_changed)
	settings.music_volume_changed.connect(_on_music_volume_changed)
	if on_appearance_changed.is_valid():
		settings.appearance_changed.connect(on_appearance_changed)
	if on_auto_hint_changed.is_valid():
		settings.auto_hint_changed.connect(on_auto_hint_changed)
	if on_test_config_submitted.is_valid():
		settings.test_config_submitted.connect(on_test_config_submitted)
	if on_replay_limit_changed.is_valid():
		settings.replay_limit_changed.connect(on_replay_limit_changed)
	if on_show_hand_to_spectators_changed.is_valid():
		settings.show_hand_to_spectators_changed.connect(on_show_hand_to_spectators_changed)
	if on_avatar_mode_changed.is_valid():
		settings.avatar_mode_changed.connect(on_avatar_mode_changed)
	if on_seat_layout_changed.is_valid():
		settings.seat_layout_changed.connect(on_seat_layout_changed)


func _on_volume_changed(percent: int) -> void:
	if _play_voice != null:
		_play_voice.set_volume_percent(percent)
	AudioSettingsStore.save_percent(percent)


func _on_effects_changed(percent: int) -> void:
	if _play_voice != null:
		_play_voice.set_effect_volume_percent(percent)
	AudioSettingsStore.save_effects_percent(percent)


func _on_music_volume_changed(percent: int) -> void:
	AudioSettingsStore.save_music_percent(percent)
	music_volume_changed.emit(clampi(percent, 0, 100))


func set_settings_latency(ms: int) -> void:
	if _modal_component != null:
		_modal_component.set_settings_latency(ms)


func render_settings_test_config(room_state: Dictionary) -> void:
	if _modal_component != null:
		_modal_component.render_settings_test_config(room_state)


func invalidate_settings_test_config() -> void:
	if _modal_component != null:
		_modal_component.invalidate_settings_test_config()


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
