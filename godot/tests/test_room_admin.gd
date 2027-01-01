extends RefCounted
## 房间管理用例测试：权限、阶段限制、换座、踢人、测试配置与开局校验。

const Modes = preload("res://scripts/core/modes.gd")
const Room = preload("res://scripts/room/room.gd")
const RoomAdmin = preload("res://scripts/server/room_admin.gd")

static func title() -> String:
	return "房间管理用例"

static func _room(mode_id: String = "classic3") -> Room:
	var room := Room.new("ADMIN", mode_id)
	var count := int(room.mode_of()["playerCount"])
	for seat in count:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": seat > 0,
			"score": 100,
			"joinedAt": 0,
		}
	room.hostId = "p0"
	return room

static func run(t) -> bool:
	_self_move(t)
	_admin_move_and_kick(t)
	_test_config(t)
	_add_bots(t)
	_rename_bot(t)
	_start_round(t)
	_ready_and_start_rules(t)
	_avatar_setting(t)
	return true

static func _self_move(t) -> void:
	var room := _room()
	room.seats[2] = null
	room.players.erase("p2")
	var moved := RoomAdmin.move_self(room, "p0", room.players["p0"], { "targetSeat": 2 })
	t.eq(moved["ok"], true, "普通玩家可以移动到空位")
	t.eq(room.seats[2], "p0", "去空位后本人位于目标座位")
	t.eq(room.seats[0], null, "去空位后原座位被清空")
	t.eq(int(room.players["p0"]["seat"]), 2, "去空位后本人座位字段同步")
	var swapped := RoomAdmin.move_self(room, "p0", room.players["p0"], { "targetSeat": 1 })
	t.eq(swapped["ok"], true, "玩家可与已入座玩家交换")
	t.eq(room.seats[2], "p1", "交换后原座位为对方")
	t.eq(room.seats[1], "p0", "交换后目标座位为本人")
	t.eq(int(room.players["p0"]["seat"]), 1, "本人座位字段同步")
	t.eq(int(room.players["p1"]["seat"]), 2, "对方座位字段同步")
	var same_seat := RoomAdmin.move_self(room, "p0", room.players["p0"], { "targetSeat": 1 })
	t.eq(same_seat["statusCode"], 400, "不能与自己交换座位")
	room.phase = "playing"
	var too_late := RoomAdmin.move_self(room, "p0", room.players["p0"], { "targetSeat": 0 })
	t.eq(too_late["statusCode"], 409, "对局中不能换座")
	room.phase = "waiting"
	var bot := RoomAdmin.move_self(room, "p1", room.players["p1"], { "targetSeat": 0 })
	t.eq(bot["statusCode"], 403, "机器人不能自主换座")
	var invalid := RoomAdmin.move_self(room, "p0", room.players["p0"], { "targetSeat": 99 })
	t.eq(invalid["statusCode"], 400, "越界目标座位被拒绝")

static func _admin_move_and_kick(t) -> void:
	var room := _room()
	room.seats[2] = null
	room.players.erase("p2")
	var denied := RoomAdmin.move_seat(room, "p1", { "fromSeat": 1, "targetSeat": 2 })
	t.eq(denied["statusCode"], 403, "非主机不能调整座位")
	var moved := RoomAdmin.move_seat(room, "p0", { "fromSeat": 1, "targetSeat": 2 })
	t.eq(moved["ok"], true, "主机可移动玩家到空位")
	t.eq(room.seats[2], "p1", "主机移动后目标座位正确")
	var swapped := RoomAdmin.move_seat(room, "p0", { "fromSeat": 0, "targetSeat": 2, "swap": true })
	t.eq(swapped["ok"], true, "主机可交换两个座位")
	t.eq(room.seats[0], "p1", "交换后零号位为 P1")
	t.eq(room.seats[2], "p0", "交换后二号位为主机")

	var kick_room := _room()
	var human_id = kick_room.seats[1]
	kick_room.players[human_id]["isBot"] = false
	var kicked := RoomAdmin.kick(kick_room, "p0", 0, { "seat": 1 })
	t.eq(kicked["ok"], true, "主机可移除真人")
	t.eq(kicked["kickedId"], human_id, "返回被移除玩家 ID")
	t.eq(kick_room.kickedIds.has(human_id), true, "真人被加入禁入列表")
	t.eq(kick_room.seats[1], null, "被移除玩家座位清空")
	var self_kick := RoomAdmin.kick(kick_room, "p0", 0, { "seat": 0 })
	t.eq(self_kick["statusCode"], 400, "主机不能移除自己")
	var empty_kick := RoomAdmin.kick(kick_room, "p0", 0, { "seat": 1 })
	t.eq(empty_kick["statusCode"], 404, "空座位不能移除玩家")
	var bot_room := _room()
	var bot := RoomAdmin.kick(bot_room, "p0", 0, { "seat": 1 })
	t.eq(bot["ok"], true, "主机可移除机器人")
	t.eq(bot_room.kickedIds.size(), 0, "机器人不进禁入列表")

