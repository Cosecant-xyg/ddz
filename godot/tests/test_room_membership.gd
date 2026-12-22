extends RefCounted
## 房间成员协调测试：归一化、入座/重连、断线与离开清理。

const RoomMembership = preload("res://scripts/server/room_membership.gd")
const Room = preload("res://scripts/room/room.gd")


static func title() -> String:
	return "房间成员协调"


static func run(t) -> bool:
	_normalization(t)
	_join_and_reconnect(t)
	_replace_disconnected(t)
	_rejections(t)
	_leave(t)
	_disconnect(t)
	_ready_auto_sync(t)
	return true


static func _normalization(t) -> void:
	t.eq(RoomMembership.normalize_room_code(" ab-c 12 "), "ABC12", "房间号仅保留字母数字并转大写")
	t.eq(RoomMembership.normalize_room_code("abcdefghijk"), "ABCDEFGH", "房间号最多保留八位")
	t.eq(RoomMembership.normalize_name("  小  明  "), "小 明", "昵称压缩连续空格")
	t.eq(RoomMembership.normalize_name(""), "玩家", "空昵称使用默认值")
	t.ok(RoomMembership.normalize_player_id("p1") == "p1", "已有玩家 ID 保持不变")
	t.ok(RoomMembership.normalize_player_id("").begins_with("p-"), "空玩家 ID 自动生成")
	t.eq(RoomMembership.generate_room_code().length(), 6, "自动生成的房间号为六位")


static func _join_and_reconnect(t) -> void:
	var room := Room.new("JOIN1", "classic3")
	var first := RoomMembership.join(room, "p1", "甲", true, true, 1000)
	t.eq(first["ok"], true, "首名玩家加入成功")
	t.eq(first["seat"], 0, "首名玩家坐入零号位")
	t.eq(first["reconnected"], false, "首名玩家不是重连")
	t.eq(room.hostId, "p1", "首名玩家成为主机")
	t.eq(room.players["p1"]["joinedAt"], 1000, "加入时间使用注入值")
	t.eq(room.players["p1"]["isDebug"], true, "首次加入记录调试标记")
	t.eq(room.players["p1"]["isDemonPrincess"], true, "首名房主默认使用魔女头像")

	var reconnect := RoomMembership.join(room, "p1", "甲改名", false, true, 2000)
	t.eq(reconnect["ok"], true, "重连成功")
	t.eq(reconnect["reconnected"], true, "识别为重连")
	t.eq(reconnect["seat"], 0, "重连保持原座位")
	t.eq(room.players["p1"]["name"], "甲改名", "重连更新昵称")
	t.eq(room.players["p1"]["isDebug"], false, "重连可覆盖调试标记")
	t.eq(room.players["p1"]["joinedAt"], 1000, "重连不覆盖首次加入时间")
	t.eq(room.player_count(), 1, "重连不新增成员")
	room.players["p1"]["isDemonPrincess"] = false
	RoomMembership.join(room, "p1", "甲改名", false, false, 2500)
	t.eq(room.players["p1"]["isDemonPrincess"], false, "重连不覆盖房主已选头像")

	var plain_reconnect := RoomMembership.join(room, "p1", "甲改名", false, false, 3000)
	t.eq(room.players["p1"]["isDebug"], false, "未传调试字段时保留现有调试标记")
	t.eq(plain_reconnect["ok"], true, "省略调试字段的重连仍成功")


static func _replace_disconnected(t) -> void:
	var room := Room.new("JOIN2", "classic3")
	RoomMembership.join(room, "host", "主机", false, false, 1000)
	RoomMembership.join(room, "offline", "掉线者", false, false, 1001)
	RoomMembership.join(room, "third", "丙", false, false, 1002)
	room.phase = "ended"
	RoomMembership.mark_disconnected(room, "offline")
	var replacement := RoomMembership.join(room, "new", "补位", false, false, 1003)
	t.eq(replacement["ok"], true, "满员但有人掉线时允许替换")
	t.eq(replacement["seat"], 1, "新玩家补入掉线座位")
	t.ok(not room.players.has("offline"), "被替换的掉线成员已移除")
	t.eq(room.seats[1], "new", "座位记录新玩家")
	t.eq(replacement["clearAutoRestart"], true, "结束后加入要求取消自动重开")


