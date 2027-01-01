extends RefCounted
## 房间会话控制器测试：加入时的房间创建/身份归一化与退出效果标记。

const Room = preload("res://scripts/room/room.gd")
const RoomSessionController = preload("res://scripts/server/room_session_controller.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")
const SpectatorState = preload("res://scripts/room/spectator_state.gd")
const State = preload("res://scripts/room/state.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")
const ServerActionController = preload("res://scripts/server/server_action_controller.gd")


static func title() -> String:
	return "房间会话控制器"


static func run(t) -> bool:
	_join_creates_room(t)
	_join_reuses_room(t)
	_join_rejection_does_not_leak_room(t)
	_leave_guest_and_host(t)
	_leave_missing_is_noop(t)
	_spectator_request_and_pure_ai(t)
	_spectator_policy_and_approval(t)
	_spectator_expiry_and_disconnect(t)
	_leave_seat_to_spectate(t)
	_spectator_server_actions(t)
	_pending_snapshot_is_safe(t)
	return true


static func _join_creates_room(t) -> void:
	var rooms := {}
	var result := RoomSessionController.join(rooms, {
		"roomCode": " ab-12 ",
		"name": "  小明  ",
		"playerId": "p1",
		"mode": "classic3",
	}, 1000)
	t.eq(result["ok"], true, "首次加入成功")
	t.eq(result["roomCode"], "AB12", "房间号归一化")
	t.eq(result["playerId"], "p1", "玩家 ID 归一化")
	t.eq(result["seat"], 0, "首名玩家坐入零号位")
	t.eq(result["created"], true, "首次加入创建房间")
	t.eq(rooms.has("AB12"), true, "房间写入容器")
	t.eq(rooms["AB12"].players["p1"]["name"], "小明", "昵称归一化")
	t.eq(rooms["AB12"].players["p1"]["joinedAt"], 1000, "使用注入时间")


static func _join_reuses_room(t) -> void:
	var rooms := {}
	var first := RoomSessionController.join(rooms, {
		"roomCode": "ROOM1", "name": "主机", "playerId": "host", "mode": "classic3",
	})
	var room: Room = first["room"]
	var second := RoomSessionController.join(rooms, {
		"roomCode": "ROOM1", "name": "玩家二", "playerId": "p2", "mode": "six3",
	})
	t.eq(second["ok"], true, "第二名玩家加入成功")
	t.eq(second["created"], false, "复用已有房间")
	t.eq(second["room"], room, "返回同一房间实例")
	t.eq(room.modeId, "classic3", "已有房间不被新请求模式覆盖")

	var reconnect := RoomSessionController.join(rooms, {
		"roomCode": "ROOM1", "name": "玩家二改名", "playerId": "p2", "mode": "classic3",
	})
	t.eq(reconnect["reconnected"], true, "重连结果标记正确")
	t.eq(room.seat_of("p2"), 1, "重连保持原座位")
	t.eq(room.player_count(), 2, "重连不新增成员")

	var generated := RoomSessionController.join({}, {
		"name": "路人", "playerId": "p3", "mode": "classic3",
	})
	t.eq(str(generated["roomCode"]).length(), 6, "空房间号自动生成六位")
	t.eq(generated["room"].players["p3"]["seat"], 0, "自动房间正常入座")


static func _join_rejection_does_not_leak_room(t) -> void:
	var rooms := {}
	var room := Room.new("FULL1", "classic3")
	room.kickedIds["blocked"] = true
	rooms["FULL1"] = room
	var result := RoomSessionController.join(rooms, {
		"roomCode": "FULL1", "name": "被踢者", "playerId": "blocked", "mode": "classic3",
	})
	t.eq(result["statusCode"], 403, "成员拒绝结果原样返回")
	t.eq(room.player_count(), 0, "拒绝加入不改变成员")