static func _test_config(t) -> void:
	var room := _room("six3test")
	var denied := RoomAdmin.set_test_config(room, "p1", { "config": { "farmerHandCount": 26, "landlordWinNeed": 1 } })
	t.eq(denied["statusCode"], 403, "非主机不能修改测试配置")
	var updated := RoomAdmin.set_test_config(room, "p0", {
		"config": { "farmerHandCount": 26, "landlordWinNeed": 1, "farmerWinNeed": "auto", "landlordCardsVisible": false },
	})
	t.eq(updated["ok"], true, "主机可以修改测试配置")
	t.eq(int(room.testConfig["farmerHandCount"]), 26, "测试配置已写入农民手牌数")
	var invalid := RoomAdmin.set_test_config(room, "p0", { "config": { "farmerHandCount": 27, "landlordWinNeed": 1 } })
	t.eq(invalid["ok"], false, "非法测试配置被拒绝")
	var normal := _room()
	var not_test := RoomAdmin.set_test_config(normal, "p0", { "config": Modes.DEFAULT_TEST_CONFIG })
	t.eq(not_test["statusCode"], 409, "普通模式不能修改测试配置")

static func _add_bots(t) -> void:
	var room := Room.new("BOTS", "classic3")
	room.hostId = "p0"
	room.seats[0] = "p0"
	room.players["p0"] = {
		"id": "p0", "name": "P0", "seat": 0, "connected": true, "isBot": false, "score": 100, "joinedAt": 0,
	}
	var added := RoomAdmin.add_bots(room)
	t.eq(added["ok"], true, "空位足够时可补 AI")
	t.eq(int(added["added"]), 2, "补满剩余两个座位")
	var full := RoomAdmin.add_bots(room)
	t.eq(full["statusCode"], 409, "满员时补 AI 返回冲突")
	room.phase = "playing"
	var busy := RoomAdmin.add_bots(room)
	t.eq(busy["statusCode"], 409, "对局中不能补 AI")

static func _rename_bot(t) -> void:
	var room := _room()
	var body := { "targetId": "p1", "name": "  战神  " }
	var original_name := str(room.players.p1.name)
	room.players.p2.isBot = false
	t.eq(RoomAdmin.rename_bot(room, "p2", body).statusCode, 403, "非房主不能改名")
	t.eq(RoomAdmin.rename_bot(room, "p0", { "targetId": "p2", "name": "战神" }).statusCode, 403,
		"不能修改真人名字")
	for invalid in ["   ", "战\n神", "一".repeat(17), 3]:
		t.eq(RoomAdmin.rename_bot(room, "p0", { "targetId": "p1", "name": invalid }).statusCode, 403,
			"AI 改名请求一律被拒绝")
	room.players.p1.aiLevel = "advanced"
	RoomAdmin.move_seat(room, "p0", { "fromSeat": 1, "targetSeat": 2, "swap": true })
	room.phase = "playing"
	room.turnSeat = 2
	room.turnDeadline = 8899
	t.eq(RoomAdmin.rename_bot(room, "p0", body).statusCode, 403, "房主也不能修改 AI 名字")
	t.eq(room.players[room.seats[2]].name, original_name, "AI 名字保持不变")
	t.eq(room.players.p1.aiLevel, "advanced", "拒绝改名不影响策略")
	t.eq([room.turnSeat, room.turnDeadline, room.players.p1.score], [2, 8899, 100],
		"拒绝改名不影响牌权、计时和分数")
	room.phase = "ended"
	RoomAdmin.kick(room, "p0", 0, { "seat": 2 })
	t.eq(RoomAdmin.rename_bot(room, "p0", body).statusCode, 403, "机器人离开后仍统一拒绝改名动作")

