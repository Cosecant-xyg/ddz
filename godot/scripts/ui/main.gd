extends Control
## 客户端入口：大厅 ↔ 牌桌切换，持有网络客户端与可选的“本机开服”服务器。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const GameClient = preload("res://scripts/net/game_client.gd")
const LocalServerHost = preload("res://scripts/net/local_server_host.gd")
const ClientIdentityStore = preload("res://scripts/ui/client_identity_store.gd")
const LaunchArgs = preload("res://scripts/core/launch_args.gd")
const ReplayModal = preload("res://scripts/ui/components/replay_modal.gd")
const TableMatchState = preload("res://scripts/ui/table_match_state.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const OutOfMatchResourceStore = preload("res://scripts/ui/out_of_match_resource_store.gd")

const PAGE_TRANSITION_SECONDS := 0.24
const DEFAULT_PORT := 27960
const DEFAULT_HOST := "127.0.0.1"

var client: Node
var house_client: Node
var local_server: Node = null
@onready var lobby: Control = $Lobby
@onready var _lobby_settings = $LobbySettings
@onready var _music_player: AudioStreamPlayer = $MusicPlayer
@onready var table_screen: Control = $TableScreen
var _ping_timer: Timer
var _leave_timer: Timer
var _join_timer: Timer
var _player_name := ""
var _player_id := ""
var _session_token := ""
var _viewer_id := ""
var _spectator_waiting := false
var _last_host := DEFAULT_HOST
var _last_port := DEFAULT_PORT
var _launch_args: Dictionary = {}
var _identity_account := ""
var _house_scope_enabled := false
var _house_id := ""
var _replay_overlay: Control = null
var _replay_archive: Dictionary = {}
var _live_state: Dictionary = {}
var _replay_step := 0
var _replay_viewer_seat := -1
var _page_transition: Tween
var _transition_resources: Control
var _transition_target: Control
var _transition_content: Control


func _ready() -> void:
	_launch_args = LaunchArgs.parse(OS.get_cmdline_user_args())
	if bool(_launch_args.get("server", false)):
		_start_dedicated_server(
			int(_launch_args.get("port", DEFAULT_PORT)),
			str(_launch_args.get("computeMode", "server")),
			str(_launch_args.get("serverData", "")),
		)
		return
	_music_player.finished.connect(_restart_music)
	_apply_appearance(false)
	_identity_account = str(_launch_args.get("account", ""))
	_load_identity()

	client = GameClient.new()
	add_child(client)
	client.connected_to_server.connect(_on_connected)
	client.connection_failed.connect(_on_connect_failed)
	client.disconnected_from_server.connect(_on_disconnected)
	client.joined.connect(_on_joined)
	client.state_updated.connect(_on_state)
	client.event_received.connect(_on_client_event)
	client.action_result.connect(_on_action_result)
	client.action_error.connect(_on_action_error)
	client.kicked.connect(_on_kicked)
	client.left_room.connect(_on_left)
	client.latency_updated.connect(_on_latency)
	client.server_error.connect(_on_server_error)
	client.house_result.connect(func(action: String, result: Dictionary) -> void: lobby.handle_house_result(action, result))
	client.house_error.connect(func(action: String, message: String) -> void: lobby.handle_house_error(action, message))
	client.reconnect_started.connect(_on_reconnect_started)
	client.reconnected.connect(_on_reconnected)
	client.reconnect_failed.connect(_on_reconnect_failed)

	lobby.replay_requested.connect(open_replay_archive)
	table_screen.replay_requested.connect(open_replay_archive)
	lobby.submitted.connect(_on_lobby_submit)
	lobby.settings_requested.connect(_open_lobby_settings)
	lobby.house_scope_changed.connect(_on_house_scope_changed)
	lobby.house_server_request.connect(_on_house_server_request)
	house_client = GameClient.new()
	add_child(house_client)
	house_client.connected_to_server.connect(_flush_house_requests)
	house_client.connection_failed.connect(_on_house_connection_failed)
	house_client.disconnected_from_server.connect(
		func() -> void: _on_house_connection_failed("与牌室服务器的连接已断开。")
	)
	house_client.house_result.connect(func(action: String, result: Dictionary) -> void: lobby.handle_house_result(action, result))
	house_client.house_error.connect(func(action: String, message: String) -> void: lobby.handle_house_error(action, message))
	lobby.restore_saved_house_login()

	table_screen.action_requested.connect(func(body: Dictionary) -> void: client.send_action(body))
	table_screen.appearance_changed.connect(_apply_appearance)
	table_screen.music_volume_changed.connect(_apply_music_volume)
	table_screen.leave_requested.connect(_on_leave_pressed)
	table_screen.replay_view_requested.connect(_on_replay_viewer_changed)

	_ping_timer = Timer.new()
	_ping_timer.wait_time = 2.0
	_ping_timer.autostart = true
	_ping_timer.timeout.connect(_ping_if_connected)
	add_child(_ping_timer)

	_join_timer = Timer.new()
	_join_timer.one_shot = true
	_join_timer.wait_time = GameClient.RECONNECT_TIMEOUT_MS / 1000.0
	_join_timer.timeout.connect(func() -> void:
		client.disconnect_from()
		lobby.set_status("连接 %s:%d 超时，请检查服务器地址和端口，或选择本机开服并加入" % [_last_host, _last_port], true)
	)
	add_child(_join_timer)

	_leave_timer = Timer.new()
	_leave_timer.one_shot = true
	_leave_timer.wait_time = 2.0
	_leave_timer.timeout.connect(_force_back_to_lobby)
	add_child(_leave_timer)

	lobby.prefill(_player_name, "", _last_host, _last_port)
	lobby.set_resource_account(_identity_account)
	table_screen.set_resource_account(_identity_account)
	_apply_launch_args()


func _open_lobby_settings() -> void:
	table_screen.open_lobby_settings(_lobby_settings)


func open_replay_archive(archive: Dictionary) -> void:
	if archive.is_empty() or not _replay_archive.is_empty():
		return
	_live_state = table_screen.state if table_screen.visible else {}
	table_screen.close_modal()
	table_screen._collapse_rails()
	_replay_archive = TableMatchState.prepare_archive(archive)
	_replay_step = 0
	_replay_viewer_seat = _first_archive_seat(archive)
	_show_table(true)
	var overlay := ReplayModal.new()
	overlay.name = "ReplayControls"
	overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	overlay.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	overlay.custom_minimum_size = Vector2(0, 58)
	overlay.theme = UiTheme.make_theme()
	overlay.close_requested.connect(close_replay_archive)
	overlay.step_changed.connect(_on_replay_step_changed)
	overlay.viewer_changed.connect(_on_replay_viewer_changed)
	var root_box := table_screen.get_node("PageMargin/Root") as VBoxContainer
	root_box.add_child(overlay)
	root_box.move_child(overlay, root_box.get_node("HandPanel").get_index())
	_replay_overlay = overlay
	overlay.render_controls(_replay_archive)


func close_replay_archive() -> void:
	if _replay_archive.is_empty():
		return
	table_screen.close_modal()
	table_screen._collapse_rails()
	if is_instance_valid(_replay_overlay):
		_replay_overlay.hide()
		_replay_overlay.queue_free()
	_replay_overlay = null
	_replay_archive = {}
	_replay_step = 0
	_replay_viewer_seat = -1
	_show_table(not _live_state.is_empty())
	if table_screen.visible:
		table_screen.update_state(_live_state)
	else:
		table_screen.state = {}
	_live_state = {}


func _first_archive_seat(archive: Dictionary) -> int:
	for player in archive.get("players", []):
		if typeof(player) == TYPE_DICTIONARY:
			return int(player.get("seat", -1))
	return -1


func _on_replay_step_changed(step: int) -> void:
	_replay_step = step
	if not _replay_archive.is_empty():
		table_screen.update_state(TableMatchState.from_archive(_replay_archive, _replay_step, _replay_viewer_seat))


func _on_replay_viewer_changed(seat: int) -> void:
	_replay_viewer_seat = seat
	if is_instance_valid(_replay_overlay):
		_replay_overlay.select_seat(seat)
	if not _replay_archive.is_empty():
		table_screen.update_state(TableMatchState.from_archive(_replay_archive, _replay_step, _replay_viewer_seat))


func _on_house_scope_changed(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id


func _on_house_server_request(action: String, body: Dictionary) -> void:
	var endpoint: Dictionary = lobby.house_server_endpoint()
	if endpoint == _house_client_endpoint and house_client.connection != null:
		if not house_client.send_house_request(action, body):
			_house_request_queue.append({"action": action, "body": body})
		return
	_house_request_queue.clear()
	var error: Error = house_client.connect_service(str(endpoint.get("host", DEFAULT_HOST)), int(endpoint.get("port", DEFAULT_PORT)))
	if error != OK:
		lobby.handle_house_error(action, "无法连接牌室服务器：%s" % error_string(error))
		return
	_house_client_endpoint = endpoint
	_house_request_queue.append({"action": action, "body": body})


var _house_client_endpoint: Dictionary = {}
var _house_request_queue: Array[Dictionary] = []


func _on_house_connection_failed(message: String) -> void:
	_house_client_endpoint.clear()
	_house_request_queue.clear()
	lobby.handle_house_error("connection", message)


func _flush_house_requests() -> void:
	var pending := _house_request_queue.duplicate(true)
	_house_request_queue.clear()
	for request in pending:
		house_client.send_house_request(str(request.get("action", "")), request.get("body", {}))


func _apply_appearance(refresh_assets: bool) -> void:
	# 主题、控件颜色和字体缩放由各场景及其子场景一并应用。
	lobby.apply_art_assets()
	table_screen.apply_art_assets()
	theme = lobby.theme
	_sync_music()


func _apply_music_volume(percent: int) -> void:
	_music_player.volume_db = AudioSettingsStore.volume_db_from_percent(percent)


func _sync_music() -> void:
	_apply_music_volume(AudioSettingsStore.load_music_percent())
	var stream := ArtAssetStore.load_music() if ArtAssetStore.music_enabled() else null
	if _music_player.stream != stream:
		_music_player.stop()
		_music_player.stream = stream
	_restart_music()


func _restart_music() -> void:
	if DisplayServer.get_name() != "headless" and _music_player.stream != null and not _music_player.playing:
		_music_player.play()


# ---------------------------------------------------------------------------
# 大厅
# ---------------------------------------------------------------------------

func _on_lobby_submit(body: Dictionary, host_local: bool) -> void:
	_join_timer.stop()
	_player_name = str(body.get("name", "玩家"))
	_last_host = str(body.get("host", DEFAULT_HOST))
	_last_port = int(body.get("port", DEFAULT_PORT))
	var watch := bool(body.get("watch", false))
	if watch:
		host_local = false
		_viewer_id = _stable_viewer_id()
	else:
		_save_identity()

	if host_local:
		var error := _ensure_local_server(_last_port)
		if error != OK:
			lobby.set_status("本机开服失败（端口 %d 可能被占用）：%s" % [_last_port, error_string(error)], true)
			return
		_last_host = "127.0.0.1"

	table_screen.experimental_ai = body.get("experimentalAI", [])
	_show_table(false, false)
	var connect_error: Error
	var profile_token: String = lobby.house_profile_token_for(_last_host, _last_port)
	if watch:
		var watch_body := {
			"roomCode": str(body.get("roomCode", "")),
			"name": _player_name,
			"playerId": _viewer_id,
			"scope": str(body.get("scope", "standalone")),
			"houseId": str(body.get("houseId", "")),
		}
		if not profile_token.is_empty():
			watch_body["houseSessionToken"] = profile_token
		connect_error = client.connect_watch(_last_host, _last_port, watch_body)
	else:
		var resources := OutOfMatchResourceStore.load_resources(
			OutOfMatchResourceStore.resource_path(_identity_account)
		)
		var join_body := {
			"roomCode": str(body.get("roomCode", "")),
			"name": _player_name,
			"playerId": _player_id,
			"sessionToken": _session_token,
			"avatarMode": ArtAssetStore.avatar_mode(),
			"mode": str(body.get("mode", "classic3")),
			"testMode": bool(body.get("testMode", false)),
			"debug": bool(body.get("debug", false)),
			"scope": str(body.get("scope", "standalone")),
			"houseId": str(body.get("houseId", "")),
			"charm": int(resources.get("charm", 0)),
			"beans": int(resources.get("beans", 0)),
		}
		if not profile_token.is_empty():
			join_body["houseSessionToken"] = profile_token
		connect_error = client.connect_to(_last_host, _last_port, join_body)
	if connect_error != OK:
		lobby.set_status("无法连接 %s:%d：%s" % [_last_host, _last_port, error_string(connect_error)], true)
		return
	_join_timer.start()
	lobby.set_status("正在连接 %s:%d ……" % [_last_host, _last_port])


func _stable_viewer_id() -> String:
	if _viewer_id != "":
		return _viewer_id
	_viewer_id = "watch_%s" % str(Time.get_ticks_usec() ^ randi())
	return _viewer_id


func _ensure_local_server(port: int) -> Error:
	var result := LocalServerHost.replace(self, local_server, port)
	local_server = result.get("server")
	return int(result.get("error", FAILED))

## --server[=端口]：只跑 ENet 服务器，不建客户端、不进大厅（配合 --headless 无窗口运行）。
func _start_dedicated_server(port: int, compute_mode: String = "server", storage_path: String = "") -> void:
	lobby.visible = false
	table_screen.visible = false
	if DisplayServer.get_name() != "headless":
		get_window().title = "斗地主专用服务器 - UDP %d" % port
	var result := LocalServerHost.replace(self, local_server, port)
	local_server = result.get("server")
	if local_server != null and local_server.has_method("set_compute_mode"):
		local_server.set_compute_mode(1 if compute_mode == "assisted" else 0)
	if local_server != null and local_server.has_method("configure_storage") and storage_path != "":
		local_server.configure_storage(storage_path)
	var error := int(result.get("error", FAILED))
	if error != OK:
		printerr("专用服务器启动失败（端口 %d 可能被占用）：%s" % [port, error_string(error)])
		if DisplayServer.get_name() == "headless":
			get_tree().quit(1)
		else:
			lobby.visible = true
			lobby.set_status("专用服务器启动失败：端口 %d 被占用（%s）" % [port, error_string(error)], true)
		return
	print("斗地主专用服务器已启动：UDP %d（Ctrl+C 或关闭窗口退出）" % port)

func _apply_launch_args() -> void:
	var args := _launch_args
	var error_text := str(args.get("error", ""))
	if error_text != "":
		lobby.set_status("启动参数有误：%s" % error_text, true)
		return
	if str(args.get("name", "")) != "":
		_player_name = str(args["name"])
	lobby.prefill(_player_name, str(args.get("roomCode", "")), str(args.get("host", "")), int(args.get("port", 0)))
	if not bool(args.get("auto", false)):
		return
	_on_lobby_submit({
		"host": str(args.get("host", DEFAULT_HOST)),
		"port": int(args.get("port", DEFAULT_PORT)),
		"name": _player_name if _player_name != "" else "玩家",
		"roomCode": str(args.get("roomCode", "")),
		"mode": str(args.get("mode", "classic3")),
		"testMode": bool(args.get("testMode", false)),
		"debug": bool(args.get("debug", false)),
		"watch": bool(args.get("watch", false)),
	}, false if bool(args.get("watch", false)) else bool(args.get("host_local", false)))


func _on_connected() -> void:
	lobby.set_status("已连接，正在加入房间……")


func _on_connect_failed(reason: String) -> void:
	_join_timer.stop()
	lobby.set_status(reason, true)


func _on_disconnected() -> void:
	if table_screen.visible and not client.reconnecting:
		_back_to_lobby("与服务器的连接已断开", true)


func _on_reconnect_started(attempt: int) -> void:
	if table_screen.visible:
		table_screen.set_status_line("与服务器断开，正在自动重连（第 %d 次）……" % attempt, true)


func _on_reconnected() -> void:
	if table_screen.visible:
		table_screen.set_status_line("已重新连接", false)


func _on_reconnect_failed(reason: String) -> void:
	_back_to_lobby(reason, true)


func _on_client_event(event: String, data: Dictionary) -> void:
	match event:
		"spectateApproved":
			_spectator_waiting = false
			_join_timer.stop()
			lobby.set_status("观战申请已通过，正在进入房间……")
			return
		"spectateDenied":
			leave_spectator_connection(
				"观战申请被拒绝，5 分钟内不能再次申请", true
			)
			return
		"spectateExpired":
			leave_spectator_connection("观战申请已过期，请重新申请", true)
			return
		"hostLeft":
			leave_spectator_connection("房主已离开，房间已关闭", true)
			return
	table_screen.handle_event(event, data)


func leave_spectator_connection(message: String, is_error: bool) -> void:
	_leave_timer.stop()
	_spectator_waiting = false
	client.disconnect_from()
	_back_to_lobby(message, is_error)


func _on_joined(payload: Dictionary) -> void:
	_join_timer.stop()
	close_replay_archive()
	var room_code := str(payload.get("roomCode", ""))
	var role := str(payload.get("viewerRole", "player"))
	var pending := role == "pending_spectator" or bool(payload.get("spectatorPending", false))
	var approved_watch := bool(payload.get("spectator", false)) and not pending
	if role == "player":
		_live_state = {}
		_player_id = str(payload.get("playerId", _player_id))
		_session_token = str(payload.get("sessionToken", _session_token))
		_save_identity()
		_lobby_settings.close()
		_show_table(true)
		table_screen.update_state(payload.get("state", {}))
		table_screen.set_status_line("")
		return
	if pending:
		_spectator_waiting = true
		_live_state = {}
		_show_table(false)
		lobby.set_status("已申请观战房间 %s，等待房内玩家同意" % room_code)
		return
	if approved_watch:
		_spectator_waiting = false
		_viewer_id = str(payload.get("viewerId", _viewer_id))
		_live_state = {}
		_lobby_settings.close()
		_show_table(true)
		table_screen.update_state(payload.get("state", {}))
		table_screen.set_status_line("")


func _on_state(state: Dictionary) -> void:
	if not _replay_archive.is_empty():
		_live_state = state
		return
	if bool(state.get("spectatorPending", false)) or str(state.get("viewerRole", "")) == "pending_spectator":
		_spectator_waiting = true
		lobby.set_status("已申请观战房间 %s，等待房内玩家同意" % str(state.get("roomCode", "")))
		return
	if not table_screen.visible:
		if str(state.get("viewerRole", "")) == "spectator" or bool(state.get("isSpectator", false)):
			_spectator_waiting = false
			_lobby_settings.close()
			_show_table(true)
			_live_state = {}
		else:
			return
	table_screen.update_state(state)


func _on_action_result(action: String, data: Dictionary) -> void:
	table_screen.handle_result(action, data)


func _on_action_error(action: String, message: String, details: Dictionary) -> void:
	table_screen.handle_error(action, message, details)


func _on_server_error(message: String, _status_code: int, action: String) -> void:
	if not table_screen.visible:
		_join_timer.stop()
		lobby.set_status(message, true)
	elif action == "":
		table_screen.set_status_line(message, true)


func _on_kicked(message: String) -> void:
	client.disconnect_from()
	_back_to_lobby(message, true)


func _on_left() -> void:
	_leave_timer.stop()
	client.disconnect_from()
	_back_to_lobby("已退出房间", false)


func _on_latency(ms: int) -> void:
	if table_screen.visible:
		table_screen.set_latency(ms)


func _on_leave_pressed() -> void:
	if not _replay_archive.is_empty():
		close_replay_archive()
		return
	_leave_timer.start()
	client.leave()


func _force_back_to_lobby() -> void:
	client.disconnect_from()
	_back_to_lobby("已退出房间", false)


func _back_to_lobby(message: String, is_error: bool) -> void:
	_live_state = {}
	close_replay_archive()
	table_screen.close_modal()
	_show_table(false)
	table_screen.get_play_voice().reset_session()
	lobby.refresh_resources()
	lobby.set_status(message, is_error)
	if local_server != null:
		local_server.stop()


func _show_table(show_table: bool, animate: bool = true) -> void:
	var incoming: Control = table_screen if show_table else lobby
	var outgoing: Control = lobby if show_table else table_screen
	if incoming.visible and not outgoing.visible and animate:
		return
	var source: Control = lobby.get_resource_bar() if show_table else table_screen.get_top_bar().get_resource_bar()
	var target: Control = table_screen.get_top_bar().get_resource_bar() if show_table else lobby.get_resource_bar()
	var previous_rect := source.get_global_rect()
	if is_instance_valid(_transition_resources):
		# A quick reversal starts from the animated position on screen.
		previous_rect = Rect2(_transition_resources.global_position, _transition_resources.size * _transition_resources.scale)
	_finish_page_transition()
	var smooth := animate and DisplayServer.get_name() != "headless" and source.is_visible_in_tree() \
		and previous_rect.has_area()
	if smooth:
		# Keep real pages and network state synchronous. Only the flying copy draws over them.
		var copy := source.duplicate(0) as Control
		copy.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		copy.theme = outgoing.theme
		copy.z_index = 25
		add_child(copy)
		copy.size = source.size
		copy.global_position = previous_rect.position
		copy.scale = previous_rect.size / copy.size
		_transition_resources = copy
		_transition_target = target
		_transition_target.modulate.a = 0.0
		_transition_content = incoming.get_node("PageMargin")
		_transition_content.modulate.a = 0.38
	outgoing.hide()
	incoming.show()
	if not smooth:
		return
	_page_transition = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_page_transition.tween_method(_advance_page_transition.bind(previous_rect), 0.0, 1.0, PAGE_TRANSITION_SECONDS)
	_page_transition.finished.connect(_finish_page_transition)


func _advance_page_transition(progress: float, start: Rect2) -> void:
	var destination := _transition_target.get_global_rect()
	_transition_resources.global_position = start.position.lerp(destination.position, progress)
	_transition_resources.scale = start.size.lerp(destination.size, progress) / _transition_resources.size
	_transition_content.modulate.a = lerpf(0.38, 1.0, progress)
	var settle := smoothstep(0.72, 1.0, progress)
	_transition_resources.modulate.a = 1.0 - settle
	_transition_target.modulate.a = settle


func _finish_page_transition() -> void:
	if _page_transition != null and _page_transition.is_running():
		_page_transition.kill()
	_page_transition = null
	if is_instance_valid(_transition_resources):
		_transition_resources.hide()
		_transition_resources.queue_free()
	if is_instance_valid(_transition_target):
		_transition_target.modulate.a = 1.0
	if is_instance_valid(_transition_content):
		_transition_content.modulate.a = 1.0
	_transition_resources = null
	_transition_target = null
	_transition_content = null


func _ping_if_connected() -> void:
	if client != null and client.server_peer != null and client.server_peer.is_active():
		client.ping()


# ---------------------------------------------------------------------------
# 本地身份
# ---------------------------------------------------------------------------

func _load_identity() -> void:
	var identity := ClientIdentityStore.load_identity(_identity_account)
	_player_id = str(identity.get("playerId", ""))
	_session_token = str(identity.get("sessionToken", ""))
	_player_name = str(identity.get("name", ""))


func _save_identity() -> void:
	_player_id = ClientIdentityStore.save_identity(
		_player_id,
		_player_name,
		_last_host,
		_last_port,
		_identity_account,
		_session_token
	)


static func _make_player_id() -> String:
	return ClientIdentityStore.make_player_id()
