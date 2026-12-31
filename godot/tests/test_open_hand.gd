extends RefCounted
## 明牌机制回归：首次出牌前权限、倍率、快照公开范围、动作路由与回合计时不变。

const Actions = preload("res://scripts/room/actions.gd")
const OpenHandActions = preload("res://scripts/server/open_hand_actions.gd")
const OpenHandRules = preload("res://scripts/room/open_hand_rules.gd")
const Room = preload("res://scripts/room/room.gd")
const Scoring = preload("res://scripts/core/scoring.gd")
const State = preload("res://scripts/room/state.gd")
const StateHands = preload("res://scripts/room/state_hands.gd")
const RoundArchive = preload("res://scripts/game/round_archive.gd")
const ServerActionController = preload("res://scripts/server/server_action_controller.gd")
const TableMatchState = preload("res://scripts/ui/table_match_state.gd")


static func title() -> String:
	return "明牌机制"


static func run(t) -> bool:
	_rule_permissions(t)
	_multiplier_and_history(t)
	_snapshot_visibility(t)
	_action_routing(t)
	_round_reset(t)
	_spectator_privacy(t)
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
	room.phase = "postLandlordDecision"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.hands[0] = t.cards([[3, 1], [4, 1], [5, 1]])
	room.hands[1] = t.cards([[6, 1], [7, 1], [8, 1]])
	room.hands[2] = t.cards([[9, 1], [10, 1], [11, 1]])
	room.turnSeat = null
	room.turnDeadline = 0
	return room


static func _rule_permissions(t) -> void:
	var room := make_room(t, "OPEN-RULE")
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), true, "询问阶段真人可以明牌")
	room.phase = "bidding"
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "非询问阶段不能明牌")
	room.phase = "playing"
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "进入出牌后不能再明牌")
	room.phase = "postLandlordDecision"
	t.eq(OpenHandRules.can_declare(room, room.players["p2"]), false, "AI 不能明牌")
	room.openHandSeats[0] = true
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "同一玩家不能重复明牌")
	room.openHandSeats = {}
	room.hands[0] = []
	t.eq(OpenHandRules.can_declare(room, room.players["p0"]), false, "空手牌不能明牌")


static func _multiplier_and_history(t) -> void:
	var room := make_room(t, "OPEN-SCORE")
	room.declare_open_hand(room.players["p0"])
	t.eq(room.roundScore, 20, "首名明牌把 10 分翻到 20")
	t.eq(room.multiplier, 2, "首名明牌把倍率翻到 x2")
	t.eq(room.phase, "postLandlordDecision", "明牌不提前结束询问阶段")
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
	t.eq(room.phase, "postLandlordDecision", "动作路由错误不改变询问阶段")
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

