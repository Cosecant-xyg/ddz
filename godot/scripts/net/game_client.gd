extends Node
## ENet 客户端：连接服务器、加入房间、收发状态快照。
## 服务器只下发变化的顶层字段（补丁）；这里按 seq/base 合并，断档时请求 resync 换全量。

const Protocol = preload("res://scripts/net/protocol.gd")

signal connected_to_server
signal connection_failed(reason: String)
signal disconnected_from_server
signal joined(payload: Dictionary)
signal state_updated(state: Dictionary)
signal event_received(event: String, data: Dictionary)
signal kicked(message: String)
signal left_room
signal server_error(message: String, status_code: int, action: String)
signal action_result(action: String, data: Dictionary)
signal action_error(action: String, message: String, details: Dictionary)
signal latency_updated(ms: int)
signal reconnect_started(attempt: int)
signal reconnected
signal reconnect_failed(reason: String)
signal house_result(action: String, result: Dictionary)
signal house_error(action: String, message: String)

const CHANNEL_RELIABLE := 0
const CHANNEL_VOLATILE := 1
const CHANNEL_COUNT := 2
## 断线后第 1/2/3 次重连的等待时间；用完后放弃并回大厅。
const RECONNECT_DELAYS_MS := [1200, 2500, 4000]
## 每次重连尝试的建连超时（含等待 joined 回包）。
const RECONNECT_TIMEOUT_MS := 6000

var connection: ENetConnection = null
var server_peer: ENetPacketPeer = null
var room_code := ""
var player_id := ""
var viewer_id := ""
var viewer_role := ""
var is_spectator := false
var spectator_pending := false
var request_id := ""
var session_token := ""
var seat := -1
var state: Dictionary = {}
var rtt_ms := -1
var reconnecting := false
var _pending_join: Dictionary = {}
var _join_request: Dictionary = {}
var _connected := false
var _ping_sent_at := 0
var _state_seq := -1
var _resync_pending := false
var _retry_join: Dictionary = {}
var _retry_host := ""
var _retry_port := 0
var _retry_attempt := 0
var _retry_at := 0
var _retry_deadline := 0
var _service_only := false
var _request_type := "join"


func connect_to(host: String, p_port: int, join_body: Dictionary = {}) -> Error:
	return _connect(host, p_port, join_body, "join")


## 房外观战入口：发送 watch 请求，不创建房间，也不会取得玩家 session token。
func connect_watch(host: String, p_port: int, watch_body: Dictionary = {}) -> Error:
	return _connect(host, p_port, watch_body, "watch")


func _connect(host: String, p_port: int, body: Dictionary, request_type: String) -> Error:
	disconnect_from()
	_service_only = false
	_request_type = request_type
	connection = ENetConnection.new()
	var error := connection.create_host(1, CHANNEL_COUNT)
	if error != OK:
		connection = null
		return error
	server_peer = connection.connect_to_host(host, p_port, CHANNEL_COUNT)
	if server_peer == null:
		connection.destroy()
		connection = null
		return ERR_CANT_CONNECT
	_pending_join = body
	_join_request = body.duplicate()
	_retry_host = host
	_retry_port = p_port
	return OK


func connect_service(host: String, p_port: int) -> Error:
	disconnect_from()
	_service_only = true
	connection = ENetConnection.new()
	var error := connection.create_host(1, CHANNEL_COUNT)
	if error != OK:
		connection = null
		return error
	server_peer = connection.connect_to_host(host, p_port, CHANNEL_COUNT)
	if server_peer == null:
		connection.destroy()
		connection = null
		return ERR_CANT_CONNECT
	_retry_host = host
	_retry_port = p_port
	return OK


func disconnect_from() -> void:
	reconnecting = false
	_request_type = "join"
	_retry_join = {}
	_join_request = {}
	_retry_at = 0
	_retry_deadline = 0
	if connection != null:
		if server_peer != null and server_peer.is_active():
			server_peer.peer_disconnect_now(0)
		connection.destroy()
	connection = null
	server_peer = null
	_connected = false
	room_code = ""
	player_id = ""
	viewer_id = ""
	viewer_role = ""
	is_spectator = false
	spectator_pending = false
	request_id = ""
	session_token = ""
	seat = -1
	state = {}
	_state_seq = -1
	_resync_pending = false
	_service_only = false


func _process(_delta: float) -> void:
	poll()