static func _leave_guest_and_host(t) -> void:
	var rooms := {}
	RoomSessionController.join(rooms, {
		"roomCode": "LEAVE1", "name": "主机", "playerId": "host", "mode": "classic3",
	})
	RoomSessionController.join(rooms, {
		"roomCode": "LEAVE1", "name": "客人", "playerId": "guest", "mode": "classic3",
	})
	var room: Room = rooms["LEAVE1"]
	var guest := RoomSessionController.leave(rooms, {
		"roomCode": "LEAVE1", "playerId": "guest",
	})
	t.eq(guest["handled"], true, "普通成员退出被处理")
	t.eq(guest["removeRoom"], false, "普通成员退出保留房间")
	t.eq(guest["hostLeft"], false, "普通成员退出不关闭房间")
	t.eq(room.players.has("guest"), false, "普通成员已移除")

	var host := RoomSessionController.leave(rooms, {
		"roomCode": "LEAVE1", "playerId": "host",
	})
	t.eq(host["handled"], true, "主机退出被处理")
	t.eq(host["hostLeft"], true, "主机退出关闭房间")
	t.eq(host["removeRoom"], true, "主机退出要求删除房间")
	t.eq(host["clearAllAutoPlay"], true, "主机退出清理全部托管")
	t.eq(host["clearBotTimer"], true, "主机退出清理机器人排程")
	t.eq(host["hostName"], "主机", "主机退出携带昵称")
	t.eq(room.player_count(), 0, "主机退出后房间成员清空")


static func _leave_missing_is_noop(t) -> void:
	var rooms := {}
	var missing_room := RoomSessionController.leave(rooms, {
		"roomCode": "NOPE", "playerId": "p1",
	})
	t.eq(missing_room["ok"], true, "退出不存在房间幂等成功")
	t.eq(missing_room["handled"], false, "不存在房间不执行清理")

	RoomSessionController.join(rooms, {
		"roomCode": "LEAVE2", "name": "主机", "playerId": "host", "mode": "classic3",
	})
	var missing_player := RoomSessionController.leave(rooms, {
		"roomCode": "LEAVE2", "playerId": "missing",
	})
	t.eq(missing_player["handled"], false, "不存在成员不执行清理")
	t.eq(rooms.has("LEAVE2"), true, "无操作退出不删除房间")


static func _spectator_request_and_pure_ai(t) -> void:
	var rooms := {}
	var room := Room.new("WATCH1", "classic3")
	room.hostId = "p1"
	room.phase = "playing"
	room.seats = ["p1", "p2", "p3"]
	room.players = {
		"p1": {"id": "p1", "seat": 0, "isBot": false},
		"p2": {"id": "p2", "seat": 1, "isBot": false},
		"p3": {"id": "p3", "seat": 2, "isBot": false},
	}
	rooms["WATCH1"] = room
	var pending := RoomSessionController.watch_room(rooms, {
		"roomCode": "WATCH1", "name": "观众", "playerId": "watch",
	})
	t.eq(pending["ok"], true, "房外观战申请进入等待审批")
	t.eq(pending["spectatorPending"], true, "观战申请保持待审批状态")
	var request_id := str(pending["requestId"])
	var denied := SpectatorController.resolve_request(room, request_id, "p1", false)
	t.eq(denied["denied"], true, "房主可以拒绝观战申请")
	var cooldown := RoomSessionController.watch_room(rooms, {
		"roomCode": "WATCH1", "name": "观众", "playerId": "watch",
	})
	t.eq(cooldown["statusCode"], 429, "拒绝后五分钟内不能再次申请")
	var ai_room := Room.new("WATCH2", "classic3")
	ai_room.phase = "playing"
	ai_room.aiOnlyMode = true
	ai_room.seats = ["b0", "b1", "b2"]
	ai_room.players = {
		"b0": {"id": "b0", "seat": 0, "isBot": true},
		"b1": {"id": "b1", "seat": 1, "isBot": true},
		"b2": {"id": "b2", "seat": 2, "isBot": true},
	}
	rooms["WATCH2"] = ai_room
	var accepted := RoomSessionController.watch_room(rooms, {
		"roomCode": "WATCH2", "playerId": "watch-ai",
	})
	t.eq(accepted["ok"], true, "纯 AI 对局允许实时观战")
	t.eq(accepted["spectatorPending"], false, "纯 AI 对局自动批准")
	t.eq(accepted["seat"], -1, "观众不占用牌桌座位")

