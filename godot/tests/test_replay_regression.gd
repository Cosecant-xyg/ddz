extends RefCounted
## 固定随机种子的回放回归基线。
## 目标：在重构 Room / Actions / Simulator 时，尽早发现行为漂移。
##
## 这里比较的是归一化快照，不包含时间戳、倒计时、随机数生成器内部状态等易变字段。

const Cards = preload("res://scripts/core/cards.gd")
const Room = preload("res://scripts/room/room.gd")
const Actions = preload("res://scripts/room/actions.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")

const FIXTURE_DIR := "res://tests/fixtures"


static func title() -> String:
	return "固定种子回放回归"


static func run(t) -> bool:
	_run_classic3(t)
	_run_six3_automatic_start(t)
	_run_six3_manual_first_selection(t)
	_run_simulator(t)
	return true


static func _run_classic3(t) -> void:
	print("=== classic3：叫分到结算 ===")
	Cards.seed_rng(1)
	var room := _make_room("classic3", 3)
	room.make_round()
	t.eq(room.phase, "bidding", "classic3 固定种子进入叫分")
	t.eq(room.bidTurnSeat, 0, "classic3 固定种子叫分座位稳定")

	var actions: Array = []
	var first := int(room.bidTurnSeat)
	for offset in 3:
		var seat := (first + offset) % 3
		var score := 3 if offset == 0 else 0
		_assert_action(t, Actions.handle(room, "p%d" % seat, {
			"action": "bid",
			"score": score,
		}), "classic3 座位 %d 叫 %d 分" % [seat, score], actions)
	t.eq(room.phase, "postLandlordDecision", "classic3 叫分结束进入加倍/明牌询问")
	t.eq(room.landlordSeats, [first], "classic3 地主座位稳定")
	t.ok(room.finish_post_landlord_decision(), "classic3 结束询问阶段")
	t.eq(room.phase, "playing", "classic3 询问后进入出牌")
	t.eq(room.turnSeat, first, "classic3 地主先出")

	# 先手把地主打到只剩一张，再用固定的一手单牌收尾。
	# 这样覆盖 Actions 的 play/pass 路径，同时不依赖 AI 策略实现。
	room.hands[first] = [room.hands[first][0]]
	room.turnSeat = first
	var card = room.hands[first][0]
	_assert_action(t, Actions.handle(room, "p%d" % first, {
		"action": "play",
		"cardIds": [card.id],
	}), "classic3 地主打出最后一手", actions)
	t.eq(room.phase, "ended", "classic3 出完手牌进入结算")
	t.eq(room.winnerSeat, first, "classic3 胜者座位稳定")
	t.ok(room.settlement != null, "classic3 生成结算")
	_assert_fixture(t, "classic3_seed_1.json", _room_snapshot(room, actions), "classic3 seed=1 快照")


static func _run_six3_automatic_start(t) -> void:
	print("=== six3：唯一先手候选自动开局 ===")
	Cards.seed_rng(2)
	var room := _make_room("six3", 6)
	room.make_round()
	t.eq(room.phase, "landlordAssignment", "six3 seed=2 进入指定地主阶段")
	t.eq(room.markerCounts, [0, 0, 0, 0, 0, 2], "six3 seed=2 标记分布稳定")
	t.eq(room.landlordSeats, [5], "six3 seed=2 首名地主稳定")
	t.eq(room.pendingAssignmentSeat, 5, "six3 seed=2 指定者为座位 5")

	var actions: Array = []
	_assert_action(t, Actions.handle(room, "p5", {
		"action": "assignLandlord",
		"targetSeat": 0,
	}), "six3 seed=2 座位 5 指定座位 0", actions)
	t.eq(room.landlordSeats, [0, 5], "six3 seed=2 指定后两名地主稳定")
	t.eq(room.phase, "landlordCardSelection", "six3 seed=2 进入地主选组阶段")
	t.eq(room.pending_group_picks(5), 1, "six3 seed=2 座位 5 还需选 1 组")
	t.eq(room.pending_group_picks(0), 1, "six3 seed=2 座位 0 还需选 1 组")

	for seat in [5, 0]:
		var group = _first_unclaimed_group(room)
		t.ok(group != null, "six3 seed=2 座位 %d 存在可选地主牌组" % seat)
		if group == null:
			return
		_assert_action(t, Actions.handle(room, "p%d" % seat, {
			"action": "claimLandlordGroup",
			"groupId": str(group["id"]),
		}), "six3 seed=2 座位 %d 选择地主牌组 %s" % [seat, str(group["id"])], actions)

	t.eq(room.phase, "postLandlordDecision", "six3 seed=2 选组后进入加倍/明牌询问")
	t.ok(room.finish_post_landlord_decision(), "six3 seed=2 结束询问阶段")
	t.eq(room.firstPlayerCandidates, [], "six3 seed=2 自动开局后不保留手动候选")
	t.eq(room.phase, "playing", "six3 seed=2 唯一候选自动进入出牌阶段")
	t.eq(room.turnSeat, 0, "six3 seed=2 自动开局首家稳定")

	room.hands[0] = [room.hands[0][0]]
	room.turnSeat = 0
	var card = room.hands[0][0]
	_assert_action(t, Actions.handle(room, "p0", {
		"action": "play",
		"cardIds": [card.id],
	}), "six3 seed=2 座位 0 打出最后一手", actions)
	t.eq(room.phase, "ended", "six3 seed=2 出完手牌进入结算")
	t.eq(room.winnerSeat, 0, "six3 seed=2 胜者座位稳定")
	_assert_fixture(t, "six3_seed_2.json", _room_snapshot(room, actions), "six3 seed=2 快照")


