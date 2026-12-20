extends RefCounted
## 服务端动作控制器测试：路由、校验、特殊动作与普通动作后的计时/广播顺序。

const Room = preload("res://scripts/room/room.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")
const ServerActionController = preload("res://scripts/server/server_action_controller.gd")


static func title() -> String:
	return "服务端动作控制器"


static func run(t) -> bool:
	_validation(t)
	_room_event(t)
	_hint_and_auto_play(t)
	_archives(t)
	_normal_action(t)
	_set_ready_action(t)
	return true


static func _setup(rooms: Dictionary) -> Room:
	var room := Room.new("ACT01", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "connected": true, "isBot": false, "score": 100 },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "connected": true, "isBot": false, "score": 100 },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "connected": true, "isBot": false, "score": 100 },
	}
	room.hostId = "p0"
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.bids = [null, null, null]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	rooms[room.code] = room
	return room


static func _validation(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	var broadcasts: Array = []
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "NOPE", "playerId": "p0", "action": "recommend",
	}, scheduler, func(room): broadcasts.append(room))
	t.eq(outcome["response"]["statusCode"], 400, "不存在房间返回 400")
	t.eq(broadcasts.size(), 0, "校验失败不广播")

	_setup(rooms)
	outcome = ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "missing", "action": "recommend",
	}, scheduler, func(room): broadcasts.append(room))
	t.eq(outcome["response"]["statusCode"], 403, "非房间成员返回 403")


static func _room_event(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	_setup(rooms)
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p0", "action": "escapeClose",
	}, scheduler, func(_room): pass)
	t.eq(outcome["response"]["ok"], true, "房间事件动作成功")
	t.eq(outcome["roomEvent"]["event"], "escapeClose", "房间事件保留事件名")
	t.ok(int(outcome["roomEvent"]["data"]["ts"]) > 0, "房间事件携带时间戳")


static func _hint_and_auto_play(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _setup(rooms)
	room.phase = "playing"
	room.turnSeat = 0
	room.hands[0] = [t.card(3, "S"), t.card(4, "H")]
	var broadcasts: Array = []
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p0", "action": "recommend",
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "提示动作成功")
	t.ok(outcome["response"]["recommendation"] != null, "提示返回候选")
	t.eq(broadcasts.size(), 0, "提示不广播、不重置回合计时")

	outcome = ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p0", "action": "toggleAutoPlay", "enabled": true,
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "托管开关成功")
	t.eq(broadcasts.size(), 1, "托管开关广播一次")
	t.ok(room.autoPlaySeats.has(0), "托管状态写入房间")
	t.ok(int(scheduler.runtime(room)["autoPlayAt"]) > 0, "开启托管后写入预览截止时间")


static func _archives(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	var room := _setup(rooms)
	room.roundArchives.append({
		"round": 1,
		"winnerCamp": "landlord",
		"players": [{ "id": "p0", "seat": 0, "name": "玩家0", "role": "地主", "isBot": false, "score": 110 }],
	})
	var broadcasts: Array = []
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p1", "action": "archives",
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "归档查询成功")
	t.eq(outcome["response"]["archives"].size(), 1, "归档查询返回全部归档")
	t.eq(outcome["response"]["archives"][0]["round"], 1, "归档内容透传")
	t.eq(broadcasts.size(), 0, "归档查询不广播、不重置计时")

static func _normal_action(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _setup(rooms)
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var broadcasts: Array = []
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p0", "action": "bid", "score": 1,
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "普通动作成功")
	t.eq(broadcasts.size(), 1, "普通动作广播一次")
	t.eq(room.bids[0], 1, "普通动作写入房间")
	t.eq(outcome["response"]["state"]["bids"][0], 1, "响应携带最新状态")

static func _set_ready_action(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _setup(rooms)
	room.phase = "ended"
	room.players["p1"]["ready"] = false
	room.autoRestartAt = 9000
	var broadcasts: Array = []
	var outcome := ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p1", "action": "setReady", "ready": true,
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "setReady 普通动作成功")
	t.eq(broadcasts.size(), 1, "setReady 成功后广播一次")
	t.eq(room.players["p1"]["ready"], true, "setReady 写入准备状态")
	t.eq(room.autoRestartAt, 9000, "准备不会清理自动重开")
	room.players["p1"]["ready"] = true
	room.autoRestartAt = 9000
	outcome = ServerActionController.handle(rooms, {
		"roomCode": "ACT01", "playerId": "p1", "action": "setReady", "ready": false,
	}, scheduler, func(target): broadcasts.append(target))
	t.eq(outcome["response"]["ok"], true, "取消准备动作成功")
	t.eq(room.autoRestartAt, 0, "取消准备会清理自动重开")