static func _make_waiting_room(code: String, policy: String = "host_only") -> Room:
	var room := Room.new(code, "classic3")
	room.phase = "waiting"
	room.hostId = "host"
	room.spectatorPolicy = policy
	room.seats = ["host", "guest", "third"]
	room.players = {
		"host": {"id": "host", "name": "房主", "seat": 0, "isBot": false, "connected": true},
		"guest": {"id": "guest", "name": "客人", "seat": 1, "isBot": false, "connected": true},
		"third": {"id": "third", "name": "第三人", "seat": 2, "isBot": false, "connected": true},
	}
	room.connections = {"host": true, "guest": true, "third": true}
	return room


static func _spectator_policy_and_approval(t) -> void:
	var open_room := _make_waiting_room("SPEC1", "open")
	var auto := SpectatorController.request_access(open_room, "open-watch", 1000)
	t.eq(auto["ok"], true, "开放策略允许观战申请")
	t.eq(auto["approved"], true, "开放策略自动批准")
	t.eq(auto["spectatorPending"], false, "自动批准不是待审批")
	t.eq(open_room.spectatorIds.has("open-watch"), true, "自动批准写入观众集合")
	t.eq(int(open_room.spectatorViews["open-watch"]), 0, "默认观看房主席位")

	var room := _make_waiting_room("SPEC2", "host_only")
	var pending := SpectatorController.request_access(room, "watch-1", 1000)
	t.eq(pending["ok"], true, "仅房主批准策略生成申请")
	t.eq(pending["spectatorPending"], true, "仅房主批准进入待审批")
	var request_id := str(pending["requestId"])
	var denied_by_guest := SpectatorController.resolve_request(room, request_id, "guest", true, 1001)
	t.eq(denied_by_guest["statusCode"], 403, "非房主不能审批观战")
	t.eq(room.spectatorRequests.has(request_id), true, "越权审批保留原申请")
	var accepted := SpectatorController.resolve_request(room, request_id, "host", true, 1002)
	t.eq(accepted["ok"], true, "房主可以批准观战")
	t.eq(accepted["approved"], true, "批准结果标记正确")
	t.eq(room.spectatorIds.has("watch-1"), true, "批准后写入观众集合")
	t.eq(room.spectatorRequests.has(request_id), false, "批准后删除申请")

	var disabled_room := _make_waiting_room("SPEC3", "disabled")
	var blocked := SpectatorController.request_access(disabled_room, "blocked-watch", 1000)
	t.eq(blocked["statusCode"], 403, "禁用观战拒绝普通房间申请")
	var ai_room := Room.new("SPEC4", "classic3")
	ai_room.phase = "playing"
	ai_room.aiOnlyMode = true
	ai_room.seats = ["b0", "b1", "b2"]
	ai_room.players = {
		"b0": {"id": "b0", "seat": 0, "isBot": true},
		"b1": {"id": "b1", "seat": 1, "isBot": true},
		"b2": {"id": "b2", "seat": 2, "isBot": true},
	}
	ai_room.spectatorPolicy = "disabled"
	var ai_allowed := SpectatorController.request_access(ai_room, "ai-watch", 1000)
	t.eq(ai_allowed["ok"], true, "纯 AI 对局不受禁用策略限制")
	t.eq(ai_allowed["spectatorPending"], false, "纯 AI 观战自动批准")

	var policy_room := _make_waiting_room("SPEC5", "host_only")
	t.eq(SpectatorController.set_policy(policy_room, "guest", "open")["statusCode"], 403,
		"非房主不能修改观战策略")
	t.eq(SpectatorController.set_policy(policy_room, "host", "open")["ok"], true,
		"等待阶段房主可以修改观战策略")
	t.eq(SpectatorController.set_policy(policy_room, "host", "disabled")["ok"], true,
		"等待阶段房主可以关闭观战")
	t.eq(SpectatorController.set_policy(policy_room, "host", "bogus")["statusCode"], 400,
		"非法观战策略返回 400")
	policy_room.phase = "playing"
	t.eq(SpectatorController.set_policy(policy_room, "host", "open")["statusCode"], 403,
		"对局中不能修改观战策略")


