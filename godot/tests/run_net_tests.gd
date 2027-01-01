extends SceneTree
## ENet 传输层集成测试：真实起一个服务器节点 + 多个客户端节点，走完
## 加入 → 状态广播 → 动作 → 报错 → 踢人 → 断线 → 主机退出 的全流程。

const EnetServer = preload("res://scripts/net/enet_server.gd")
const GameClient = preload("res://scripts/net/game_client.gd")
const AccountAvatar = preload("res://scripts/house/account_avatar.gd")
const RoundArchive = preload("res://scripts/game/round_archive.gd")

var server = null
var failures: Array = []


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: " + message)
	else:
		failures.append(message)
		printerr("FAIL: " + message)


func _pump(clients: Array, max_ms: int, until: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + max_ms
	while Time.get_ticks_msec() < deadline:
		server.poll()
		for client in clients:
			client.poll()
		if until.is_valid() and bool(until.call()):
			return true
		OS.delay_msec(2)
	return false


func _make_client() -> Node:
	var client = GameClient.new()
	root.add_child(client)
	return client


func _initialize() -> void:
	server = EnetServer.new()
	root.add_child(server)

	var port := 0
	for _attempt in 8:
		var candidate := randi_range(30000, 45000)
		if server.start(candidate) == OK:
			port = candidate
			break
	_check(port != 0, "服务器绑定端口")
	if port == 0:
		_finish()
		return

	var a = _make_client()
	var b = _make_client()

	var a_joined: Array = []
	var b_joined: Array = []
	var a_states: Array = []
	var b_states: Array = []
	var a_events: Array = []
	var a_errors: Array = []
	var b_errors: Array = []
	var b_kicked: Array = []
	var a_left: Array = []
	var a_rtt: Array = []

	a.joined.connect(func(payload: Dictionary) -> void: a_joined.append(payload))
	b.joined.connect(func(payload: Dictionary) -> void: b_joined.append(payload))
	a.state_updated.connect(func(state: Dictionary) -> void: a_states.append(state))
	b.state_updated.connect(func(state: Dictionary) -> void: b_states.append(state))
	a.event_received.connect(func(event: String, data: Dictionary) -> void: a_events.append([event, data]))
	a.server_error.connect(func(message: String, code: int, action: String) -> void:
		a_errors.append({ "message": message, "code": code, "action": action }))
	b.server_error.connect(func(message: String, code: int, action: String) -> void:
		b_errors.append({ "message": message, "code": code, "action": action }))
	b.kicked.connect(func(message: String) -> void: b_kicked.append(message))
	a.left_room.connect(func() -> void: a_left.append(true))
	a.latency_updated.connect(func(ms: int) -> void: a_rtt.append(ms))

	# 1. 主机建房
	_check(a.connect_to("127.0.0.1", port, {
		"roomCode": "", "name": "甲", "playerId": "p1", "mode": "classic3",
	}) == OK, "客户端 A 发起连接")
	_check(_pump([a, b], 5000, func() -> bool: return not a_joined.is_empty()), "客户端 A 收到 joined")
	_check(a.room_code.length() == 6, "房间号为 6 位（实际 %s）" % a.room_code)
	_check(a.seat == 0, "主机坐在 0 号位（实际 %d）" % a.seat)
	_check(a.player_id == "p1", "playerId 回传正确")
	_check(a.session_token.length() == 64, "加入时收到服务端会话令牌")
	_check(not a.state.is_empty(), "joined 携带初始状态")
	_check(not a.state.has("sessionToken"), "会话令牌不进入公共状态")

	# 伪造已有 playerId 时必须拒绝，不能接管房主会话。
	var impostor = _make_client()
	var impostor_errors: Array = []
	impostor.server_error.connect(func(message: String, code: int, action: String) -> void:
		impostor_errors.append({ "message": message, "code": code, "action": action }))
	_check(impostor.connect_to("127.0.0.1", port, {
		"roomCode": a.room_code, "name": "冒用者", "playerId": "p1", "mode": "classic3",
	}) == OK, "冒用者发起连接")
	_check(_pump([a, impostor], 5000, func() -> bool: return not impostor_errors.is_empty()), "冒用 playerId 收到拒绝")
	_check(not impostor_errors.is_empty() and int(impostor_errors[0]["code"]) == 403, "冒用 playerId 返回 403")
	impostor.disconnect_from()

	var room_code: String = a.room_code

	# 2. 第二名玩家加入同一房间
	_check(b.connect_to("127.0.0.1", port, {
		"roomCode": room_code, "name": "乙", "playerId": "p2", "mode": "classic3",
	}) == OK, "客户端 B 发起连接")
	_check(_pump([a, b], 5000, func() -> bool: return not b_joined.is_empty()), "客户端 B 收到 joined")
	_check(b.seat == 1, "B 坐在 1 号位（实际 %d）" % b.seat)
	_check(_pump([a, b], 2000, func() -> bool: return a_states.size() >= 2), "A 收到 B 加入后的状态广播")

	# 3. ping / pong 延迟
	a.ping()
	_check(_pump([a, b], 3000, func() -> bool: return not a_rtt.is_empty()), "收到 pong 延迟回包")
	_check(a.rtt_ms >= 0, "往返延迟非负（%d ms）" % a.rtt_ms)

	# 4. 动作广播：聊天
	var b_state_count: int = b_states.size()
	a.send_action({ "action": "chat", "text": "你好" })
	_check(_pump([a, b], 3000, func() -> bool: return b_states.size() > b_state_count), "B 收到聊天后的状态广播")
	var room = server.game.rooms.get(room_code)
	_check(room != null and room.chatMessages.size() == 1, "服务器记录了一条聊天")
	_check(room != null and str(room.chatMessages[0]["text"]) == "你好", "聊天内容正确")
	_check(not b.state.is_empty() and b.state.get("chatMessages", []).size() == 1, "B 的客户端状态经补丁合并出聊天记录")

	# 5. 非法动作返回错误
	b.send_action({ "action": "chat", "text": "" })
	_check(_pump([a, b], 3000, func() -> bool: return not b_errors.is_empty()), "B 收到错误回包")
	_check(not b_errors.is_empty() and int(b_errors[0]["code"]) == 400, "错误状态码为 400")
	_check(not b_errors.is_empty() and str(b_errors[0]["action"]) == "chat", "错误回包带动作名")

	# AI 名字由系统随机生成；旧改名动作对任何角色都返回 403。
	a.send_action({ "action": "addBots", "aiLevel": "advanced" })
	_check(_pump([a, b], 3000, func() -> bool: return b.state.players[2].get("isBot", false)), "B 收到 AI 补位")
	var bot_id := str(b.state.players[2].get("id", ""))
	var bot_name := str(b.state.players[2].get("name", ""))
	var rename := { "action": "renameBot", "targetId": bot_id, "name": "战神" }
	var b_error_count: int = b_errors.size()
	b.send_action(rename)
	_check(_pump([a, b], 3000, func() -> bool:
		return b_errors.size() > b_error_count \
			and str(b_errors.back().get("action", "")) == "renameBot" \
			and int(b_errors.back().get("code", 0)) == 403),
		"非房主通过网络改名被拒绝")
	var a_error_count: int = a_errors.size()
	a.send_action(rename)
	_check(_pump([a, b], 3000, func() -> bool:
		return a_errors.size() > a_error_count \
			and str(a_errors.back().get("action", "")) == "renameBot" \
			and int(a_errors.back().get("code", 0)) == 403),
		"房主通过网络改名同样被拒绝")
	_check(str(a.state.players[2].get("name", "")) == bot_name \
			and str(b.state.players[2].get("name", "")) == bot_name,
		"被拒绝后两端快照中的 AI 名字均保持不变")
	a.send_action({ "action": "adminKick", "seat": 2 })
	_check(_pump([a, b], 3000, func() -> bool: return b.state.players[2].get("empty", false)), "AI 仍可被房主踢出")

	for level in ["third", "fourth"]:
		a.send_action({"action": "addBots", "aiLevel": level})
		_check(_pump([a, b], 3000, func() -> bool: return b.state.players[2].get("isBot", false)), "实验 AI 网络补位 " + level)
		_check(room.players.get(room.seats[2], {}).get("aiLevel") == level, "服务器保留等级 " + level)
		a.send_action({"action": "adminKick", "seat": 2})
		_check(_pump([a, b], 3000, func() -> bool: return b.state.players[2].get("empty", false)), "移除实验 AI " + level)

	# 6. 第三名玩家加入后掉线：服务器标记断线并广播
	var c = _make_client()
	var c_joined: Array = []
	c.joined.connect(func(payload: Dictionary) -> void: c_joined.append(payload))
	_check(c.connect_to("127.0.0.1", port, {
		"roomCode": room_code, "name": "丙", "playerId": "p3", "mode": "classic3",
	}) == OK, "客户端 C 发起连接")
	_check(_pump([a, b, c], 5000, func() -> bool: return not c_joined.is_empty()), "客户端 C 收到 joined")
	_check(c.seat == 2, "C 坐在 2 号位（实际 %d）" % c.seat)
	var a_state_count: int = a_states.size()
	c.disconnect_from()
	_check(_pump([a, b], 5000, func() -> bool:
		var current = server.game.rooms.get(room_code)
		return current != null and not bool(current.players["p3"]["connected"])), "服务器把 C 标记为断线")
	_check(_pump([a, b], 2000, func() -> bool: return a_states.size() > a_state_count), "A 收到掉线广播")

	# 7. 主机踢人
	a.send_action({ "action": "adminKick", "seat": 1 })
	_check(_pump([a, b], 3000, func() -> bool: return not b_kicked.is_empty()), "B 收到被踢通知")
	_check(server.game.rooms[room_code].kickedIds.has("p2"), "服务器记录被踢玩家")
	_check(not server.game.rooms[room_code].players.has("p2"), "被踢玩家已离开座位")

	# 8. 被踢玩家无法重新加入
	var e = _make_client()
	var e_errors: Array = []
	e.server_error.connect(func(message: String, code: int, action: String) -> void:
		e_errors.append({ "message": message, "code": code, "action": action }))
	_check(e.connect_to("127.0.0.1", port, {
		"roomCode": room_code, "name": "乙", "playerId": "p2", "mode": "classic3",
	}) == OK, "被踢玩家尝试重连")
	_check(_pump([a, b, e], 5000, func() -> bool: return not e_errors.is_empty()), "被踢玩家收到拒绝")
	_check(not e_errors.is_empty() and int(e_errors[0]["code"]) == 403, "拒绝状态码为 403")

	# 9. 主机退出：房间关闭并广播 hostLeft
	var f = _make_client()
	var f_joined: Array = []
	var f_events: Array = []
	f.joined.connect(func(payload: Dictionary) -> void: f_joined.append(payload))
	f.event_received.connect(func(event: String, data: Dictionary) -> void: f_events.append([event, data]))
	_check(f.connect_to("127.0.0.1", port, {
		"roomCode": room_code, "name": "丁", "playerId": "p4", "mode": "classic3",
	}) == OK, "客户端 F 发起连接")
	_check(_pump([a, b, e, f], 5000, func() -> bool: return not f_joined.is_empty()), "客户端 F 收到 joined")

	a.leave()
	_check(_pump([a, b, e, f], 3000, func() -> bool: return not a_left.is_empty()), "A 收到 left 回包")
	_check(_pump([a, b, e, f], 3000, func() -> bool:
		for item in f_events:
			if str(item[0]) == "hostLeft":
				return true
		return false), "F 收到 hostLeft 事件")
	_check(not server.game.rooms.has(room_code), "房间已从服务器移除")
	_check(server.sessions.is_empty(), "服务器会话已清空（剩余 %d）" % server.sessions.size())

	a.disconnect_from()
	b.disconnect_from()
	c.disconnect_from()
	e.disconnect_from()
	f.disconnect_from()
	server.stop()
	_run_bidding_test()
	_run_callback_disconnect_test()
	_run_archives_test()
	_run_spectator_test()
	_run_account_avatar_test()
	_finish()


func _run_bidding_test() -> void:
	server = EnetServer.new()
	root.add_child(server)
	var port := _start_random_port()
	_check(port != 0, "叫分测试服务器绑定端口")
	if port == 0:
		return

	var clients: Array = []
	var joined_count: Array = [0]
	var clients_errors: Array = []
	var state_counts: Array = [0]
	for index in 3:
		var client = _make_client()
		clients.append(client)
		client.joined.connect(func(_payload: Dictionary) -> void:
			joined_count[0] += 1)
		client.state_updated.connect(func(_state: Dictionary) -> void:
			state_counts[0] += 1)
		client.server_error.connect(func(message: String, code: int, action: String) -> void:
			clients_errors.append({ "message": message, "code": code, "action": action }))

	_check(clients[0].connect_to("127.0.0.1", port, {
		"roomCode": "", "name": "叫分甲", "playerId": "bid-p1", "mode": "classic3",
		"charm": 1001001111, "beans": 10000,
	}) == OK, "叫分测试主机发起连接")
	_check(_pump(clients, 5000, func() -> bool: return joined_count[0] >= 1), "叫分测试主机加入")
	var room_code: String = clients[0].room_code
	for index in range(1, 3):
		_check(clients[index].connect_to("127.0.0.1", port, {
			"roomCode": room_code,
			"name": "叫分玩家%d" % (index + 1),
			"playerId": "bid-p%d" % (index + 1),
			"mode": "classic3",
			"charm": 1000, "beans": 10000,
		}) == OK, "叫分测试玩家 %d 发起连接" % (index + 1))
	_check(_pump(clients, 5000, func() -> bool: return joined_count[0] >= 3), "叫分测试三名玩家全部加入")

	var room = server.game.rooms.get(room_code)
	var start: Dictionary = server.game.handle_action({
		"roomCode": room_code, "playerId": "bid-p1", "action": "start",
	})
	_check(bool(start.get("ok", false)), "真实网络叫分测试开始游戏")
	_check(room != null and str(room.phase) == "bidding", "测试房间进入叫分阶段")
	if room == null or str(room.phase) != "bidding":
		for client in clients:
			client.disconnect_from()
		server.stop()
		return

	var bid_seat := int(room.bidTurnSeat)
	var bid_client = clients[bid_seat]
	var before_state_count: int = int(state_counts[0])
	clients_errors.clear()
	bid_client.send_action({ "action": "bid", "score": 3 })
	var bid_advanced := _pump(clients, 3000, func() -> bool:
		return int(room.bidTurnSeat) == (bid_seat + 1) % room.seats.size())
	_check(bid_advanced, "JSON/ENet 叫分动作推进到下一家")
	_check(room.bids[bid_seat] == 3, "JSON/ENet 叫分记录 3 分")
	_check(state_counts[0] > before_state_count, "叫分成功后客户端收到新状态")
	_check(_history_has_text(bid_client.state.get("history", []), "选择了 3 分"), "叫分历史随状态广播到达客户端")
	_check(clients_errors.is_empty(), "叫分没有收到服务端错误")

	# 补完叫分，直接结束询问。用真实 ENet 验证游戏中送礼，发送者也只收到一次动画事件。
	for offset in [1, 2]:
		var next_id := str(room.seats[(bid_seat + offset) % 3])
		server.game.handle_action({ "roomCode": room_code, "playerId": next_id, "action": "bid", "score": 0 })
	room.finish_post_landlord_decision()
	_check(room.phase == "playing", "送礼测试进入出牌阶段")
	var gift_events := [[], [], []]
	for index in 3:
		clients[index].event_received.connect(func(event: String, data: Dictionary) -> void:
			if event == "gift":
				gift_events[index].append(data))
	var original_turn: int = room.turnSeat
	var sender_charm_before := int(room.players["bid-p1"].charm)
	var sender_score_before: float = float(room.players["bid-p1"].score)
	var receiver_score_before: float = float(room.players["bid-p2"].score)
	var receiver_charm_before := int(room.players["bid-p2"].charm)
	var receiver_beans_before := int(room.players["bid-p2"].beans)
	var p3_score_before: float = float(room.players["bid-p3"].score)
	var p3_beans_before := int(room.players["bid-p3"].beans)
	for index in 3:
		var client_player: Dictionary = clients[index].state.players[index]
		if index == 0:
			client_player["score"] = sender_score_before
			client_player["beans"] = 10000
			client_player["charm"] = sender_charm_before
		elif index == 1:
			client_player["score"] = receiver_score_before
			client_player["beans"] = receiver_beans_before
			client_player["charm"] = receiver_charm_before
		else:
			client_player["score"] = p3_score_before
			client_player["beans"] = p3_beans_before
			client_player["charm"] = 1000
	clients[0].send_action({ "action": "gift", "targetSeat": 1, "itemId": "egg" })
	clients[1].send_action({ "action": "gift", "targetSeat": 2, "itemId": "flower" })
	_check(_pump(clients, 3000, func() -> bool:
		var all_received: bool = gift_events.all(func(events): return events.size() >= 2)
		var charm_synced: bool = int(room.players["bid-p1"].charm) == sender_charm_before - 1 and int(room.players["bid-p2"].charm) == receiver_charm_before - 100 and int(clients[0].state.players[0].charm) == sender_charm_before - 1 and int(clients[0].state.players[1].charm) == receiver_charm_before - 100
		return all_received and charm_synced),
		"三端收到鸡蛋和鲜花且魅力同步")
	for events in gift_events:
		_check(events.size() == 2 and events.any(func(e): return e.itemId == "flower" and e.fromSeat == 1 and e.toSeat == 2)
			and events.any(func(e): return e.itemId == "egg" and e.fromSeat == 0 and e.toSeat == 1),
			"礼物按目标各广播一次")
	_check(room.turnSeat == original_turn
			and float(room.players["bid-p1"].score) == sender_score_before
			and float(room.players["bid-p2"].score) == receiver_score_before
			and int(room.players["bid-p2"].charm) == receiver_charm_before - 100
			and int(room.players["bid-p2"].beans) == receiver_beans_before,
		"送礼只扣发送者魅力且不改变行动座位或接收者资源")

	# 继续发送其余四种礼物，核对高价魅力扣除、事件顺序和接收者资源不变。
	var extra_items := ["tomato", "silver", "gold", "diamond"]
	var expected_remaining_charm := sender_charm_before - 1 - 1001001010
	for item_id in extra_items:
		clients[0].send_action({ "action": "gift", "targetSeat": 2, "itemId": item_id })
	_check(_pump(clients, 3000, func() -> bool:
		var all_received: bool = gift_events.all(func(events): return events.size() >= 6)
		var charm_synced: bool = int(room.players["bid-p1"].charm) == expected_remaining_charm and int(clients[0].state.players[0].charm) == expected_remaining_charm
		return all_received and charm_synced),
		"三端均收到另外四种礼物且魅力余额同步为 %d" % expected_remaining_charm)
	for events in gift_events:
		var received: Array = events.slice(2).map(func(e): return e.itemId)
		_check(received == extra_items, "番茄、白银、黄金、钻石按顺序各到达一次")
	_check(float(room.players["bid-p1"].score) == sender_score_before
			and float(room.players["bid-p3"].score) == p3_score_before
			and int(room.players["bid-p3"].beans) == p3_beans_before,
		"六种礼物沿用现有魅力定价，不再转移积分")

	# 真实网络双向兑换：积分与欢乐豆固定 1:1，且不产生礼物事件。
	clients[0].send_action({"action": "exchangeResources", "direction": "scoreToBeans", "amount": 25})
	_check(_pump(clients, 3000, func() -> bool:
		var source_ok: bool = float(room.players["bid-p1"].score) == sender_score_before - 25.0
		var target_ok: bool = int(room.players["bid-p1"].beans) == 10025
		var client_score_ok: bool = float(clients[0].state.players[0].score) == sender_score_before - 25.0
		var client_beans_ok: bool = int(clients[0].state.players[0].beans) == 10025
		var client_charm_ok: bool = int(clients[0].state.players[0].charm) == expected_remaining_charm
		return source_ok and target_ok and client_score_ok and client_beans_ok and client_charm_ok),
		"积分按 1:1 兑换欢乐豆并同步到客户端")
	clients[0].send_action({"action": "exchangeResources", "direction": "beansToScore", "amount": 25})
	_check(_pump(clients, 3000, func() -> bool:
		var room_score_ok: bool = float(room.players["bid-p1"].score) == sender_score_before
		var room_beans_ok: bool = int(room.players["bid-p1"].beans) == 10000
		var client_score_ok: bool = float(clients[0].state.players[0].score) == sender_score_before
		var client_beans_ok: bool = int(clients[0].state.players[0].beans) == 10000
		return room_score_ok and room_beans_ok and client_score_ok and client_beans_ok),
		"欢乐豆按 1:1 换回积分并同步到客户端")
	_check(gift_events.all(func(events): return events.size() == 6),
		"资源兑换不会产生额外礼物事件")

	# 更新序号被人为打乱后，客户端应自动 resync 换全量并恢复状态
	clients[1]._state_seq = -99
	clients[0].send_action({ "action": "chat", "text": "同步测试" })
	_check(_pump(clients, 3000, func() -> bool: return int(clients[1]._state_seq) >= 1), "断档客户端的序号通过 resync 恢复")
	_check(_pump(clients, 3000, func() -> bool:
		return str(clients[1].state.get("phase", "")) == str(room.phase)), "断档客户端 resync 后状态完整")

	# 意外断线自动重连：同一身份自动回到原座位
	var reconnected_flags: Array = []
	var reconnect_failures: Array = []
	clients[1].reconnected.connect(func() -> void: reconnected_flags.append(true))
	clients[1].reconnect_failed.connect(func(reason: String) -> void: reconnect_failures.append(reason))
	var seat_before := int(room.players["bid-p2"]["seat"])
	clients[1].connection.destroy()
	clients[1].connection = null
	clients[1].server_peer = null
	clients[1]._connected = false
	clients[1]._begin_reconnect("测试断线")
	_check(bool(clients[1].reconnecting), "断线后进入自动重连")
	_check(_pump(clients, 15000, func() -> bool: return not reconnected_flags.is_empty()), "自动重连成功")
	_check(reconnect_failures.is_empty(), "自动重连没有失败回调")
	_check(int(clients[1].seat) == seat_before, "重连回到原座位（实际 %d）" % int(clients[1].seat))
	_check(str(clients[1].room_code) == room_code, "重连回到原房间")
	_check(not clients[1].state.is_empty() and int(clients[1].state.get("viewerSeat", -1)) == seat_before, "重连后状态是本人视角")
	_check(_pump(clients, 3000, func() -> bool:
		var current_room = server.game.rooms.get(room_code)
		return current_room != null and bool(current_room.players["bid-p2"]["connected"])), "服务器把重连玩家标记为在线")

	_check(gift_events[1].size() == 6, "断档同步和重连不会补播旧礼物")

	# 房间不存在时，重连应停止并回调失败（而不是凭空建房）
	var missing_failures: Array = []
	clients[2].reconnect_failed.connect(func(reason: String) -> void: missing_failures.append(reason))
	clients[2].connection.destroy()
	clients[2].connection = null
	clients[2].server_peer = null
	clients[2]._connected = false
	clients[2]._retry_join["roomCode"] = "ZZZZZZ"
	clients[2]._begin_reconnect("测试断线-房间不存在")
	_check(_pump(clients, 15000, func() -> bool: return not missing_failures.is_empty()), "房间不存在时自动重连回调失败")
	_check(str(clients[2].room_code) == "" and not bool(clients[2].reconnecting), "重连失败后客户端已清理状态")
	_check(not server.game.rooms.has("ZZZZZZ"), "重连被拒后没有凭空建出房间")

	for client in clients:
		client.disconnect_from()
	server.stop()
	server.queue_free()


func _run_callback_disconnect_test() -> void:
	server = EnetServer.new()
	root.add_child(server)
	var port := _start_random_port()
	_check(port != 0, "回调断线测试服务器绑定端口")
	if port == 0:
		return

	var client = _make_client()
	var closed: Array = []
	client.joined.connect(func(_payload: Dictionary) -> void:
		client.disconnect_from()
		closed.append(true))
	_check(client.connect_to("127.0.0.1", port, {
		"roomCode": "", "name": "回调断线测试", "playerId": "callback-p1", "mode": "classic3",
	}) == OK, "回调断线测试客户端发起连接")
	_check(_pump([client], 5000, func() -> bool: return not closed.is_empty()), "joined 回调内断开连接不报空引用")
	client.disconnect_from()
	server.stop()
	server.queue_free()


func _run_archives_test() -> void:
	server = EnetServer.new()
	root.add_child(server)
	var port := _start_random_port()
	_check(port != 0, "归档测试服务器绑定端口")
	if port == 0:
		return

	var client = _make_client()
	var joined: Array = []
	var results: Array = []
	client.joined.connect(func(_payload: Dictionary) -> void: joined.append(true))
	client.action_result.connect(func(action: String, data: Dictionary) -> void: results.append([action, data]))
	_check(client.connect_to("127.0.0.1", port, {
		"roomCode": "", "name": "归档甲", "playerId": "arc-p1", "mode": "classic3",
	}) == OK, "归档测试客户端发起连接")
	_check(_pump([client], 5000, func() -> bool: return not joined.is_empty()), "归档测试客户端加入房间")
	var room = server.game.rooms.get(client.room_code)
	if room == null:
		_check(false, "归档测试房间存在")
		client.disconnect_from()
		server.stop()
		server.queue_free()
		return

	# 按真实路径构造归档（内部会把 Card 序列化为字典），再经 ENet 往返一次。
	var Cards = preload("res://scripts/core/cards.gd")
	room.hands = [
		[Cards.Card.new("c1", 3, "S", "3", "3♠"), Cards.Card.new("c2", 5, "H", "5", "5♥")],
		[Cards.Card.new("c3", 17, "BJ", "大王", "大王")],
		[],
	]
	var setup_cards: Array = Cards.cards_to_dicts(room.hands[0])
	room.roundArchives.append(RoundArchive.build({
		"round": 1,
		"archivedAt": 111,
		"mode": room.mode_of(),
		"winnerSeat": 0,
		"settlement": null,
		"seats": room.seats.duplicate(),
		"hands": room.hands.duplicate(),
		"players": room.players.duplicate(),
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"cardsPlayed": [0, 0, 0],
		"bombsPlayed": [0, 0, 0],
		"finishedOrder": [],
		"history": [
			{ "ts": 1, "round": 1, "text": "开局身份：甲（地主）", "event": {
				"type": "setup",
				"players": [{ "name": "甲", "role": "地主", "entitlement": 1 }],
				"landlordGroups": [{
					"groupId": "g1", "index": 1, "seat": 0, "name": "甲", "role": "地主",
					"cards": setup_cards,
				}],
			} },
		],
	}))

	client.send_action({ "action": "archives" })
	var arrived := _pump([client], 5000, func() -> bool: return not results.is_empty())
	_check(arrived, "客户端收到 archives 动作结果")
	if not results.is_empty():
		var payload: Dictionary = results[0][1]
		var archives: Array = payload.get("archives", [])
		_check(str(results[0][0]) == "archives", "结果动作名为 archives")
		_check(archives.size() == 1, "归档结果包含一局")
		if archives.size() == 1:
			var archive: Dictionary = archives[0]
			t_check_archive_wire(client, archive)
	client.disconnect_from()
	server.stop()
	server.queue_free()


func t_check_archive_wire(client, archive: Dictionary) -> void:
	var remaining: Array = archive.get("remainingHands", [])
	_check(remaining.size() == 1, "归档剩余手牌只覆盖有牌座位")
	var card_ok := true
	var display_ok := true
	for hand in remaining:
		for card in hand.get("cards", []):
			if typeof(card) != TYPE_DICTIONARY:
				card_ok = false
			elif str(card.get("display", "")) == "":
				display_ok = false
	_check(card_ok, "经 ENet 传输的归档卡牌仍是字典")
	_check(display_ok, "归档卡牌保留 display 牌面")
	var events: Array = archive.get("events", [])
	var setup_group_cards_ok := true
	for entry in events:
		var event = entry.get("event")
		if typeof(event) == TYPE_DICTIONARY and str(event.get("type", "")) == "setup":
			for group in event.get("landlordGroups", []):
				for card in group.get("cards", []):
					if typeof(card) != TYPE_DICTIONARY:
						setup_group_cards_ok = false
	_check(setup_group_cards_ok, "开局事件地主牌经 ENet 传输仍是字典")


func _history_has_text(entries: Array, needle: String) -> bool:
	for entry in entries:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("text", "")).contains(needle):
			return true
	return false