static func _run_six3_manual_first_selection(t) -> void:
	print("=== six3：手动选择先手到结算 ===")
	Cards.seed_rng(3)
	var room := _make_room("six3", 6)
	room.make_round()
	t.eq(room.phase, "landlordCardSelection", "six3 seed=3 直接进入地主选组阶段")
	t.eq(room.markerCounts, [1, 0, 0, 1, 0, 0], "six3 seed=3 标记分布稳定")
	t.eq(room.landlordSeats, [0, 3], "six3 seed=3 地主座位稳定")

	var actions: Array = []
	for seat in [0, 3]:
		var group = _first_unclaimed_group(room)
		t.ok(group != null, "six3 seed=3 座位 %d 存在可选地主牌组" % seat)
		if group == null:
			return
		_assert_action(t, Actions.handle(room, "p%d" % seat, {
			"action": "claimLandlordGroup",
			"groupId": str(group["id"]),
		}), "six3 seed=3 座位 %d 选择地主牌组 %s" % [seat, str(group["id"])], actions)

	t.eq(room.phase, "postLandlordDecision", "six3 seed=3 选组后进入加倍/明牌询问")
	t.ok(room.finish_post_landlord_decision(), "six3 seed=3 结束询问阶段")
	t.eq(room.phase, "firstPlayerSelection", "six3 seed=3 进入手动先手选择阶段")
	t.eq(room.firstPlayerCandidates, [0, 3], "six3 seed=3 先手候选稳定")
	_assert_action(t, Actions.handle(room, "p0", {
		"action": "selectFirstPlayer",
		"firstSeat": 0,
	}), "six3 seed=3 选择座位 0 先出", actions)
	t.eq(room.phase, "playing", "six3 seed=3 选择后进入出牌阶段")
	t.eq(room.turnSeat, 0, "six3 seed=3 首家座位稳定")

	room.hands[0] = [room.hands[0][0]]
	room.turnSeat = 0
	var card = room.hands[0][0]
	_assert_action(t, Actions.handle(room, "p0", {
		"action": "play",
		"cardIds": [card.id],
	}), "six3 seed=3 座位 0 打出最后一手", actions)
	t.eq(room.phase, "ended", "six3 seed=3 出完手牌进入结算")
	t.eq(room.winnerSeat, 0, "six3 seed=3 胜者座位稳定")
	_assert_fixture(t, "six3_seed_3.json", _room_snapshot(room, actions), "six3 seed=3 快照")