static func _spectator_expiry_and_disconnect(t) -> void:
	var room := _make_waiting_room("SPEC6", "host_only")
	var first := SpectatorController.request_access(room, "expire-resolve", 1000)
	var first_id := str(first["requestId"])
	var expired := SpectatorController.resolve_request(room, first_id, "host", true, 121001)
	t.eq(expired["statusCode"], 410, "过期审批返回 410")
	t.eq(expired["expired"], true, "过期审批标记 expired")
	t.eq(room.spectatorRequests.has(first_id), false, "审批过期后删除申请")

	var second := SpectatorController.request_access(room, "expire-maint", 1000)
	var second_id := str(second["requestId"])
	var events := SpectatorController.maintenance(room, 121001)
	var expired_event := false
	for event in events:
		if str(event.get("type", "")) == "expired" and str(event.get("requestId", "")) == second_id:
			expired_event = true
	t.eq(expired_event, true, "定时维护发送申请过期事件")
	t.eq(room.spectatorRequests.has(second_id), false, "定时维护删除过期申请")

	var pending := SpectatorController.request_access(room, "disconnect-pending", 1000)
	var pending_id := str(pending["requestId"])
	var pending_result := SpectatorController.disconnect_spectator(room, "disconnect-pending")
	t.eq(pending_result["role"], SpectatorState.ROLE_PENDING_SPECTATOR, "待审批断开角色正确")
	t.eq(pending_result["removedPending"], true, "待审批断开删除申请")
	t.eq(room.spectatorRequests.has(pending_id), false, "断开的待审批申请已清理")

	var approved := SpectatorController.request_access(room, "disconnect-approved", 1000)
	var approved_id := str(approved["requestId"])
	SpectatorController.resolve_request(room, approved_id, "host", true, 1001)
	room.spectatorConnections["disconnect-approved"] = 7
	var approved_result := SpectatorController.disconnect_spectator(room, "disconnect-approved")
	t.eq(approved_result["keptApproval"], true, "已批准观众断开保留观战资格")
	t.eq(room.spectatorConnections.has("disconnect-approved"), false, "已批准观众断开清理连接")
	t.eq(room.spectatorIds.has("disconnect-approved"), true, "已批准观众断开保留观众集合")


static func _leave_seat_to_spectate(t) -> void:
	var room := _make_waiting_room("SPEC7", "host_only")
	room.openHandSeats[1] = true
	room.doubleCardSeats[1] = true
	room.autoPlaySeats[1] = true
	room.keepAutoPlaySeats[1] = true
	var result := SpectatorController.leave_seat_to_spectate(room, "guest")
	t.eq(result["ok"], true, "等待阶段非房主可以离座观战")
	t.eq(result["spectator"], true, "离座后成为观众")
	t.eq(room.seats[1], null, "离座清空牌桌座位")
	t.eq(room.players.has("guest"), false, "离座移除玩家记录")
	t.eq(room.connections.has("guest"), false, "离座移除玩家连接")
	t.eq(room.spectatorIds.has("guest"), true, "离座写入观众集合")
	t.eq(room.openHandSeats.has(1), false, "离座清理明牌标记")
	t.eq(room.doubleCardSeats.has(1), false, "离座清理加倍标记")
	t.eq(room.autoPlaySeats.has(1), false, "离座清理托管标记")
	t.eq(room.keepAutoPlaySeats.has(1), false, "离座清理保留托管标记")
	t.eq(room.history.back().get("text", "").contains("离座观战"), true, "离座观战写入历史")
	var state := State.build_state(room, "guest")
	t.eq(state["viewerRole"], SpectatorState.ROLE_SPECTATOR, "离座后的快照角色是观众")
	t.eq(state["isSpectator"], true, "离座后的快照是实时观战")
	t.eq(state["yourHand"].is_empty(), true, "离座观众没有手牌")
	t.eq(SpectatorController.leave_seat_to_spectate(room, "host")["statusCode"], 403,
		"房主不能离座观战")
	room.phase = "playing"
	t.eq(SpectatorController.leave_seat_to_spectate(room, "third")["statusCode"], 409,
		"对局开始后不能离座观战")


