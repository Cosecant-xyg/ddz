extends Control
## 客户端入口：大厅 ↔ 牌桌切换，持有网络客户端与可选的“本机开服”服务器。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const GameClient = preload("res://scripts/net/game_client.gd")
const EnetServer = preload("res://scripts/net/enet_server.gd")
const LaunchArgs = preload("res://scripts/core/launch_args.gd")

const IDENTITY_PREFIX := "user://mfl_identity"
const DEFAULT_PORT := 27960
const DEFAULT_HOST := "127.0.0.1"

var client: Node
var local_server: Node = null
var identity_path := IDENTITY_PREFIX + ".cfg"
var _launch_args: Dictionary = {}
@onready var lobby: Control = $Lobby
@onready var table_screen: Control = $TableScreen
var _ping_timer: Timer
var _leave_timer: Timer
var _player_name := ""
var _player_id := ""
var _last_host := DEFAULT_HOST
var _last_port := DEFAULT_PORT


func _ready() -> void:
	theme = UiTheme.make_theme()
	_launch_args = LaunchArgs.parse(OS.get_cmdline_user_args())
	if bool(_launch_args.get("server", false)):
		_start_dedicated_server(int(_launch_args.get("port", DEFAULT_PORT)))
		return
	var account := str(_launch_args.get("account", ""))
	if account != "":
		identity_path = "%s_%s.cfg" % [IDENTITY_PREFIX, account]
	_load_identity()

	client = GameClient.new()
	add_child(client)
	client.connected_to_server.connect(_on_connected)
	client.connection_failed.connect(_on_connect_failed)
	client.disconnected_from_server.connect(_on_disconnected)
	client.joined.connect(_on_joined)
	client.state_updated.connect(_on_state)
	client.action_result.connect(_on_action_result)
	client.action_error.connect(_on_action_error)
	client.kicked.connect(_on_kicked)
	client.left_room.connect(_on_left)
	client.latency_updated.connect(_on_latency)
	client.server_error.connect(_on_server_error)
	client.reconnect_started.connect(_on_reconnect_started)
	client.reconnected.connect(_on_reconnected)
	client.reconnect_failed.connect(_on_reconnect_failed)

	lobby.submitted.connect(_on_lobby_submit)

	table_screen.action_requested.connect(func(body: Dictionary) -> void: client.send_action(body))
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
		"mode": str(body.get("mode", "classic3")),
		"testMode": bool(body.get("testMode", false)),
		"debug": bool(body.get("debug", false)),
	}
	var connect_error: Error = client.connect_to(_last_host, _last_port, join_body)
	if connect_error != OK:
		lobby.set_status("无法连接 %s:%d：%s" % [_last_host, _last_port, error_string(connect_error)], true)
		return
	lobby.set_status("正在连接 %s:%d ……" % [_last_host, _last_port])


func _ensure_local_server(port: int) -> Error:
	if local_server != null:
		local_server.stop()
		local_server.queue_free()
		local_server = null
	local_server = EnetServer.new()
	add_child(local_server)
	var error: Error = local_server.start(port)
	if error != OK:
		local_server.queue_free()
		local_server = null
	return error


## --server[=端口]：只跑 ENet 服务器，不建客户端、不进大厅（配合 --headless 无窗口运行）。
func _start_dedicated_server(port: int) -> void:
	lobby.visible = false
	table_screen.visible = false
	if not DisplayServer.get_name() == "headless":
		get_window().title = "斗地主专用服务器 - UDP %d" % port
	local_server = EnetServer.new()
	add_child(local_server)
	var error: Error = local_server.start(port)
	if error != OK:
		printerr("专用服务器启动失败（端口 %d 可能被占用）：%s" % [port, error_string(error)])
		if DisplayServer.get_name() == "headless":
			get_tree().quit(1)
		else:
			lobby.visible = true
			lobby.set_status("专用服务器启动失败：端口 %d 被占用（%s）" % [port, error_string(error)], true)
		return
	print("斗地主专用服务器已启动：UDP %d（Ctrl+C 或关闭窗口退出）" % port)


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
	table_screen.visible = false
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
	_player_id = ""
	_player_name = ""
	var config := ConfigFile.new()
	if config.load(identity_path) != OK:
		return
	_player_id = str(config.get_value("identity", "playerId", ""))
	_player_name = str(config.get_value("identity", "name", ""))
	if _player_id == "":
		_player_id = _make_player_id()


func _save_identity() -> void:
	if _player_id == "":
		_player_id = _make_player_id()
	var config := ConfigFile.new()
	config.set_value("identity", "playerId", _player_id)
	config.set_value("identity", "name", _player_name)
	config.set_value("identity", "host", _last_host)
	config.set_value("identity", "port", _last_port)
	config.save(identity_path)


static func _make_player_id() -> String:
	var value := ""
	for _index in 12:
		value += "0123456789abcdef"[randi() % 16]
	return "p-" + value