static func _spectator_privacy(t) -> void:
	var room := make_room(t, "SPEC-PRIV")
	room.spectatorIds["watch"] = true
	room.spectatorViews["watch"] = 0
	var hidden_state: Dictionary = State.build_state(room, "watch")
	var hidden_hands: Array = hidden_state.get("spectatorHands", [])
	t.eq(hidden_hands.size(), 3, "观战快照包含三个席位手牌")
	t.eq(hidden_hands[0].get("visible", true), false, "真人观战默认隐藏")
	t.eq(hidden_hands[0].get("cards", []).size(), 3, "隐藏手牌仍显示牌背数量")
	var hidden_card: Dictionary = hidden_hands[0].get("cards", [])[0] if not hidden_hands[0].get("cards", []).is_empty() else {}
	t.eq(hidden_card.keys().size(), 2, "隐藏牌只保留两个字段")
	t.eq(bool(hidden_card.has("id") and hidden_card.get("hidden", false)), true,
		"隐藏牌只含 id 与 hidden")
	t.eq(bool(hidden_card.has("rank") or hidden_card.has("suit") or hidden_card.has("label") \
			or hidden_card.has("display") or hidden_card.has("isLandlordMarker")), false,
		"隐藏牌不携带牌面或地主标记字段")
	t.eq(hidden_hands[2].get("visible", false), true, "AI 观战默认可见")
	t.eq(hidden_hands[2].get("cards", [])[0].has("rank"), true, "AI 手牌包含真实点数")

	t.eq(State.build_state(room, "p0").get("yourHand", []).size(), 3, "玩家本人仍看到自己的真实手牌")
	var open_result: Dictionary = Actions.handle(room, "p0", { "action": "declareOpenHand" })
	t.eq(bool(open_result.get("ok", false)), true, "真人可以主动明牌")
	var open_watch: Dictionary = State.build_state(room, "watch")
	var open_entry: Dictionary = open_watch.get("spectatorHands", [])[0]
	t.eq(open_entry.get("visible", false), true, "主动明牌后观战可见真人牌")
	t.eq(str(open_entry.get("cards", [])[0].get("rank", "")), "3", "明牌公开真实牌面")

	var toggled: Dictionary = Actions.handle(room, "p1", {
		"action": "setShowHandToSpectators", "enabled": true,
	})
	t.eq(bool(toggled.get("ok", false)), true, "真人可开启观战展示")
	var toggled_watch: Dictionary = State.build_state(room, "watch")
	t.eq(toggled_watch.get("spectatorHands", [])[1].get("visible", false), true, "开启后观战可见该真人牌")
	var bot_toggle: Dictionary = Actions.handle(room, "p2", {
		"action": "setShowHandToSpectators", "enabled": true,
	})
	t.eq(bool(bot_toggle.get("ok", true)), false, "AI 手牌展示开关动作失败")
	t.eq(int(bot_toggle.get("statusCode", 0)), 403, "AI 手牌展示开关返回 403")
	var bad_toggle: Dictionary = Actions.handle(room, "p1", {
		"action": "setShowHandToSpectators", "enabled": "yes",
	})
	t.eq(bool(bad_toggle.get("ok", true)), false, "非布尔手牌展示动作失败")
	t.eq(int(bad_toggle.get("statusCode", 0)), 400, "非布尔展示设置返回 400")
	var pending_room := Room.new("SPEC-PENDING", "classic3")
	var pending: Dictionary = State.build_state(pending_room, "watch")
	t.eq(bool(pending.has("canSetShowHandToSpectators") and pending.has("yourShowHandToSpectators") \
			and pending.has("spectatorHands")), true, "待审批快照保留展示字段")

	var ended_room := make_room(t, "SPEC-ENDED")
	ended_room.spectatorIds["watch"] = true
	ended_room.phase = "ended"
	var ended_watch: Dictionary = State.build_state(ended_room, "watch")
	var ended_first: Dictionary = ended_watch.get("remainingHands", [])[0]
	var ended_card_list: Array = ended_first.get("cards", [])
	var ended_hidden: Dictionary = ended_card_list[0]
	t.eq(bool(ended_hidden.get("hidden", false)), true, "结算余牌对观战隐藏真人牌")
	var ended_player: Dictionary = State.build_state(ended_room, "p0")
	t.eq(ended_player.get("remainingHands", [])[0].get("cards", [])[0].has("rank"), true,
		"结算余牌对玩家本人仍完整")

	var sanitize_room := make_room(t, "SPEC-ARCHIVE")
	sanitize_room.spectatorIds["watch"] = true
	var archive: Dictionary = RoundArchive.build({
		"round": 1,
		"roomCode": "SPEC-PRIV",
		"archivedAt": 123,
		"mode": room.mode_of(),
		"winnerSeat": 0,
		"settlement": null,
		"seats": sanitize_room.seats,
		"hands": sanitize_room.hands,
		"initialHands": [t.cards([[3, 1], [4, 1], [5, 1]]), t.cards([[6, 1], [7, 1], [8, 1]]), t.cards([[9, 1], [10, 1], [11, 1]])],
		"players": sanitize_room.players,
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"openHandSeats": sanitize_room.openHandSeats.keys(),
		"history": [],
	})
	sanitize_room.roundArchives.append(archive)
	var sanitized: Dictionary = StateHands.sanitize_archive_for_spectator(sanitize_room, archive)
	var sanitized_remaining_list: Array = sanitized.get("remainingHands", [])
	var sanitized_remaining: Dictionary = sanitized_remaining_list[0]
	t.eq(sanitized.get("hiddenHands", []).has(0), true, "归档标记隐藏座位")
	t.eq(bool(sanitized_remaining.get("cards", [])[0].get("hidden", false)), true,
		"归档余牌对观战脱敏")
	var initial_list: Array = sanitized.get("initialHands", [])
	var initial_first: Array = initial_list[0]
	var initial_hidden: Dictionary = initial_first[0]
	t.eq(bool(initial_hidden.get("hidden", false)), true, "隐藏起手牌标记为牌背")
	t.eq(initial_hidden.has("rank"), false, "隐藏起手牌不包含点数")
	t.eq(archive.get("remainingHands", [])[0].get("cards", [])[0].has("rank"), true,
		"脱敏不改写服务端原始归档")
	var visible_room := make_room(t, "SPEC-VISIBLE")
	visible_room.players["p1"]["showHandToSpectators"] = true
	visible_room.spectatorIds["watch"] = true
	var visible_archive: Dictionary = RoundArchive.build({
		"round": 1, "roomCode": "SPEC-VISIBLE", "archivedAt": 123, "mode": visible_room.mode_of(),
		"winnerSeat": 0, "settlement": null, "seats": visible_room.seats, "hands": visible_room.hands,
		"initialHands": [t.cards([[3, 1], [4, 1], [5, 1]]), t.cards([[6, 1], [7, 1], [8, 1]]), t.cards([[9, 1], [10, 1], [11, 1]])],
		"players": visible_room.players, "landlordSeats": [0], "landlordEntitlements": [1, 0, 0],
		"openHandSeats": [], "history": [],
	})
	var visible_sanitized: Dictionary = StateHands.sanitize_archive_for_spectator(visible_room, visible_archive)
	t.eq(visible_sanitized.get("hiddenHands", []).has(1), false, "归档中开启展示的真人保留真实手牌")

	var rooms := { "SPEC": sanitize_room }
	var archives_response: Dictionary = ServerActionController.handle(
		rooms,
		{ "roomCode": "SPEC", "playerId": "watch", "action": "archives" },
		null,
		func(_r): pass
	)
	var returned_archives: Array = archives_response.get("response", {}).get("archives", [])
	t.eq(returned_archives.size(), 1, "archives 路由返回归档")
	t.eq(bool(returned_archives[0].get("remainingHands", [])[0].get("cards", [])[0].get("hidden", false)), true,
		"archives 路由对观战脱敏")
	var favorite_response: Dictionary = ServerActionController.handle(
		rooms,
		{ "roomCode": "SPEC", "playerId": "watch", "action": "favoriteArchive", "archiveId": archive.get("archiveId", "") },
		null,
		func(_r): pass
	)
	var favorite_archives: Array = favorite_response.get("response", {}).get("archives", [])
	var favorite_first: Dictionary = favorite_archives[0]
	var favorite_hands: Array = favorite_first.get("remainingHands", [])
	var favorite_hand: Dictionary = favorite_hands[0]
	var favorite_cards: Array = favorite_hand.get("cards", [])
	t.eq(bool(favorite_cards[0].get("hidden", false)), true, "收藏响应同样对观战脱敏")

	var replay_state: Dictionary = TableMatchState.from_archive(sanitized, 0, 0)
	t.eq(replay_state.get("yourHand", []).size(), 3, "脱敏归档可生成回放且不崩溃")
	t.eq(bool(replay_state.get("yourHand", [])[0].get("hidden", false)), true,
		"回放中的隐藏席位保持牌背")

	var concealed_mode: Dictionary = room.mode_of().duplicate(true)
	concealed_mode["landlordCardsVisible"] = false
	room.roundMode = concealed_mode
	room.landlordGroups = [{
		"id": "group-0", "claimedBy": 0,
		"cards": t.cards([[12, 1]]),
	}]
	var concealed_watch: Dictionary = State.build_state(room, "watch")
	t.eq(concealed_watch.get("landlordGroups", [])[0].get("cards", [])[0].has("rank"), false,
		"观战不因视角席位等于地主而泄露隐藏地主牌")
