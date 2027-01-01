extends Control
## 牌桌主场景组合根：装配子场景、处理状态路由、弹窗、导出与兼容接口。
## 具体视图由 components/table/*.tscn 子场景负责，避免在代码里堆积节点创建逻辑。

signal action_requested(body: Dictionary)
signal leave_requested
signal appearance_changed(refresh_assets: bool)
signal replay_requested(archive: Dictionary)
signal replay_view_requested(seat: int)
signal music_volume_changed(percent: int)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const AvatarPreference = preload("res://scripts/core/avatar_preference.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const TableBoard = preload("res://scripts/ui/components/table_board.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")
const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")
const TablePlayController = preload("res://scripts/ui/table_play_controller.gd")
const TableModalController = preload("res://scripts/ui/table_modal_controller.gd")
const TableGiftController = preload("res://scripts/ui/table_gift_controller.gd")
const TableHandInspectModel = preload("res://scripts/ui/table_hand_inspect_model.gd")
const TableNumberFormat = preload("res://scripts/ui/table_number_format.gd")
const RulesModel = preload("res://scripts/ui/rules_modal_model.gd")
const ScoreboardModel = preload("res://scripts/ui/scoreboard_model.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")
const ComboEffectModel = preload("res://scripts/ui/combo_effect_model.gd")
const TableMatchState = preload("res://scripts/ui/table_match_state.gd")
const OutOfMatchResourceStore = preload("res://scripts/ui/out_of_match_resource_store.gd")

var state: Dictionary = {}
var experimental_ai: Array = []
## 兼容镜像：与 _play_controller.selected_ids 同步，供既有 UI 测试和旧调用读取。
var _selected_ids: Array = []
var _play_controller := TablePlayController.new()

var _modal_layer: Control = null
var _modal_panel: PanelContainer = null
var _modal_title: Label = null
var _modal_body: VBoxContainer = null
var _modal_controller := TableModalController.new()
var _gift_controller := TableGiftController.new()
var _latency_ms := -1
var _auto_hint_enabled := false
var _archive_request_key := ""
var _last_spectator_view_seat := -1
var _rail_collapse_pending := false
var _resource_account := ""
var _resource_account_configured := false
var _last_synced_resources: Dictionary = {}

@onready var _background: TextureRect = $Background
@onready var _default_background: Texture2D = _background.texture
@onready var _top_bar = %TopBar
@onready var _table_board = %TableBoard
@onready var _rail_scrim: ColorRect = %RailScrim
@onready var _left_rail = %LeftRail
@onready var _right_rail = %RightRail
var _spectator_bar = null
@onready var _spectator_policy_controls = %SpectatorPolicyControls
@onready var _hand_panel = %HandPanel
@onready var _modal_component = %ModalLayer
@onready var _export_dialog = %ExportDialog
@onready var _gift_popup = %GiftPopup
@onready var _play_voice = %PlayVoice


func _ready() -> void:
	theme = UiTheme.make_theme()
	apply_art_assets()
	_top_bar.rules_requested.connect(_open_rules)
	_top_bar.settings_requested.connect(_open_settings)
	_top_bar.leave_requested.connect(func() -> void: leave_requested.emit())

	_left_rail.expanded_changed.connect(_on_left_rail_expanded_changed)
	_right_rail.expanded_changed.connect(_on_right_rail_expanded_changed)
	_rail_scrim.visible = false
	_sync_rail_insets()

	_right_rail.chat_message_submitted.connect(_on_chat_message_submitted)
	_right_rail.scoreboard_requested.connect(_open_scoreboard)
	_right_rail.export_requested.connect(_open_export_dialog)
	_spectator_bar = _hand_panel.get_spectator_bar()
	_spectator_bar.view_seat_requested.connect(func(seat: int) -> void:
		_send({ "action": "setSpectatorView", "seat": seat }))
	_spectator_bar.leave_requested.connect(func() -> void: leave_requested.emit())
	_spectator_policy_controls.policy_selected.connect(func(policy: String) -> void:
		_send({ "action": "setSpectatorPolicy", "policy": policy }))
	_spectator_policy_controls.leave_seat_requested.connect(func() -> void:
		_send({ "action": "leaveSeatToSpectate" }))

	_hand_panel.selection_changed.connect(_on_selection_changed)
	_hand_panel.preview_cancel_requested.connect(
		func() -> void: _send({ "action": "toggleAutoPlay", "enabled": false })
	)

	_table_board.action_requested.connect(_send)
	_table_board.gift_impact.connect(_play_voice.play_effect)
	_table_board.group_claim_requested.connect(func(group_id: String) -> void:
		_send({ "action": "claimLandlordGroup", "groupId": group_id }))
	_table_board.combo_choice_requested.connect(_send_play_with_key)
	_table_board.seat_right_clicked.connect(_on_seat_right_clicked)
	_table_board.scoreboard_requested.connect(_right_rail.select_scoreboard_tab)
	# 旧客户端仍可能发送 renameBot；服务端会拒绝，界面不再提供改名入口。
	_gift_popup.gift_selected.connect(_on_gift_selected)
	_gift_popup.avatar_change_requested.connect(_on_avatar_change_requested)
	_gift_popup.exchange_requested.connect(_on_exchange_requested)

	_modal_layer = _modal_component.get_layer()
	_modal_layer.visibility_changed.connect(func() -> void:
		if _modal_layer.is_visible_in_tree():
			_hand_panel.get_hand_view().end_drag_selection()
			_gift_popup.hide_popup()
			_table_board.hide_open_hand()
	)
	_modal_panel = _modal_component.get_panel()
	_modal_title = _modal_component.get_title_label()
	_modal_body = _modal_component.get_body()
	_modal_controller.replay_requested.connect(replay_requested.emit)
	_modal_controller.music_volume_changed.connect(music_volume_changed.emit)
	_modal_controller.setup(_modal_component, _export_dialog, _play_voice, _right_rail, _send)
	_gift_controller.setup(_gift_popup)
	_sync_play_mirror()
	_export_dialog.file_selected.connect(_save_export)
	set_process(true)


# ---------------------------------------------------------------------------
# 状态刷新与动作路由
# ---------------------------------------------------------------------------

func update_state(new_state: Dictionary) -> void:
	var scores_only := TableGiftController.scores_only(state, new_state)
	# GameClient 原地合并顶层补丁，保留上一帧的顶层引用供下次比较。
	state = TableMatchState.normalize_live(new_state)
	_request_local_archives_if_needed()
	_animate_spectator_view_change()
	_close_gift_if_invalid()
	if bool(state.get("historyReset", false)):
		_right_rail.reset_history()
	_right_rail.append_history(state.get("history", []))
	if scores_only:
		_table_board.refresh_scores(state)
		_refresh_resources()
		_gift_controller.refresh_open(state)
		return
	_table_board.hide_open_hand()

	_refresh_topbar()
	_refresh_resources()
	_gift_controller.refresh_open(state)
	_refresh_counter()
	_table_board.render_state(state, _seat_name, _player_name_by_id, _format_score)
	_refresh_hand()
	_refresh_chat()
	_refresh_test_panel()
	_refresh_preview()
	_refresh_actions()
	_refresh_spectator_ui()
	_refresh_export_button()
	_play_voice.sync_state(state)
	_maybe_auto_hint()


func _request_local_archives_if_needed() -> void:
	if str(state.get("phase", "")) != "ended":
		return
	var count := int(state.get("archiveCount", 0))
	var revision := int(state.get("archiveRevision", -1))
	var key := "%s:%d:%d" % [str(state.get("roomCode", "")), count, revision]
	if count <= 0 or key == _archive_request_key:
		return
	_archive_request_key = key
	_send({"action": "archives"})


func _animate_spectator_view_change() -> void:
	if not bool(state.get("isSpectator", false)):
		_last_spectator_view_seat = -1
		return
	var target_seat := int(state.get("spectatorViewSeat", -1))
	if target_seat < 0 or target_seat == _last_spectator_view_seat:
		return
	_last_spectator_view_seat = target_seat
	var tween := create_tween()
	tween.set_parallel(true)
	for node in [_table_board, _hand_panel]:
		if node == null:
			continue
		node.modulate.a = 0.72
		tween.tween_property(node, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func set_latency(ms: int) -> void:
	_latency_ms = ms
	_modal_controller.set_settings_latency(ms)


func set_status_line(text: String, is_error: bool = false) -> void:
	_hand_panel.set_tip(text, is_error)


func handle_event(event: String, data: Dictionary) -> void:
	if event == "gift" and is_visible_in_tree():
		_table_board.play_gift(data)
	elif event == "spectateRequest" and is_visible_in_tree():
		_show_spectate_request(data)
	elif event == "spectateApproved":
		set_status_line("观战申请已通过")
	elif event == "spectateDenied":
		set_status_line("观战申请被拒绝，5 分钟内不能再次申请", true)


func _show_spectate_request(data: Dictionary) -> void:
	var request_id := str(data.get("requestId", ""))
	if request_id.is_empty():
		return
	var dialog := ConfirmationDialog.new()
	dialog.title = "观战申请"
	dialog.dialog_text = "%s 申请观战本局，是否同意？" % str(data.get("spectatorName", "观众"))
	dialog.confirmed.connect(func() -> void:
		_send({"action": "approveSpectate", "requestId": request_id})
		dialog.queue_free()
	)
	dialog.canceled.connect(func() -> void:
		_send({"action": "denySpectate", "requestId": request_id})
		dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()


func handle_result(action: String, data: Dictionary) -> void:
	if action == "recommend":
		_apply_hint(data.get("recommendation"))

	elif action == "setTestConfig":
		set_status_line("测试配置已更新")
		_modal_controller.invalidate_settings_test_config()
	elif action == "archives":
		_modal_controller.handle_archives(data, state)
	elif action == "favoriteArchive" or action == "unfavoriteArchive":
		_modal_controller.handle_archives(data, state)
	elif action == "setSpectatorView":
		set_status_line("已切换观看视角")
	elif action == "exchangeResources":
		set_status_line("兑换成功")


func handle_error(action: String, message: String, details: Dictionary) -> void:
	if action in ["enableAiMatch", "setSpectatorView"] and message.contains("未知操作"):
		message = "当前服务器不支持该观战操作，请更新服务器后重试"
	set_status_line(message, true)

	if action == "play" and details.has("combos"):
		var combos: Array = _play_controller.recover_combo_choices(details, _hand_panel)
		_sync_play_mirror()
		_show_combo_choices(combos)


func _send(body: Dictionary) -> void:
	if bool(state.get("isReplay", false)):
		return
	if bool(state.get("isSpectator", false)) \
			and not bool(state.get("isReplay", false)):
		var action := str(body.get("action", ""))
		if action not in [
			"setSpectatorView",
			"archives",
			"favoriteArchive",
			"unfavoriteArchive",
			"toggleArchiveFavorite",
		]:
			return
	action_requested.emit(body)


func _send_hint() -> void:
	_play_controller.send_hint(state, _send)


## 返回已应用的提示序号；非出牌提示返回 -1。保留包装供现有 UI 测试调用。
func _apply_hint(hint) -> int:
	var result: Dictionary = _play_controller.apply_hint(hint, state)
	match str(result.get("selection", "none")):
		"select":
			_hand_panel.set_selection(result.get("cardIds", []))
			_play_controller.replace_selection(result.get("cardIds", []))
		"clear":
			_hand_panel.clear_selection()
			_play_controller.clear_selection()
	_sync_play_mirror()
	set_status_line(str(result.get("message", "")), bool(result.get("isError", false)))
	return int(result.get("appliedIndex", -1))


func _reset_hint_cursor_if_needed() -> void:
	_play_controller.reset_hint_cursor_if_needed(state)


func _hint_key() -> String:
	return _play_controller.hint_key(state)


func _show_open_hand(seat: int, seat_panel: Control) -> void:
	_table_board.show_open_hand(seat, seat_panel)


func _hide_open_hand() -> void:
	_table_board.hide_open_hand()


func _refresh_topbar() -> void:
	_top_bar.render_state(state, _format_score)


func _refresh_resources() -> void:
	var resources := _current_resources()
	_top_bar.render_resources(resources)
	_sync_local_resources(resources)


func _current_resources() -> Dictionary:
	var local_resources := OutOfMatchResourceStore.default_resources()
	if _resource_account_configured:
		local_resources = OutOfMatchResourceStore.load_resources(
			OutOfMatchResourceStore.resource_path(_resource_account)
		)
	if bool(state.get("isSpectator", false)) or bool(state.get("isReplay", false)):
		return local_resources
	var viewer_id := str(state.get("viewerId", ""))
	if viewer_id != "":
		for player in state.get("players", []):
			if typeof(player) == TYPE_DICTIONARY and str(player.get("id", "")) == viewer_id:
				return {
					"beans": maxi(0, int(player.get("beans", local_resources.get("beans", 0)))),
					"charm": maxi(0, int(player.get("charm", local_resources.get("charm", 0)))),
				}
	return local_resources


func _sync_local_resources(resources: Dictionary) -> void:
	if not _resource_account_configured:
		return
	if bool(state.get("isSpectator", false)) or bool(state.get("isReplay", false)):
		return
	var normalized := {
		"beans": maxi(0, int(resources.get("beans", 0))),
		"charm": maxi(0, int(resources.get("charm", 0))),
	}
	if normalized == _last_synced_resources:
		return
	_last_synced_resources = normalized
	OutOfMatchResourceStore.save_resources(
		normalized,
		OutOfMatchResourceStore.resource_path(_resource_account)
	)


func _refresh_counter() -> void:
	var decks := int((state.get("mode", {}) as Dictionary).get("deckCount", 1))
	_left_rail.render_counter(state.get("playedCounts", {}), decks, state.get("yourHand", []))


func _refresh_hand() -> void:
	var hand: Array = state.get("yourHand", [])
	var live_spectator := bool(state.get("isSpectator", false)) \
		and not bool(state.get("isReplay", false))
	_hand_panel.set_spectator_mode(live_spectator)
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	_hand_panel.set_cards(
		hand,
		my_turn and str(state.get("phase", "")) == "playing" and not bool(state.get("isSpectator", false))
	)


func _refresh_chat() -> void:
	_right_rail.render_chat(state.get("chatMessages", []))
	_right_rail.set_chat_enabled(bool(state.get("canChat", true)))


func _refresh_test_panel() -> void:
	_modal_controller.render_settings_test_config(state)


func _refresh_preview() -> void:
	_hand_panel.sync_preview(state)


func _refresh_spectator_ui() -> void:
	_spectator_bar.render_state(state)
	_spectator_policy_controls.render_state(state)


func _refresh_actions() -> void:
	_hand_panel.render_actions(
		state,
		_selected_ids,
		_seat_name,
		_send,
		_send_hint,
		_send_play,
		func() -> void: _hand_panel.clear_selection(),
		_toggle_button,
		experimental_ai
	)


func _show_combo_choices(combos: Array) -> void:
	_table_board.show_combo_choices(combos)


func _send_play() -> void:
	_play_controller.send_play(state, _send)
	_combo_box_clear()
	_hand_panel.clear_selection()
	_play_controller.clear_selection()
	_sync_play_mirror()


func _send_play_with_key(key: String) -> void:
	if not _play_controller.send_play_with_key(key, _send):
		return
	_combo_box_clear()
	_hand_panel.clear_selection()
	_play_controller.clear_selection()
	_sync_play_mirror()


func _combo_box_clear() -> void:
	_table_board.clear_combo_choices()


func _on_chat_message_submitted(text: String) -> void:
	_send({ "action": "chat", "text": text })


func _on_selection_changed(ids: Array) -> void:
	_play_controller.replace_selection(ids)
	_sync_play_mirror()
	_hand_panel.refresh_play_button(_selected_ids)


func _process(delta: float) -> void:
	if _hand_panel != null:
		_hand_panel.update_preview_countdown()
	if _table_board != null:
		_table_board.update_countdowns(delta)


func _toggle_button(title: String, is_on: bool, action: String) -> Button:
	var button := UiTheme.make_table_button(
		"%s：%s" % [title, "开" if is_on else "关"],
		"primary" if is_on else "outline"
	)
	button.pressed.connect(func() -> void: _send({ "action": action, "enabled": not is_on }))
	return button


## 右键玩家头像：交给送礼控制器校验并打开紧凑信息与送礼浮层。
func _on_seat_right_clicked(target_seat: int, anchor: Vector2) -> void:
	if bool(state.get("isReplay", false)):
		replay_view_requested.emit(target_seat)
		set_status_line("正在切换到 %s 的视角" % _seat_name(target_seat))
		return
	_gift_controller.open_for_seat(state, target_seat, anchor, set_status_line)


func _on_avatar_change_requested(target_seat: int) -> void:
	var viewer_id := str(state.get("viewerId", ""))
	for player in state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		if int(player.get("seat", -1)) != target_seat:
			continue
		if viewer_id == "" or str(player.get("id", "")) != viewer_id \
				or not bool(state.get("canChangeAvatar", false)):
			return
		var use_witch := not ComboEffectModel.is_demon_princess(player)
		ArtAssetStore.set_avatar_mode(AvatarPreference.WITCH if use_witch else AvatarPreference.PROFILE)
		_send({"action": "setAvatar", "isDemonPrincess": use_witch})
		return


func _close_gift_if_invalid() -> void:
	_gift_controller.close_if_invalid(state)


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_ESCAPE and (_modal_layer == null or not _modal_layer.visible):
		if _left_rail.is_expanded() or _right_rail.is_expanded():
			_rail_collapse_pending = false
			_collapse_rails()
			get_viewport().set_input_as_handled()
		return

	if not (event is InputEventMouseButton) \
			or event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		return
	var mouse_event := event as InputEventMouseButton
	if _table_board == null or _gift_popup == null:
		return
	if _modal_layer != null and _modal_layer.visible:
		return
	var point := mouse_event.position
	if mouse_event.button_index == MOUSE_BUTTON_LEFT:
		if not mouse_event.pressed:
			if not _rail_collapse_pending:
				return
			_rail_collapse_pending = false
			var rail_rect: Rect2 = _left_rail.get_global_rect() if _left_rail.is_expanded() \
				else _right_rail.get_global_rect()
			if not rail_rect.has_point(point):
				call_deferred("_collapse_rails")
			return
		if _left_rail.is_expanded() or _right_rail.is_expanded():
			var rail_rect: Rect2 = _left_rail.get_global_rect() if _left_rail.is_expanded() \
				else _right_rail.get_global_rect()
			if rail_rect.has_point(point):
				_rail_collapse_pending = false
				return
			# 松开前不重排席位，否则“踢”按钮会在按下与松开之间移走而丢失 pressed。
			_rail_collapse_pending = true
			return
		_rail_collapse_pending = false
		# 浮层外左键由其自身关闭，不让同一次点击又命中头像并重新打开。
		if _gift_popup.is_open() or _gift_popup.was_closed_this_frame():
			return
		var owner_seat := _avatar_seat_at_point(point)
		if owner_seat < 0:
			return
		var owner_player := _player_at_seat(owner_seat)
		if owner_player.is_empty() or str(owner_player.get("id", "")) != str(state.get("viewerId", "")) \
				or not bool(state.get("canChangeAvatar", false)):
			return
		var owner_avatar := _avatar_at_seat(owner_seat)
		if owner_avatar == null:
			return
		var owner_anchor := owner_avatar.global_position + Vector2(owner_avatar.size.x, owner_avatar.size.y * 0.5)
		_on_seat_right_clicked(owner_seat, owner_anchor)
		get_viewport().set_input_as_handled()
		return

	if not mouse_event.pressed:
		return
	# 席位卡片内可能有“换位/踢出”等按钮，右键由牌桌统一命中头像区域。
	if _gift_popup.is_open() \
			and _gift_popup.get_panel().get_global_rect().has_point(point):
		return
	var seat := _avatar_seat_at_point(point)
	if seat < 0:
		if _gift_popup.is_open():
			_gift_popup.hide_popup()
		return
	var avatar := _avatar_at_seat(seat)
	if avatar == null:
		return
	var anchor := avatar.global_position + Vector2(avatar.size.x, avatar.size.y * 0.5)
	_on_seat_right_clicked(seat, anchor)
	get_viewport().set_input_as_handled()


func _avatar_seat_at_point(point: Vector2) -> int:
	var seat: int = int(_table_board.seat_at_global_point(point))
	if seat < 0:
		return -1
	var avatar := _avatar_at_seat(seat)
	if avatar == null or not avatar.get_global_rect().has_point(point):
		return -1
	return seat


func _avatar_at_seat(seat: int) -> Control:
	var seat_panel: Control = _table_board.get_seat_panel(seat)
	if seat_panel == null:
		return null
	return seat_panel.get_meta("avatar", null) as Control


func _player_at_seat(seat: int) -> Dictionary:
	for player in state.get("players", []):
		if typeof(player) == TYPE_DICTIONARY and int(player.get("seat", -1)) == seat:
			return player
	return {}


func _on_exchange_requested(direction: String, amount: int) -> void:
	_send({ "action": "exchangeResources", "direction": direction, "amount": amount })


func _on_gift_selected(target_seat: int, item_id: String) -> void:
	_gift_controller.handle_gift_selected(target_seat, item_id, _send)

func _seat_name(seat: int) -> String:
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == seat:
			return str(player.get("name", "座位 %d" % (seat + 1)))
	return "座位 %d" % (seat + 1)


func _player_name_by_id(player_id: String) -> String:
	for player in state.get("players", []):
		if str(player.get("id", "")) == player_id:
			return str(player.get("name", player_id))
	return player_id


static func _format_score(value) -> String:
	return TableNumberFormat.format_score(value)


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


# ---------------------------------------------------------------------------
# 兼容接口（测试与旧调用方）
# ---------------------------------------------------------------------------

func get_top_bar():
	return _top_bar


func get_table_board():
	return _table_board


func get_rail_scrim() -> ColorRect:
	return _rail_scrim


func get_left_rail():
	return _left_rail


func get_right_rail():
	return _right_rail


func get_spectator_bar():
	return _spectator_bar


func get_spectator_policy_controls():
	return _spectator_policy_controls


func get_hand_panel():
	return _hand_panel


func get_gift_popup():
	return _gift_popup


func set_resource_account(account: String) -> void:
	_resource_account = account.strip_edges()
	_resource_account_configured = true
	_last_synced_resources = {}
	_gift_controller.set_resource_account(_resource_account)
	_refresh_resources()


func get_play_voice():
	return _play_voice


static func bomb_signature_of(room_state: Dictionary) -> String:
	return TableBoard.bomb_signature_of(room_state)


func _open_modal(title_text: String, mode: String) -> VBoxContainer:
	return _modal_component.open(title_text, mode)


func _close_modal() -> void:
	close_modal()

# ---------------------------------------------------------------------------
# 规则说明
# ---------------------------------------------------------------------------

func _open_rules() -> void:
	_modal_controller.open_rules(state)


static func rules_sections(room_state: Dictionary) -> Array:
	return RulesModel.build_sections(room_state)

# ---------------------------------------------------------------------------
# 计分榜
# ---------------------------------------------------------------------------

func _open_scoreboard() -> void:
	_modal_controller.open_scoreboard(state, _send)


func _render_scoreboard() -> void:
	_modal_controller.render_scoreboard(state)


static func archive_player_key(player: Dictionary) -> String:
	return ScoreboardModel.archive_player_key(player)


static func scoreboard_players(archives: Array, room_players: Array) -> Array:
	return ScoreboardModel.scoreboard_players(archives, room_players)


static func archive_delta_for(archive: Dictionary, player: Dictionary) -> Variant:
	return ScoreboardModel.archive_delta_for(archive, player)

# ---------------------------------------------------------------------------
# 对局记录导出
# ---------------------------------------------------------------------------

func _open_settings() -> void:
	_open_settings_for(_modal_component, state, _latency_ms)


func open_lobby_settings(layer: Control) -> void:
	_open_settings_for(layer, {}, -1)


func _open_settings_for(layer: Control, room_state: Dictionary, latency_ms: int) -> void:
	_modal_controller.open_settings(
		layer,
		latency_ms,
		room_state,
		_auto_hint_enabled,
		_on_auto_hint_changed,
		_on_test_config_submitted,
		appearance_changed.emit,
		_on_replay_limit_changed,
		_on_show_hand_to_spectators_changed,
		_on_avatar_mode_changed.bind(not room_state.is_empty()),
		_table_board.refresh_seat_layout
	)


func _on_avatar_mode_changed(mode: String, from_room: bool) -> void:
	if from_room and str(state.get("viewerRole", "")) == "player" and not bool(state.get("isReplay", false)):
		_send({"action": "setAvatar", "avatarMode": mode})


func _on_replay_limit_changed(limit: int) -> void:
	set_status_line("本地牌谱将保留最近 %d 局" % limit)


func _on_show_hand_to_spectators_changed(enabled: bool) -> void:
	_send({ "action": "setShowHandToSpectators", "enabled": enabled })


func close_modal() -> void:
	_modal_component.close()


func _open_export_dialog() -> void:
	_modal_controller.open_export_dialog(state, set_status_line)


func _save_export(path: String) -> void:
	_modal_controller.save_export(path, state, _current_export_events(), set_status_line)


func build_export_text() -> String:
	return _modal_controller.build_export_text(state, _current_export_events())


func export_filename() -> String:
	return _modal_controller.export_filename(state)


static func export_timestamp() -> String:
	return TableExportModel.export_timestamp()


static func export_mode_text(room_state: Dictionary) -> String:
	return TableExportModel.export_mode_text(room_state)


static func export_round_events(room_state: Dictionary) -> Array:
	return TableExportModel.export_round_events(room_state)


## state.history 只是增量游标，导出必须使用界面自己累积的完整事件流。
func _current_export_events() -> Array:
	return _modal_controller.current_export_events(state, _right_rail.get_history_entries())


static func history_event_text(entry: Dictionary) -> String:
	return TableExportModel.history_event_text(entry)


static func setup_event_lines(event: Dictionary) -> PackedStringArray:
	return TableExportModel.setup_event_lines(event)


static func ai_preference_event_text(event: Dictionary) -> String:
	return TableExportModel.ai_preference_event_text(event)


static func cards_display_text(cards) -> String:
	return TableExportModel.cards_display_text(cards)


static func _suit_order_of(card) -> int:
	return TableExportModel.suit_order_of(card)

static func hand_inspect_entries(room_state: Dictionary) -> Array:
	return TableHandInspectModel.build(room_state)


func _on_auto_hint_changed(enabled: bool) -> void:
	_auto_hint_enabled = enabled
	if enabled:
		_maybe_auto_hint()


func _on_test_config_submitted(config: Dictionary) -> void:
	_send({ "action": "setTestConfig", "config": config })


func apply_art_assets() -> void:
	theme = UiTheme.make_theme()
	get_window().content_scale_factor = ArtAssetStore.ui_scale_percent() / 100.0
	_background.texture = ArtAssetStore.get_texture("background", _default_background)
	for node in _all_descendants(self):
		if node.has_method("art_assets_changed"):
			node.art_assets_changed()
		elif node is CanvasItem:
			node.theme = theme
	if not state.is_empty():
		_table_board.render_state(state, _seat_name, _player_name_by_id, _format_score)
		_refresh_hand()


func _all_descendants(root: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in root.get_children():
		result.append(child)
		result.append_array(_all_descendants(child))
	return result


func _maybe_auto_hint() -> void:
	if state.get("isSpectator", false):
		return
	_play_controller.maybe_auto_hint(state, _auto_hint_enabled, _send)


func _on_left_rail_expanded_changed(expanded: bool) -> void:
	_rail_collapse_pending = false
	if expanded and _right_rail.is_expanded():
		_right_rail.set_expanded(false)
	_sync_rail_scrim()
	_sync_rail_insets()


func _on_right_rail_expanded_changed(expanded: bool) -> void:
	_rail_collapse_pending = false
	if expanded and _left_rail.is_expanded():
		_left_rail.set_expanded(false)
	_sync_rail_scrim()
	_sync_rail_insets()


# 侧栏是纯覆盖层，始终保留折叠把手所需的安全边距；展开时不改席位布局。
func _sync_rail_insets() -> void:
	if _table_board == null:
		return
	_table_board.set_rail_insets(
		RoundTableLayout.COLLAPSED_RAIL_INSET,
		RoundTableLayout.COLLAPSED_RAIL_INSET
	)


func _sync_rail_scrim() -> void:
	if _rail_scrim != null:
		_rail_scrim.visible = _left_rail.is_expanded() or _right_rail.is_expanded()


func _collapse_rails() -> void:
	_rail_collapse_pending = false
	if _left_rail.is_expanded():
		_left_rail.set_expanded(false)
	if _right_rail.is_expanded():
		_right_rail.set_expanded(false)
	_sync_rail_scrim()
	_sync_rail_insets()


func _sync_play_mirror() -> void:
	_selected_ids = _play_controller.selected_ids.duplicate()


func _refresh_export_button() -> void:
	var ended := str(state.get("phase", "")) == "ended" \
		and typeof(state.get("settlement")) == TYPE_DICTIONARY
	_right_rail.set_scoreboard_export_enabled(ended)


static func _all_same_number(values: Array) -> bool:
	return RulesModel.all_same_number(values)
