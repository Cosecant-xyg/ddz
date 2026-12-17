extends RefCounted
## 加倍卡、明牌询问与阶段超时回归。

const Room = preload("res://scripts/room/room.gd")
const Actions = preload("res://scripts/room/actions.gd")
const State = preload("res://scripts/room/state.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")
const ServerTickController = preload("res://scripts/server/server_tick_controller.gd")
const LandlordSelectionTimeout = preload("res://scripts/server/landlord_selection_timeout.gd")
const DoubleCardActions = preload("res://scripts/server/double_card_actions.gd")
const OpenHandActions = preload("res://scripts/server/open_hand_actions.gd")


static func title() -> String:
	return "加倍卡与明牌询问"


static func run(t) -> bool:
	_decision_permissions_and_multipliers(t)
	_decision_timeout(t)
	_landlord_selection_timeout(t)
	_tick_phase_timeout(t)
	return true


static func make_room(t, code: String = "DECIDE", count: int = 3) -> Room:
	var room := Room.new(code, "classic3")
	room.hostId = "p0"
	for seat in count:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": seat == count - 1,
			"score": 100,
			"joinedAt": 0,
		}
	room.make_round()
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.hands[0] = t.cards([[3, 2], [4, 2]])
	room.hands[1] = t.cards([[5, 2], [6, 2]])
	room.hands[2] = t.cards([[7, 2], [8, 2]])
	room.phase = "postLandlordDecision"
	room.turnSeat = null
	room.phaseDeadline = 0
	return room


static func _decision_permissions_and_multipliers(t) -> void:
	var room := make_room(t, "DECIDE-ACT")
	var snapshot := State.build_state(room, "p0")
	t.eq(snapshot.get("phase"), "postLandlordDecision", "询问阶段进入快照")
	t.eq(int(snapshot.get("phaseTimeoutMs", 0)), 5000, "询问阶段快照给出 5 秒时限")
	t.eq(snapshot.get("canUseDoubleCard"), true, "真人可以提交加倍卡")
	t.eq(snapshot.get("canDeclareOpenHand"), true, "真人可以提交明牌")

	var double_result: Dictionary = Actions.handle(room, "p0", { "action": "useDoubleCard" })
	t.eq(bool(double_result.get("ok", false)), true, "Actions 路由 useDoubleCard")
	t.eq(room.multiplier, 2, "加倍卡倍率 ×2")
	t.eq(room.roundScore, 20, "加倍卡总分 ×2")
	t.ok(room.doubleCardSeats.has(0), "加倍卡记录到座位状态")
	t.eq(str(room.lastAction.get("type", "")), "doubleCard", "加倍同步记录为可播报动作")
	t.eq(int(room.lastAction.get("seat", -1)), 0, "加倍动作携带座位")
	t.eq(bool(State.build_state(room, "p0").get("yourDoubleCard", false)), true, "快照反映本人已加倍")

	var duplicate: Dictionary = Actions.handle(room, "p0", { "action": "useDoubleCard" })
	t.eq(bool(duplicate.get("ok", false)), false, "同一玩家不能重复使用加倍卡")
	t.eq(str(duplicate.get("error", "")), "本局已经使用加倍卡", "重复加倍卡错误文案")
	var bot_result: Dictionary = DoubleCardActions.use(room, room.players["p2"])
	t.eq(bool(bot_result.get("ok", false)), false, "AI 拒绝使用加倍卡")
	t.eq(str(bot_result.get("error", "")), "AI 不会主动使用加倍卡", "AI 加倍卡错误文案")

	var open_result: Dictionary = Actions.handle(room, "p0", { "action": "declareOpenHand" })
	t.eq(bool(open_result.get("ok", false)), true, "加倍后可继续明牌")
	t.eq(room.multiplier, 4, "加倍卡与明牌叠加为 x4")
	t.eq(room.roundScore, 40, "叠加后总分为 40")
	t.eq(str(room.lastAction.get("type", "")), "openHand", "明牌同步记录为可播报动作")
	t.eq(int(room.lastAction.get("seat", -1)), 0, "明牌动作携带座位")
	t.eq(room.phase, "postLandlordDecision", "选择期间不会提前进入出牌")
	var duplicate_open: Dictionary = Actions.handle(room, "p0", { "action": "declareOpenHand" })
	t.eq(str(duplicate_open.get("error", "")), "本局已经明牌", "重复明牌错误文案")
	var bot_open: Dictionary = OpenHandActions.declare(room, room.players["p2"])
	t.eq(str(bot_open.get("error", "")), "AI 不会主动明牌", "AI 明牌错误文案")

	room.landlordSeats = [0]
	room.hands[1] = t.cards([[9, 1]])
	room.phase = "playing"
	var late_double: Dictionary = Actions.handle(room, "p1", { "action": "useDoubleCard" })
	t.eq(bool(late_double.get("ok", false)), false, "进入出牌阶段后不能再加倍")
	t.eq(str(late_double.get("error", "")), "当前不是加倍/明牌询问阶段", "非询问阶段错误文案")
	var late_open: Dictionary = Actions.handle(room, "p1", { "action": "declareOpenHand" })
	t.eq(bool(late_open.get("ok", false)), false, "进入出牌阶段后不能再明牌")
	t.eq(str(late_open.get("error", "")), "当前不是加倍/明牌询问阶段", "非询问阶段明牌错误文案")


