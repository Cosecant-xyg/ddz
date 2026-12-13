extends RefCounted
## 房间会话控制器测试：加入时的房间创建/身份归一化与退出效果标记。

const Room = preload("res://scripts/room/room.gd")
const RoomSessionController = preload("res://scripts/server/room_session_controller.gd")


static func title() -> String:
	return "房间会话控制器"


static func run(t) -> bool:
	_join_creates_room(t)
	_join_reuses_room(t)
	_join_rejection_does_not_leak_room(t)
	_leave_guest_and_host(t)
	_leave_missing_is_noop(t)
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