static func _run_simulator(t) -> void:
	print("=== Simulator：six3 AI 自博弈 ===")
	var policy = Agent.get_policy("six3")
	var decisions: Array = []
	var before := _process_ticks_msec()
	var result := Simulator.play_game({
		"seed": 1,
		"modeId": "six3",
		"maxTurns": 1000,
		"policyFor": func(_state, _seat): return policy,
		"onDecision": func(decision): decisions.append(_decision_snapshot(decision)),
	})
	var elapsed := _process_ticks_msec() - before
	t.eq(result["modeId"], "six3", "simulator 模式稳定")
	t.eq(result["winnerCamp"], "landlord", "simulator seed=1 胜方稳定")
	t.eq(result["winnerSeat"], 1, "simulator seed=1 胜者座位稳定")
	# 第 28 手农民出完后仍需接最后一手，逐手与 Room 校验后为 54 手。
	t.eq(result["turns"], 54, "simulator seed=1 回合数稳定")
	t.ok(decisions.size() == int(result["turns"]), "每一步都记录了决策")
	t.ok(elapsed < 20000, "simulator 回归在合理时间内完成（%d ms）" % elapsed)
	_assert_fixture(t, "simulator_six3_seed_1.json", _simulator_snapshot(result, decisions),
		"simulator six3 seed=1 快照")


static func _assert_action(t, result: Dictionary, label: String, actions: Array) -> void:
	t.ok(bool(result.get("ok", false)), "%s（%s）" % [label, str(result.get("error", ""))])
	actions.append({
		"ok": bool(result.get("ok", false)),
		"statusCode": int(result.get("statusCode", 0)),
		"error": str(result.get("error", "")),
	})


static func _assert_fixture(t, filename: String, actual: Dictionary, label: String) -> void:
	if OS.has_environment("DDZ_WRITE_REPLAY_FIXTURES"):
		var output := FileAccess.open("res://tests/fixtures/%s" % filename, FileAccess.WRITE)
		t.ok(output != null, "%s fixture 可写入" % label)
		if output != null:
			output.store_string(JSON.stringify(actual, "  ", true) + "\n")
			output.close()
		return
	var path := "%s/%s" % [FIXTURE_DIR, filename]
	t.ok(FileAccess.file_exists(path), "%s fixture 存在" % label)
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	t.ok(file != null, "%s fixture 可读取" % label)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	t.ok(parsed is Dictionary, "%s fixture 是合法 JSON" % label)
	if not (parsed is Dictionary):
		return
	# JSON 解析会把所有数字恢复为 float；比较前重新归一化整数，避免误报。
	var expected = _normalize(parsed)
	t.ok(actual == expected, "%s 与基线一致" % label)
	if actual != expected:
		print("--- ACTUAL %s ---" % filename)
		print(JSON.stringify(actual, "  ", true))
		print("--- EXPECTED %s ---" % filename)
		print(JSON.stringify(expected, "  ", true))


static func _make_room(mode_id: String, count: int) -> RefCounted:
	var room := Room.new("REPLAY-" + mode_id, mode_id)
	room.hostId = "p0"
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
	return room


static func _first_unclaimed_group(room):
	for group in room.landlordGroups:
		if group["claimedBy"] == null:
			return group
	return null


static func _room_snapshot(room, actions: Array) -> Dictionary:
	var hands: Array = []
	for seat in room.hands.size():
		hands.append(_card_ids(room.hands[seat]))
	var groups: Array = []
	for group in room.landlordGroups:
		groups.append({
			"id": str(group["id"]),
			"claimedBy": group["claimedBy"],
			"cards": _card_ids(group["cards"]),
		})
	return _normalize({
		"modeId": room.modeId,
		"phase": room.phase,
		"round": room.round,
		"landlordSeats": room.landlordSeats.duplicate(),
		"landlordEntitlements": room.landlordEntitlements.duplicate(),
		"markerCounts": room.markerCounts.duplicate(),
		"landlordWinNeed": room.landlordWinNeed,
		"farmerWinNeed": room.farmerWinNeed,
		"landlordFinishedMarkers": room.landlordFinishedMarkers,
		"farmerFinishedCount": room.farmerFinishedCount,
		"turnSeat": room.turnSeat,
		"bidTurnSeat": room.bidTurnSeat,
		"finishedOrder": room.finishedOrder.duplicate(),
		"winnerSeat": room.winnerSeat,
		"currentCombo": _combo_snapshot(room.currentCombo),
		"currentCards": _card_ids(room.currentCards),
		"playedCards": _card_ids(room.playedCards),
		"cardsPlayed": room.cardsPlayed.duplicate(),
		"bombsPlayed": room.bombsPlayed.duplicate(),
		"multiplier": room.multiplier,
		"roundScore": room.roundScore,
		"settlement": _settlement_snapshot(room.settlement),
		"hands": hands,
		"bottomCards": _card_ids(room.bottomCards),
		"landlordGroups": groups,
		"actionCount": actions.size(),
		"actionDigest": _digest(JSON.stringify(actions)),
	})