static func _spectator_server_actions(t) -> void:
	var room := _make_waiting_room("SPEC8", "host_only")
	room.spectatorIds["watch"] = true
	room.spectatorViews["watch"] = 0
	var rooms := {"SPEC8": room}
	var scheduler := ServerTickScheduler.new()
	var broadcasts: Array = []
	var broadcast := func(room_arg) -> void: broadcasts.append(room_arg)
	var bid_outcome := ServerActionController.handle(rooms, {
		"roomCode": "SPEC8", "playerId": "watch", "action": "bid", "score": 1,
	}, scheduler, broadcast)
	t.eq(bid_outcome["response"]["statusCode"], 403, "观众不能执行叫分等牌局动作")
	var archives_outcome := ServerActionController.handle(rooms, {
		"roomCode": "SPEC8", "playerId": "watch", "action": "archives",
	}, scheduler, broadcast)
	t.eq(archives_outcome["response"]["ok"], true, "观众可以查询牌谱归档")
	var view_outcome := ServerActionController.handle(rooms, {
		"roomCode": "SPEC8", "playerId": "watch", "action": "setSpectatorView", "seat": 1,
	}, scheduler, broadcast)
	t.eq(view_outcome["response"]["ok"], true, "观众可以切换观看席位")
	t.eq(view_outcome["response"]["state"]["spectatorViewSeat"], 1, "切换视角返回正确快照席位")
	t.eq(broadcasts.size(), 1, "切换视角广播给同房观众")
	broadcasts.clear()
	var policy_outcome := ServerActionController.handle(rooms, {
		"roomCode": "SPEC8", "playerId": "host", "action": "setSpectatorPolicy", "policy": "open",
	}, scheduler, broadcast)
	t.eq(policy_outcome["response"]["ok"], true, "服务端动作入口可以设置观战策略")
	t.eq(policy_outcome["response"].has("state"), true, "策略修改响应携带状态")
	t.eq(broadcasts.size(), 1, "策略修改只广播一次")


static func _pending_snapshot_is_safe(t) -> void:
	var room := _make_waiting_room("SPEC9", "host_only")
	var pending := SpectatorController.request_access(room, "watch", 1000)
	t.eq(pending["spectatorPending"], true, "安全快照测试先生成待审批申请")
	room.hands = [[], [], []]
	room.chatMessages = [{"name": "房主", "text": "秘密聊天"}]
	room.history = [{"text": "秘密历史"}]
	room.currentCards = [{"id": "secret-card"}]
	room.playedCards = [{"rank": 3}]
	var state := State.build_state(room, "watch")
	t.eq(state["spectatorPending"], true, "待审批快照保持待审批标记")
	t.eq(state["isSpectator"], false, "待审批不能冒充已批准观众")
	t.eq(state["yourHand"].is_empty(), true, "待审批快照不泄露手牌")
	t.eq(state["chatMessages"].is_empty(), true, "待审批快照不泄露聊天")
	t.eq(state["history"].is_empty(), true, "待审批快照不泄露历史")
	t.eq(state["socialGiftItems"].is_empty(), true, "待审批快照不泄露礼物")
	t.eq(state.has("playedCounts"), false, "待审批快照不包含出牌计数")
	t.eq(state.has("currentCards"), false, "待审批快照不包含当前出牌")