## 断线自动重连：用同一 playerId + 房间码重新加入，服务器会把座位还回来。
func _process_reconnect() -> void:
	if not reconnecting:
		return
	var now := Time.get_ticks_msec()
	if connection == null:
		if now >= _retry_at:
			_open_retry_connection()
		return
	if now >= _retry_deadline:
		connection.destroy()
		connection = null
		server_peer = null
		_connected = false
		_reconnect_attempt_failed()


func _open_retry_connection() -> void:
	connection = ENetConnection.new()
	var error := connection.create_host(1, CHANNEL_COUNT)
	if error != OK:
		connection = null
		_reconnect_attempt_failed()
		return
	server_peer = connection.connect_to_host(_retry_host, _retry_port, CHANNEL_COUNT)
	if server_peer == null:
		connection.destroy()
		connection = null
		_reconnect_attempt_failed()
		return
	_pending_join = _retry_join.duplicate()
	_pending_join["reconnect"] = true
	_retry_deadline = Time.get_ticks_msec() + RECONNECT_TIMEOUT_MS


func _begin_reconnect(_reason: String) -> void:
	if _retry_join.is_empty() or reconnecting:
		return
	reconnecting = true
	_resync_pending = false
	_retry_attempt = 0
	_retry_at = Time.get_ticks_msec() + int(RECONNECT_DELAYS_MS[0])
	reconnect_started.emit(1)


func _reconnect_attempt_failed() -> void:
	_retry_attempt += 1
	if _retry_attempt >= RECONNECT_DELAYS_MS.size():
		_fail_reconnect("自动重连失败，请重新加入房间")
		return
	_retry_at = Time.get_ticks_msec() + int(RECONNECT_DELAYS_MS[_retry_attempt])
	reconnect_started.emit(_retry_attempt + 1)


func _fail_reconnect(reason: String) -> void:
	disconnect_from()
	reconnect_failed.emit(reason)


func poll() -> void:
	# 重连调度也放在 poll 里，这样无头测试手动 pump 也能推进。
	_process_reconnect()
	# 信号回调可能在处理事件时主动断开或重建连接，所以每轮都重新检查 connection。
	# 不能在进入循环后缓存旧连接再继续 service，否则回调 destroy() 后会访问空引用。
	while connection != null:
		var event = connection.service(0)
		if event == null or event.is_empty() or int(event[0]) == ENetConnection.EVENT_NONE:
			break
		var peer = event[1]
		match int(event[0]):
			ENetConnection.EVENT_CONNECT:
				if not _connected:
					_connected = true
					server_peer = peer
					if not reconnecting:
						connected_to_server.emit()
					if connection == null:
						return
					if not _service_only:
						_send(_with_type(_request_type, _pending_join))
					_pending_join = {}
					if reconnecting:
						_retry_deadline = Time.get_ticks_msec() + RECONNECT_TIMEOUT_MS
			ENetConnection.EVENT_DISCONNECT:
				var was_connected := _connected
				_connected = false
				server_peer = null
				if was_connected:
					if not _retry_join.is_empty():
						_begin_reconnect("与服务器的连接已断开")
					disconnected_from_server.emit()
					if connection != null:
						connection.destroy()
						connection = null
				elif reconnecting:
					if connection != null:
						connection.destroy()
						connection = null
					_reconnect_attempt_failed()
				else:
					if _service_only and connection != null:
						connection.destroy()
						connection = null
					connection_failed.emit("无法连接服务器")
				return
			ENetConnection.EVENT_RECEIVE:
				if peer != null:
					while connection != null and peer.get_available_packet_count() > 0:
						_handle_message(Protocol.decode(peer.get_packet()))


static func _with_type(type: String, body: Dictionary) -> Dictionary:
	var message: Dictionary = body.duplicate()
	message["t"] = type
	return message