static func _simulator_snapshot(result: Dictionary, decisions: Array) -> Dictionary:
	var state: Dictionary = result["state"]
	var hands: Array = []
	for hand in state["hands"]:
		hands.append(_card_ids(hand))
	var played_cards: Array = _card_ids(state["playedCards"])
	return _normalize({
		"modeId": result["modeId"],
		"winnerCamp": result["winnerCamp"],
		"winnerSeat": result["winnerSeat"],
		"turns": result["turns"],
		"playerCount": state["playerCount"],
		"landlordSeats": state["landlordSeats"].duplicate(),
		"farmerSeats": state["farmerSeats"].duplicate(),
		"entitlements": state["entitlements"].duplicate(),
		"markerCounts": state["markerCounts"].duplicate(),
		"landlordWinNeed": state["landlordWinNeed"],
		"farmerWinNeed": state["farmerWinNeed"],
		"landlordFinishedMarkers": state["landlordFinishedMarkers"],
		"farmerFinishedCount": state["farmerFinishedCount"],
		"finishedOrder": state["finishedOrder"].duplicate(),
		"cardsPlayed": state["cardsPlayed"].duplicate(),
		"hands": hands,
		"playedCards": played_cards,
		"decisionCount": decisions.size(),
		"decisionDigest": _digest(JSON.stringify(decisions)),
	})


static func _decision_snapshot(decision: Dictionary) -> Dictionary:
	var observation: Dictionary = decision["observation"]
	var action: Dictionary = decision["action"]
	var result := {
		"seat": int(decision["seat"]),
		"handCount": observation["hand"].size(),
		"legalMoveCount": observation["legalMoves"].size(),
		"action": str(action.get("action", "")),
	}
	if action.get("action") == "play":
		var move: Dictionary = action["move"]
		result["cardIds"] = _card_ids(move["cards"])
		result["comboKey"] = str(move["combo"].get("key", ""))
	return result


static func _settlement_snapshot(settlement) -> Dictionary:
	if settlement == null:
		return {}
	return {
		"winnerSeat": settlement["winnerSeat"],
		"landlordWon": settlement["landlordWon"],
		"baseScore": settlement["baseScore"],
		"multiplier": settlement["multiplier"],
		"bombCount": settlement["bombCount"],
		"unitScore": settlement["unitScore"],
		"poolScore": settlement["poolScore"],
		"deltas": settlement["deltas"].duplicate(),
		"finishBonus": settlement["finishBonus"].duplicate(),
		"finishedOrder": settlement["finishedOrder"].duplicate(),
		"playerIds": settlement["playerIds"].duplicate(),
		"startScores": settlement["startScores"].duplicate(),
		"endScores": settlement["endScores"].duplicate(),
	}


static func _normalize(value):
	if typeof(value) == TYPE_DICTIONARY:
		var result: Dictionary = {}
		var keys: Array = value.keys()
		keys.sort()
		for key in keys:
			result[str(key)] = _normalize(value[key])
		return result
	if typeof(value) == TYPE_ARRAY:
		var result: Array = []
		for item in value:
			result.append(_normalize(item))
		return result
	if typeof(value) == TYPE_FLOAT and is_equal_approx(value, roundf(value)):
		return int(value)
	return value


static func _card_ids(cards: Array) -> Array:
	var result: Array = []
	for card in cards:
		result.append(str(card.id))
	return result


static func _combo_snapshot(combo) -> Dictionary:
	if combo == null or combo.is_empty():
		return {}
	return {
		"key": str(combo.get("key", "")),
		"type": str(combo.get("type", "")),
		"mainRank": combo.get("mainRank"),
		"cardCount": combo.get("cardCount"),
	}


static func _digest(text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	return context.finish().hex_encode()


static func _process_ticks_msec() -> int:
	return int(Time.get_ticks_msec())