static func _rejections(t) -> void:
	var room := Room.new("JOIN3", "classic3")
	room.kickedIds["kicked"] = true
	var blocked := RoomMembership.join(room, "kicked", "被踢者")
	t.eq(blocked["statusCode"], 403, "被踢玩家不能重新加入")

	room.phase = "playing"
	var during_game := RoomMembership.join(room, "p1", "新玩家")
	t.eq(during_game["statusCode"], 409, "对局中新玩家不能加入")

	room.phase = "waiting"
	RoomMembership.join(room, "p1", "甲")
	RoomMembership.join(room, "p2", "乙")
	RoomMembership.join(room, "p3", "丙")
	var full := RoomMembership.join(room, "p4", "丁")
	t.eq(full["statusCode"], 409, "满员房间拒绝新玩家")
	t.ok(str(full["error"]).contains("房间已满"), "满员错误说明可操作原因")


static func _leave(t) -> void:
	var room := Room.new("LEAVE1", "classic3")
	RoomMembership.join(room, "host", "主机")
	RoomMembership.join(room, "p2", "乙")
	var guest := RoomMembership.leave(room, "p2")
	t.eq(guest["handled"], true, "普通成员离开被处理")
	t.eq(guest["hostLeft"], false, "普通成员离开不关闭房间")
	t.eq(guest["emptied"], false, "仍有成员时不标记空房")
	t.ok(not room.players.has("p2"), "普通成员已从玩家表移除")
	t.eq(room.seats[1], null, "普通成员座位已清空")

	var host := RoomMembership.leave(room, "host")
	t.eq(host["handled"], true, "主机离开被处理")
	t.eq(host["hostLeft"], true, "主机离开关闭房间")
	t.eq(host["hostName"], "主机", "主机离开结果携带昵称")
	t.eq(room.player_count(), 0, "主机离开后成员表已清空")

	var playing_room := Room.new("LEAVE2", "classic3")
	RoomMembership.join(playing_room, "host", "主机")
	RoomMembership.join(playing_room, "p2", "乙")
	playing_room.phase = "playing"
	var reset := RoomMembership.leave(playing_room, "p2")
	t.eq(reset["handled"], true, "对局中成员离开被处理")
	t.eq(playing_room.phase, "waiting", "对局中有成员离开会回到等待")


static func _disconnect(t) -> void:
	var room := Room.new("DISC1", "classic3")
	RoomMembership.join(room, "p1", "甲")
	var result := RoomMembership.mark_disconnected(room, "p1")
	t.eq(result["handled"], true, "在线成员断线被标记")
	t.eq(room.players["p1"]["connected"], false, "断线后成员标记为离线")
	t.eq(room.seats[0], "p1", "断线保留原座位")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("断线了")),
		"断线写入房间历史")
	var repeated := RoomMembership.mark_disconnected(room, "p1")
	t.eq(repeated["handled"], false, "重复断线不重复写历史")

static func _ready_auto_sync(t) -> void:
	var room := Room.new("READY1", "classic3")
	RoomMembership.join(room, "host", "主机")
	RoomMembership.join(room, "guest", "客人")
	t.eq(room.players["guest"]["ready"], true, "新加入玩家自动准备")
	room.players["guest"]["ready"] = false
	room.phase = "waiting"
	RoomMembership.join(room, "guest", "客人")
	t.eq(room.players["guest"]["ready"], true, "等待阶段重连自动准备")
	room.players["guest"]["ready"] = false
	room.phase = "ended"
	RoomMembership.join(room, "guest", "客人")
	t.eq(room.players["guest"]["ready"], true, "结束阶段重连自动准备")
	room.players["guest"]["ready"] = false
	room.phase = "playing"
	RoomMembership.join(room, "guest", "客人")
	t.eq(room.players["guest"]["ready"], false, "对局中重连不改变准备状态")
	room.phase = "waiting"
	var added := room.add_simulated_users("classic")
	t.ok(added > 0, "空位可补充 AI")
	var bots_ready := true
	for player in room.players.values():
		if bool(player.get("isBot", false)) and not bool(player.get("ready", false)):
			bots_ready = false
	t.ok(bots_ready, "AI 席位自动准备")
