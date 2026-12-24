extends Control
## 客户端入口：大厅 ↔ 牌桌切换，持有网络客户端与可选的“本机开服”服务器。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const GameClient = preload("res://scripts/net/game_client.gd")
const LocalServerHost = preload("res://scripts/net/local_server_host.gd")
const ClientIdentityStore = preload("res://scripts/ui/client_identity_store.gd")
const LaunchArgs = preload("res://scripts/core/launch_args.gd")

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
var _player_name := ""
var _player_id := ""
var _session_token := ""
var _last_host := DEFAULT_HOST
var _last_port := DEFAULT_PORT
var _launch_args: Dictionary = {}
var _identity_account := ""
var _house_scope_enabled := false
var _house_id := ""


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
	client.event_received.connect(table_screen.handle_event)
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

	lobby.submitted.connect(_on_lobby_submit)
	lobby.settings_requested.connect(_open_lobby_settings)
	lobby.house_scope_changed.connect(_on_house_scope_changed)
	lobby.house_server_request.connect(_on_house_server_request)
	house_client = GameClient.new()
	add_child(house_client)
	house_client.connected_to_server.connect(_flush_house_requests)
	house_client.house_result.connect(func(action: String, result: Dictionary) -> void: lobby.handle_house_result(action, result))
	house_client.house_error.connect(func(action: String, message: String) -> void: lobby.handle_house_error(action, message))
	lobby.restore_saved_house_login()

	table_screen.action_requested.connect(func(body: Dictionary) -> void: client.send_action(body))
	table_screen.appearance_changed.connect(_apply_appearance)
	table_screen.leave_requested.connect(_on_leave_pressed)

	_ping_timer = Timer.new()
	_ping_timer.wait_time = 2.0
	_ping_timer.autostart = true
	_ping_timer.timeout.connect(_ping_if_connected)
	add_child(_ping_timer)

	_leave_timer = Timer.new()
	_leave_timer.one_shot = true
	_leave_timer.wait_time = 2.0
	_leave_timer.timeout.connect(_force_back_to_lobby)
	add_child(_leave_timer)

	lobby.prefill(_player_name, "", _last_host, _last_port)
	_apply_launch_args()


func _open_lobby_settings() -> void:
	table_screen.open_lobby_settings(_lobby_settings)


func _on_house_scope_changed(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id


func _on_house_server_request(action: String, body: Dictionary) -> void:
	var endpoint: Dictionary = lobby.house_server_endpoint()
	if house_client.server_peer != null and house_client.server_peer.is_active():
		house_client.send_house_request(action, body)
		return
	var error: Error = house_client.connect_service(str(endpoint.get("host", DEFAULT_HOST)), int(endpoint.get("port", DEFAULT_PORT)))
	if error != OK:
		lobby.handle_house_error(action, "无法连接牌室服务器：%s" % error_string(error))
		return
	_house_request_queue.append({"action": action, "body": body})


var _house_request_queue: Array[Dictionary] = []


func _flush_house_requests() -> void:
	var pending := _house_request_queue.duplicate(true)
	_house_request_queue.clear()
	for request in pending:
		house_client.send_house_request(str(request.get("action", "")), request.get("body", {}))


func _apply_appearance(refresh_assets: bool) -> void:
	theme = UiTheme.make_theme()
	table_screen.theme = theme
	get_window().content_scale_factor = ArtAssetStore.ui_scale_percent() / 100.0
	if refresh_assets:
		lobby.apply_art_assets()
		table_screen.apply_art_assets()
	_sync_music()


func _sync_music() -> void:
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
	_player_name = str(body.get("name", "玩家"))
	_last_host = str(body.get("host", DEFAULT_HOST))
	_last_port = int(body.get("port", DEFAULT_PORT))
	_save_identity()

	if host_local:
		var error := _ensure_local_server(_last_port)
		if error != OK:
			lobby.set_status("本机开服失败（端口 %d 可能被占用）：%s" % [_last_port, error_string(error)], true)
			return
		_last_host = "127.0.0.1"

	var join_body := {
		"roomCode": str(body.get("roomCode", "")),
		"name": _player_name,
		"playerId": _player_id,
		"sessionToken": _session_token,
		"mode": str(body.get("mode", "classic3")),
		"testMode": bool(body.get("testMode", false)),
		"debug": bool(body.get("debug", false)),
		"scope": str(body.get("scope", "standalone")),
		"houseId": str(body.get("houseId", "")),
	}
	var connect_error: Error = client.connect_to(_last_host, _last_port, join_body)
	if connect_error != OK:
		lobby.set_status("无法连接 %s:%d：%s" % [_last_host, _last_port, error_string(connect_error)], true)
		return
	lobby.set_status("正在连接 %s:%d ……" % [_last_host, _last_port])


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
	}, bool(args.get("host_local", false)))


func _on_connected() -> void:
	lobby.set_status("已连接，正在加入房间……")


func _on_connect_failed(reason: String) -> void:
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


func _on_joined(payload: Dictionary) -> void:
	_session_token = str(payload.get("sessionToken", ""))
	_save_identity()
	_lobby_settings.close()
	lobby.visible = false
	table_screen.visible = true
	table_screen.update_state(payload.get("state", {}))
	table_screen.set_status_line("已进入房间 %s，座位 %d" % [
		str(payload.get("roomCode", "")), int(payload.get("seat", 0)) + 1,
	])


func _on_state(state: Dictionary) -> void:
	if table_screen.visible:
		table_screen.update_state(state)


func _on_action_result(action: String, data: Dictionary) -> void:
	table_screen.handle_result(action, data)


func _on_action_error(action: String, message: String, details: Dictionary) -> void:
	table_screen.handle_error(action, message, details)


func _on_server_error(message: String, _status_code: int, action: String) -> void:
	if not table_screen.visible:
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
	_leave_timer.start()
	client.leave()


func _force_back_to_lobby() -> void:
	client.disconnect_from()
	_back_to_lobby("已退出房间", false)


func _back_to_lobby(message: String, is_error: bool) -> void:
	table_screen.close_modal()
	table_screen.visible = false
	table_screen.get_play_voice().reset_session()
	lobby.visible = true
	lobby.set_status(message, is_error)
	if local_server != null:
		local_server.stop()


func _ping_if_connected() -> void:
	if client != null and table_screen.visible:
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