func _start_random_port() -> int:
	for _attempt in 8:
		var candidate := randi_range(30000, 45000)
		if server.start(candidate) == OK:
			return candidate
	return 0

func _finish() -> void:
	if failures.is_empty():
		print("ALL NET TESTS PASSED")
		quit(0)
	else:
		printerr("NET TESTS FAILED: %d" % failures.size())
		quit(1)


func _run_spectator_test() -> void:
	server = EnetServer.new()
	root.add_child(server)
	var port := _start_random_port()
	var host = _make_client()
	var errors := []
	host.action_error.connect(func(action, message, _details): errors.append([action, message]))
	host.connect_to("127.0.0.1", port, {"name": "房主", "mode": "classic3"})
	_check(_pump([host], 3000, func(): return host.room_code != ""), "房主创建观战测试房间")
	host.send_action({"action": "addBots", "aiLevel": "advanced"})
	_check(_pump([host], 3000, func(): return host.state.get("canStart", false)), "观战前补齐座位")
	host.send_action({"action": "enableAiMatch", "aiLevel": "advanced"})
	_check(_pump([host], 3000, func(): return host.state.get("isSpectator", false)), "纯 AI 开局后房主转为观众")
	host.send_action({"action": "setSpectatorView", "seat": 1})
	_check(_pump([host], 3000, func(): return host.state.get("spectatorViewSeat") == 1), "纯 AI 观战切换视角")
	var guest = _make_client()
	guest.connect_watch("127.0.0.1", port, {"name": "观众", "roomCode": host.room_code})
	_check(_pump([host, guest], 3000, func(): return guest.state.get("isSpectator", false)), "房外观众直接加入纯 AI 对局")
	guest.send_action({"action": "setSpectatorView", "seat": 2})
	_check(_pump([host, guest], 3000, func(): return guest.state.get("spectatorViewSeat") == 2), "房外观众切换视角")
	_check(_pump([host, guest], 3000, func():
		var profiles: Array = host.state.get("spectatorProfiles", [])
		var seats: Array = host.state.get("spectatorViewSeats", [])
		return host.state.get("spectatorCount") == 2 and profiles.size() == 2 \
			and seats.size() == 2 and profiles[1].get("name") == "观众" and seats[1] == 2
	), "另一观众实时收到新视角与在线人数")
	guest.leave()
	_check(_pump([host, guest], 3000, func(): return host.state.get("spectatorCount") == 1), "退出观战后在线人数即时回落")
	guest.disconnect_from()
	_check(errors.is_empty(), "观战动作无错误 %s" % [errors])
	host.disconnect_from()
	server.stop()


