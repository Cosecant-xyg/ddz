extends RefCounted
## 明牌机制回归：首次出牌前权限、倍率、快照公开范围、动作路由与回合计时不变。

const Actions = preload("res://scripts/room/actions.gd")
const OpenHandActions = preload("res://scripts/server/open_hand_actions.gd")
const OpenHandRules = preload("res://scripts/room/open_hand_rules.gd")
const Room = preload("res://scripts/room/room.gd")
const Scoring = preload("res://scripts/core/scoring.gd")
const State = preload("res://scripts/room/state.gd")


static func title() -> String:
	return "明牌机制"


static func run(t) -> bool:
	_rule_permissions(t)
	_multiplier_and_history(t)
	_snapshot_visibility(t)
	_action_routing(t)
	_round_reset(t)
	return true


static func make_room(t, code: String = "OPEN") -> Room:
	var room := Room.new(code, "classic3")
	room.hostId = "p0"
	for seat in 3:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": seat == 2,
			"score": 100,
			"joinedAt": 0,
		}
	room.phase = "playing"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.hands[0] = t.cards([[3, 1], [4, 1], [5, 1]])
	room.hands[1] = t.cards([[6, 1], [7, 1], [8, 1]])
	room.hands[2] = t.cards([[9, 1], [10, 1], [11, 1]])
	room.turnSeat = 0
	room.turnDeadline = 123456789
	return room


static func _rule_permissions(t) -> void:
	var room := make_room(t, "OPEN-RULE")
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), true, "首手前真人可以明牌")
	room.phase = "bidding"
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "非出牌阶段不能明牌")
	room.phase = "playing"
	room.playedCards.append(t.card(3))
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "首手后不能明牌")
	room.playedCards = []
	t.eq(OpenHandRules.can_declare(room, room.players["p2"]), false, "AI 不能明牌")
	room.openHandSeats[0] = true
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "同一玩家不能重复明牌")
	room.openHandSeats = {}
	room.hands[0] = []
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "空手牌不能明牌")


static func _multiplier_and_history(t) -> void:
	var room := make_room(t, "OPEN-SCORE")
	var deadline: int = room.turnDeadline
	var turn: int = room.turnSeat
	room.declare_open_hand(room.players["p0"])
	t.eq(room.roundScore, 20, "首名明牌把 10 分翻到 20")
	t.eq(room.multiplier, 2, "首名明牌把倍率翻到 x2")
	t.eq(room.turnSeat, turn, "明牌不改变当前出牌座位")
	t.eq(room.turnDeadline, deadline, "明牌不重置回合计时")
	room.declare_open_hand(room.players["p1"])
	t.eq(room.roundScore, 40, "第二名明牌继续翻倍到 40")
	t.eq(room.multiplier, 4, "第二名明牌继续翻倍到 x4")
	var open_events: Array = []
	for entry in room.history:
		var event = entry.get("event")
		if typeof(event) == TYPE_DICTIONARY and str(event.get("type", "")) == "openHand":
			open_events.append(event)
	t.eq(open_events.size(), 2, "历史记录两条 openHand 事件")
	if open_events.size() == 2:
		t.eq(int(open_events[0].get("factor", 0)), 2, "历史事件记录明牌倍率 2")
		t.eq(int(open_events[0].get("seat", -1)), 0, "历史记录第一名明牌座位")
		t.eq(int(open_events[1].get("seat", -1)), 1, "历史记录第二名明牌座位")



static func _snapshot_visibility(t) -> void:
	var room := make_room(t, "OPEN-VIEW")
	room.declare_open_hand(room.players["p0"])
	room.declare_open_hand(room.players["p1"])
	var viewer0: Dictionary = State.build_state(room, "p0")
	t.eq(viewer0.get("openHandSeats"), [0, 1], "快照列出所有明牌座位")
	t.eq(viewer0.get("openHands", []).size(), 1, "明牌者只能看到另一位明牌者")
	var entry: Dictionary = viewer0.get("openHands", [])[0]
	t.eq(int(entry.get("seat", -1)), 1, "公开条目指向其他明牌者")
	t.eq(entry.get("cards", []).size(), 3, "公开条目包含实时手牌")
	var viewer2: Dictionary = State.build_state(room, "p2")
	t.eq(viewer2.get("openHands", []).size(), 2, "未明牌玩家可查看所有明牌者")
	var before := int(viewer2.get("openHands", [])[1].get("cards", []).size())
	room.hands[1].remove_at(0)
	var after_state: Dictionary = State.build_state(room, "p2")
	t.eq(after_state.get("openHands", [])[1].get("cards", []).size(), before - 1, "明牌者出牌后公开手牌同步减少")
	t.eq(viewer0.get("canDeclareOpenHand"), false, "已明牌者快照不再显示明牌按钮")


static func _action_routing(t) -> void:
	var room := make_room(t, "OPEN-ACTION")
	var ok: Dictionary = Actions.handle(room, "p0", { "action": "declareOpenHand" })
	t.eq(bool(ok.get("ok", false)), true, "Actions 路由 declareOpenHand")
	t.eq(bool(ok.get("state", {}).get("openHandSeats", []).has(0)), true, "动作响应携带更新后的快照")
	var duplicate: Dictionary = Actions.handle(room, "p0", { "action": "declareOpenHand" })
	t.eq(bool(duplicate.get("ok", false)), false, "重复明牌返回错误")
	t.eq(str(duplicate.get("error", "")), "本局已经明牌", "重复明牌错误文案明确")
	var bot_error: Dictionary = OpenHandActions.declare(room, room.players["p2"])
	t.eq(bool(bot_error.get("ok", false)), false, "AI 明牌用例层拒绝")
	t.eq(str(bot_error.get("error", "")), "AI 不会主动明牌", "AI 明牌错误文案明确")


static func _round_reset(t) -> void:
	var room := make_room(t, "OPEN-RESET")
	room.declare_open_hand(room.players["p0"])
	room.round = 1
	room.phase = "ended"
	room.make_round()
	t.eq(room.openHandSeats.is_empty(), true, "新局清空明牌座位")
	t.eq(room.roundScore, Scoring.BASE_SCORE, "新局恢复基础总分")
	t.eq(room.multiplier, 1, "新局恢复基础倍率")
	room.declare_open_hand(room.players["p0"])
	room.reset_to_waiting()
	t.eq(room.openHandSeats.is_empty(), true, "回到等待阶段清空明牌座位")