static func _avatar_setting(t) -> void:
	var room := _room()
	room.phase = "playing"
	room.players["p0"]["isDemonPrincess"] = true
	room.players["p1"]["isBot"] = false
	t.eq(RoomAdmin.set_avatar(room, "p1", { "avatarMode": "witch" }).ok, true,
		"非房主可在设置中使用魔女头像")
	t.eq(room.players.p1.isDemonPrincess, true, "非房主魔女偏好写回自己的席位")
	t.eq(RoomAdmin.set_avatar(room, "p1", { "avatarMode": "invalid" }).statusCode, 400,
		"拒绝未知头像显示方式")
	t.eq(RoomAdmin.set_avatar(room, "p2", {"avatarMode": "witch"}).statusCode, 403,
		"AI 座位不能提交玩家头像偏好")
	t.eq(RoomAdmin.set_avatar(room, "missing", { "avatarMode": "witch" }).statusCode, 403,
		"未入座者不能设置魔女头像")
	t.eq(RoomAdmin.set_avatar(room, "p0", {}).statusCode, 400,
		"更换头像必须显式提供布尔值")
	t.eq(RoomAdmin.set_avatar(room, "p0", { "isDemonPrincess": "false" }).statusCode, 400,
		"头像设置拒绝字符串布尔值")
	var switched := RoomAdmin.set_avatar(room, "p0", { "isDemonPrincess": false })
	t.eq(switched["ok"] and room.players["p0"]["isDemonPrincess"] == false, true,
		"房主可在对局中切换为默认头像")
	var restored := RoomAdmin.set_avatar(room, "p0", { "isDemonPrincess": true })
	t.eq(restored["ok"] and room.players["p0"]["isDemonPrincess"] == true, true,
		"房主可重新切换为魔女头像")


static func _start_round(t) -> void:
	var room := _room()
	var started := RoomAdmin.start_round(room, "p0", "start")
	t.eq(started["ok"], true, "满员在线时开始成功")
	t.eq(room.phase, "bidding", "开局进入叫分")
	var during := RoomAdmin.start_round(room, "p0", "start")
	t.eq(during["statusCode"], 409, "对局中不能再次开始")
	var test_room := _room("six3test")
	var denied := RoomAdmin.start_round(test_room, "p1", "start")
	t.eq(denied["statusCode"], 403, "测试模式只能由主机开始")
	test_room.players["p2"]["connected"] = false
	var offline := RoomAdmin.start_round(test_room, "p0", "start")
	t.eq(offline["statusCode"], 409, "有成员离线时不能开始")

static func _ready_and_start_rules(t) -> void:
	var room := _room()
	# 该用例验证真人准备门槛；机器人由规则视为始终就绪。
	for seat in [1, 2]:
		room.players[room.seats[seat]]["isBot"] = false
	for player in room.players.values():
		player["ready"] = false
	var waiting := RoomAdmin.start_round(room, "p0", "start")
	t.eq(waiting["statusCode"], 409, "非房主未全部准备时房主不能开始")
	t.eq(RoomAdmin.set_ready(room, "p0", { "ready": true }).ok, false, "房主不能设置准备")
	t.eq(RoomAdmin.set_ready(room, room.seats[1], { "ready": "yes" }).statusCode, 400, "准备值必须是布尔")
	room.players[room.seats[1]]["isBot"] = true
	t.eq(RoomAdmin.set_ready(room, room.seats[1], {}).statusCode, 403, "机器人无需手动准备")
	room.players[room.seats[1]]["isBot"] = false
	var ready := RoomAdmin.set_ready(room, room.seats[1], { "ready": true })
	t.eq(ready["ok"] and bool(room.players[room.seats[1]]["ready"]), true, "非房主可以准备")
	var cancel := RoomAdmin.set_ready(room, room.seats[1], { "ready": false })
	t.eq(cancel["ok"] and bool(cancel.get("clearAutoRestart", false)), true, "取消准备会请求清理自动重开")
	t.eq(bool(room.players[room.seats[1]]["ready"]), false, "取消准备写入玩家状态")
	room.players[room.seats[1]]["ready"] = true
	room.players[room.seats[2]]["ready"] = true
	room.phase = "ended"
	var restarted := RoomAdmin.start_round(room, "p0", "restart")
	t.eq(restarted["ok"], true, "全员准备后房主可开始下一局")
	room.phase = "playing"
	t.eq(RoomAdmin.set_ready(room, room.seats[1], { "ready": false }).statusCode, 409, "对局中不能取消准备")