func _run_account_avatar_test() -> void:
	server = EnetServer.new()
	root.add_child(server)
	var port := _start_random_port()
	var storage := "user://avatar-net-%d.json" % Time.get_ticks_usec()
	server.configure_storage(storage)
	var registered: Dictionary = server.house_store.register_account("头像账号", "test-avatar-password")
	var account_id := str(registered.get("account", {}).get("accountId", ""))
	var device_id := str(registered.get("deviceId", ""))
	var login: Dictionary = server.house_store.login(account_id, "test-avatar-password", device_id)
	var token := str(login.get("sessionToken", ""))
	_check(not token.is_empty(), "创建头像测试账号并登录")
	var pixels := PackedByteArray()
	pixels.resize(AccountAvatar.PIXEL_BYTES)
	pixels.fill(255)
	var avatar := Marshalls.raw_to_base64(pixels)
	var profile_client = _make_client()
	var connected := [false]
	profile_client.connected_to_server.connect(func() -> void: connected[0] = true)
	var results: Array = []
	var session_results: Dictionary = {}
	profile_client.house_result.connect(func(action: String, result: Dictionary) -> void:
		if action == "setAvatar":
			results.append(result)
		elif action in ["resume", "logout"]:
			session_results[action] = result
	)
	profile_client.connect_service("127.0.0.1", port)
	_check(_pump([profile_client], 3000, func(): return connected[0]), "连接头像服务")
	profile_client.send_house_request("resume", {"sessionToken": token})
	_check(_pump([profile_client], 3000, func(): return session_results.has("resume"))
		and session_results["resume"].get("account", {}).get("accountId") == account_id, "ENet 恢复已保存的账号会话")
	profile_client.send_house_request("setAvatar", {"avatar": avatar})
	_check(_pump([profile_client], 3000, func(): return results.size() == 1) \
		and not bool(results[0].get("ok", false)), "拒绝未登录上传头像")
	profile_client.send_house_request("setAvatar", {"sessionToken": token, "avatar": "invalid"})
	_check(_pump([profile_client], 3000, func(): return results.size() == 2) \
		and not bool(results[1].get("ok", false)), "拒绝无效头像数据")
	profile_client.send_house_request("setAvatar", {"sessionToken": token, "avatar": avatar})
	_check(_pump([profile_client], 3000, func(): return results.size() == 3) \
		and results[2].get("avatar", "") == avatar, "登录账号上传头像")
	server.house_store.load_state()
	var restored: Dictionary = server.house_store.validate_session(token)
	_check(restored.get("account", {}).get("avatar", "") == avatar, "头像随账号持久化并重新载入")

	var host = _make_client()
	host.connect_to("127.0.0.1", port, {"name": "房主", "houseSessionToken": token})
	_check(_pump([host], 3000, func(): return not host.room_code.is_empty()), "头像账号进房")
	_check(host.state.get("playerAvatars", {}).get(host.player_id, "") == avatar, "席位公开账号头像")
	var seated = _make_client()
	seated.connect_to("127.0.0.1", port, {"name": "魔女客人", "roomCode": host.room_code, "avatarMode": "witch"})
	_check(_pump([host, seated], 3000, func():
		return seated.seat >= 0 and bool(host.state.get("players", [])[seated.seat].get("isDemonPrincess", false))
	), "非房主入座时同桌看到魔女头像选择")
	seated.send_action({"action": "setAvatar", "avatarMode": "profile"})
	_check(_pump([host, seated], 3000, func():
		return not bool(host.state.get("players", [])[seated.seat].get("isDemonPrincess", false))
	), "非房主切回普通头像后同桌实时更新")
	var guest = _make_client()
	guest.connect_watch("127.0.0.1", port, {"name": "有头像的观众", "roomCode": host.room_code, "houseSessionToken": token})
	_check(_pump([host, guest], 3000, func(): return guest.spectator_pending), "进入待审批观战")
	_check(not guest.state.has("spectatorProfiles") and host.state.get("spectatorCount") == 0, "待审批观众不计入在线人数且不可读取名单")
	host.send_action({"action": "approveSpectate", "requestId": guest.request_id})
	_check(_pump([host, guest], 3000, func():
		var profiles: Array = guest.state.get("spectatorProfiles", [])
		return host.state.get("spectatorCount") == 1 and profiles.size() == 1 \
			and profiles[0].get("avatar") == avatar and profiles[0].get("name") == "有头像的观众"
	), "批准后房主看到人数，观众收到昵称和账号头像")
	_check(host.state.get("spectatorProfiles", []).is_empty(), "牌手快照只显示观战人数")

	profile_client.send_house_request("setAvatar", {"sessionToken": token, "avatar": ""})
	_check(_pump([profile_client], 3000, func(): return results.size() == 4) \
		and bool(results[3].get("ok", false)), "账号可以恢复默认头像")
	host.disconnect_from()
	guest.disconnect_from()
	seated.disconnect_from()
	profile_client.send_house_request("logout", {"sessionToken": token})
	_check(_pump([profile_client], 3000, func(): return session_results.has("logout"))
		and session_results["logout"].get("ok") == true and server.house_store.validate_session(token).is_empty(),
		"ENet 登出后旧会话在服务端失效")
	profile_client.disconnect_from()
	server.stop()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(storage))