static func _decision_timeout(t) -> void:
	var room := make_room(t, "DECIDE-TIMER")
	room.use_double_card(room.players["p0"])
	room.phaseDeadline = 1234
	t.eq(room.finish_post_landlord_decision(true), true, "5 秒到期结束询问")
	t.eq(room.phase, "playing", "询问超时后进入出牌阶段")
	t.eq(room.multiplier, 2, "超时保留已选择的加倍卡")
	t.eq(room.roundScore, 20, "超时保留已选择的加倍结果")
	t.eq(room.openHandSeats.is_empty(), true, "未选择明牌则默认不明牌")
	t.eq(room.doubleCardSeats.has(0), true, "已选择加倍状态保留")
	t.eq(room.phaseDeadline, 0, "进入出牌时清空询问截止时间")

	var untouched := make_room(t, "DECIDE-DEFAULT")
	t.eq(untouched.finish_post_landlord_decision(true), true, "无人选择时询问正常超时")
	t.eq(untouched.multiplier, 1, "无人选择时默认不翻倍")
	t.eq(untouched.roundScore, 10, "无人选择时保持基础总分")
	t.eq(untouched.openHandSeats.is_empty(), true, "无人选择时默认不明牌")


static func _landlord_selection_timeout(t) -> void:
	var room := Room.new("SELECT-TIMEOUT", "six3")
	room.hostId = "p0"
	for seat in 6:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id, "name": "P%d" % seat, "seat": seat,
			"connected": true, "isBot": seat > 0, "score": 100, "joinedAt": 0,
		}
	room.make_round()
	room.landlordSeats = [0, 3]
	room.landlordEntitlements = [1, 0, 0, 1, 0, 0]
	room.hands[0] = t.cards([[3, 2]])
	room.hands[3] = t.cards([[4, 2]])
	room.hands[1] = t.cards([[5, 2]])
	room.hands[2] = t.cards([[6, 2]])
	room.hands[4] = t.cards([[7, 2]])
	room.hands[5] = t.cards([[8, 2]])
	var groups: Array = []
	groups.append({ "id": "group-1", "cards": t.cards([[9, 3]]), "claimedBy": null })
	groups.append({ "id": "group-2", "cards": t.cards([[10, 3]]), "claimedBy": null })
	room.landlordGroups = groups
	room.bottomCards = []
	for group in groups:
		room.bottomCards.append_array(group["cards"])
	room.phase = "landlordCardSelection"
	room.phaseDeadline = 0

	var before_hands := []
	for hand in room.hands:
		before_hands.append(hand.size())
	var result := LandlordSelectionTimeout.assign_remaining(room)
	t.eq(int(result.get("assigned", 0)), 2, "地主选牌超时随机补齐剩余 2 组")
	t.eq(result.get("finished", false), true, "随机补齐后结束选牌阶段")
	t.eq(room.phase, "postLandlordDecision", "选牌超时后进入加倍/明牌询问")
	for group in room.landlordGroups:
		t.ok(group.get("claimedBy") != null, "超时后每组地主牌都有归属")
	var added := 0
	for seat in room.hands.size():
		added += room.hands[seat].size() - int(before_hands[seat])
	t.eq(added, 6, "超时补齐不会丢失或重复手牌")
	var claimed := {}
	for group in room.landlordGroups:
		claimed[int(group["claimedBy"])] = int(claimed.get(int(group["claimedBy"]), 0)) + 1
	t.ok(int(claimed.get(0, 0)) <= 1 and int(claimed.get(3, 0)) <= 1, "地主名额分配不超过预定名额")


static func _tick_phase_timeout(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := make_room(t, "DECIDE-TICK")
	room.use_double_card(room.players["p0"])
	rooms[room.code] = room
	scheduler.sync_phase_timer(room)
	t.eq(room.phaseDeadline, 6000, "5 秒询问截止时间写入 Room")
	var broadcasts: Array = []
	var stats := ServerTickController.run(
		rooms, scheduler, 6001, func(target, _now = -1): broadcasts.append(target),
	)
	t.eq(int(stats.get("phaseTimeouts", 0)), 1, "tick 统计一次阶段限时")
	t.eq(broadcasts.size(), 1, "阶段超时广播一次")
	t.eq(room.phase, "playing", "5 秒超时自动结束询问并进入出牌")
	t.eq(room.multiplier, 2, "超时后仍保留已经选择的加倍卡")