func _handle_message(message: Dictionary) -> void:
	if message.is_empty():
		return
	match str(message.get("t", "")):
		"joined":
			room_code = str(message.get("roomCode", ""))
			viewer_role = str(message.get("viewerRole", "player"))
			viewer_id = str(message.get("viewerId", message.get("playerId", "")))
			is_spectator = bool(message.get("spectator", viewer_role == "spectator" or viewer_role == "pending_spectator"))
			spectator_pending = bool(message.get("spectatorPending", viewer_role == "pending_spectator"))
			request_id = str(message.get("requestId", ""))
			if viewer_role == "player":
				player_id = str(message.get("playerId", ""))
				var next_token := str(message.get("sessionToken", ""))
				if next_token != "":
					session_token = next_token
			elif viewer_id != "":
				# 观众不携带也不覆盖玩家会话令牌。
				viewer_id = str(message.get("viewerId", viewer_id))
			else:
				viewer_id = str(message.get("playerId", ""))
			seat = int(message.get("seat", -1))
			state = message.get("state", {})
			_sync_role_state()
			_state_seq = int(message.get("seq", -1))
			_resync_pending = false
			var was_reconnect := reconnecting
			reconnecting = false
			_retry_join = _join_request.duplicate()
			_retry_join["roomCode"] = room_code
			if viewer_role == "player":
				_retry_join["playerId"] = player_id
				_retry_join["sessionToken"] = session_token
			else:
				_retry_join["playerId"] = viewer_id
				_retry_join.erase("sessionToken")
			joined.emit(message)
			state_updated.emit(state)
			if was_reconnect:
				reconnected.emit()
		"state":
			_apply_state_message(message)
		"event":
			event_received.emit(str(message.get("event", "")), message.get("data", {}))
		"kicked":
			kicked.emit(str(message.get("message", "你已被主机移出房间")))
		"left":
			left_room.emit()
		"error":
			# 重连期间的空动作名错误来自 join 被拒（房间没了/被踢），终止自动重连。
			if reconnecting and str(message.get("action", "")) == "":
				_fail_reconnect(str(message.get("message", "重连失败")))
				return
			server_error.emit(
				str(message.get("message", "操作失败")),
				int(message.get("statusCode", 400)),
				str(message.get("action", ""))
			)
			action_error.emit(
				str(message.get("action", "")),
				str(message.get("message", "操作失败")),
				message.get("result", {})
			)
		"result":
			action_result.emit(str(message.get("action", "")), message.get("result", {}))
		"pong":
			rtt_ms = Time.get_ticks_msec() - int(message.get("ts", Time.get_ticks_msec()))
			latency_updated.emit(rtt_ms)
		"houseResult":
			var result: Variant = message.get("result", {})
			if result is Dictionary:
				house_result.emit(str(message.get("action", "")), result)
			else:
				house_error.emit(str(message.get("action", "")), "服务端返回了无效牌室数据。")


func _sync_role_state() -> void:
	if state.is_empty():
		return
	var role := str(state.get("viewerRole", viewer_role))
	if role != "":
		viewer_role = role
	var state_viewer := str(state.get("viewerId", viewer_id))
	if state_viewer != "":
		viewer_id = state_viewer
	is_spectator = bool(state.get("isSpectator", viewer_role == "spectator"))
	spectator_pending = bool(state.get("spectatorPending", viewer_role == "pending_spectator"))


func _apply_state_message(message: Dictionary) -> void:
	var seq := int(message.get("seq", -1))
	if message.has("full"):
		state = message["full"]
		_state_seq = seq
		_resync_pending = false
	elif message.has("patch"):
		if int(message.get("base", -2)) != _state_seq:
			_request_resync()
			return
		var patch: Dictionary = message["patch"]
		for key in patch:
			state[key] = patch[key]
		_state_seq = seq
	else:
		return
	_sync_role_state()
	state_updated.emit(state)


func _request_resync() -> void:
	if _resync_pending:
		return
	_resync_pending = true
	_send({ "t": "resync" })


func send_action(body: Dictionary) -> void:
	_send(_with_type("action", body))


func send_house_request(action: String, body: Dictionary = {}) -> bool:
	if not _connected or server_peer == null or not server_peer.is_active():
		return false
	var request := body.duplicate(true)
	request["t"] = "house"
	request["action"] = action
	_send(request)
	return true


func leave() -> void:
	_send({ "t": "leave" })


## 测量往返延迟（毫秒），结果通过 latency_updated 发出。走不可靠通道，丢了下一轮再测。
func ping() -> void:
	_ping_sent_at = Time.get_ticks_msec()
	_send({ "t": "ping", "ts": _ping_sent_at }, false)


func _send(message: Dictionary, reliable: bool = true) -> void:
	if server_peer == null or not server_peer.is_active():
		return
	if reliable:
		server_peer.send(CHANNEL_RELIABLE, Protocol.encode(message), ENetPacketPeer.FLAG_RELIABLE)
	else:
		server_peer.send(CHANNEL_VOLATILE, Protocol.encode(message), 0)
