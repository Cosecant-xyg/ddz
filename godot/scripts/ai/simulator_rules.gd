extends RefCounted
## 模拟器牌局规则：只处理观察、合法动作与单个动作的状态推进。

const Combo = preload("res://scripts/core/combo.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const TurnFlow = preload("res://scripts/game/turn_flow_planner.gd")
const Util = preload("res://scripts/core/util.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")


static func next_unfinished(state: Dictionary, from_seat: int):
	var player_count := int(state["playerCount"])
	var hands: Array = state["hands"]
	for offset in range(1, player_count + 1):
		var seat := (from_seat + offset) % player_count
		if hands[seat].size() > 0:
			return seat
	return null


static func active_count(state: Dictionary) -> int:
	var total := 0
	for hand in state["hands"]:
		if hand.size() > 0:
			total += 1
	return total


static func is_teammate(state: Dictionary, first_seat, second_seat) -> bool:
	if first_seat == null or second_seat == null:
		return false
	var roles: Array = state["roles"]
	return roles[int(first_seat)] == roles[int(second_seat)]


static func observe(state: Dictionary, seat: int) -> Dictionary:
	var played_counts: Dictionary = {}
	for card in state["playedCards"]:
		played_counts[card.rank] = int(played_counts.get(card.rank, 0)) + 1
	var players: Array = []
	var hands: Array = state["hands"]
	var roles: Array = state["roles"]
	for index in hands.size():
		players.append({
			"seat": index,
			"role": roles[index],
			"count": hands[index].size(),
			"finished": bool(state["finished"][index]),
			"entitlement": int(state["entitlements"][index]),
			"markerCount": int(state["markerCounts"][index]),
		})
	var group_cards: Array = []
	var known := {}
	if state.get("landlordCardsVisible", true) != false:
		# 只向观测提供公开、尚未打出的组牌，实际房间使用 Agent.known_hands。
		for other in state.get("claimedGroups", {}):
			if other == seat:
				continue
			for card in state.claimedGroups[other]:
				if hands[other].has(card):
					if not known.has(other):
						known[other] = []
					known[other].append(card)
		for group in state.get("landlordGroups", []):
			if group is Array:
				group_cards.append_array(group)
			else:
				group_cards.append_array(group.get("cards", []))
	return {
		"seat": seat,
		"role": roles[seat],
		"modeId": state["modeId"],
		"playerCount": int(state["playerCount"]),
		"deckCount": int(Util.default(state.get("deckCount"), 3)),
		"farmerHandCount": state["farmerHandCount"],
		"landlordGroupSize": state["landlordGroupSize"],
		"landlordGroupSizes": state.get("landlordGroupSizes", [state["landlordGroupSize"]]).duplicate(),
		"landlordGroupCount": state["landlordGroupCount"],
		"landlordGroupCards": group_cards,
		"knownHands": known,
		"landlordCardsVisible": state.get("landlordCardsVisible", true) != false,
		"hand": hands[seat].duplicate(),
		"players": players,
		"landlordSeats": state["landlordSeats"].duplicate(),
		"farmerSeats": state["farmerSeats"].duplicate(),
		"landlordWinNeed": state["landlordWinNeed"],
		"farmerWinNeed": state["farmerWinNeed"],
		"landlordFinishedMarkers": state["landlordFinishedMarkers"],
		"farmerFinishedCount": state["farmerFinishedCount"],
		"currentCombo": state["currentCombo"],
		"currentCards": state["currentCards"].duplicate(),
		"lastPlaySeat": state["lastPlaySeat"],
		"turnSeat": state["turnSeat"],
		"passCount": state["passCount"],
		"playedCards": state["playedCards"].duplicate(),
		"playedCounts": played_counts,
		"finishedOrder": state["finishedOrder"].duplicate(),
		"legalMoves": legal_moves(state, seat),
	}


static func legal_moves(state: Dictionary, seat: int) -> Array:
	if state["winnerCamp"] != null or state["hands"][seat].is_empty():
		return []
	# 出牌会替换手牌数组。只复用牌型枚举，跟牌仍按当前桌面逐次过滤。
	var hand: Array = state["hands"][seat]
	var cache = state.get("moveCache")
	var moves: Array
	if cache != null and cache.has(hand):
		moves = cache[hand]
	else:
		moves = Movegen.generate_moves(hand)
		if cache != null:
			cache[hand] = moves
	var current = state["currentCombo"]
	if current == null or (current is Dictionary and current.is_empty()):
		return moves
	var result: Array = []
	var owner = state["lastPlaySeat"]
	var finished: bool = owner != null and state["finished"][owner]
	for move in moves:
		var beats := FinishTrick.can_beat_finished_play(move.combo, current, Combo.can_beat) if finished \
			else Combo.can_beat(move.combo, current)
		if beats:
			result.append(move)
	return result


static func finish_player(state: Dictionary, seat: int) -> void:
	# 与 Room 共用出完判定。未达胜场门槛时保留桌面终手，允许其余座位正常跟牌。
	var plan := TurnFlow.plan_finish({
		"hands": state.hands,
		"seat": seat,
		"finishedSeats": state.finishedOrder,
		"finishedOrder": state.finishedOrder,
		"landlordSeats": state.landlordSeats,
		"landlordEntitlements": state.entitlements,
		"landlordFinishedMarkers": state.landlordFinishedMarkers,
		"farmerFinishedCount": state.farmerFinishedCount,
		"landlordWinNeed": state.landlordWinNeed,
		"farmerWinNeed": state.farmerWinNeed,
		"modeId": state.modeId,
		"keepLastPlay": FinishTrick.FINISH_TRICK_POLICY.keepLastPlay,
	})
	state.finished[seat] = true
	state.finishedOrder = plan.finishedOrder
	state.landlordFinishedMarkers = plan.landlordFinishedMarkers
	state.farmerFinishedCount = plan.farmerFinishedCount
	state.passCount = 0
	state.turnSeat = plan.turnSeat
	if plan.roundWon or plan.clearTable:
		state.currentCombo = null
		state.currentCards = []
		state.lastPlaySeat = null
	if plan.roundWon:
		state.winnerCamp = plan.winnerCamp
		state.winnerSeat = seat


static func apply_move(state: Dictionary, seat: int, move: Dictionary) -> bool:
	if state["winnerCamp"] != null:
		return false
	if state["turnSeat"] == null or int(state["turnSeat"]) != seat:
		return false
	var chosen: Dictionary = {}
	for card in move["cards"]:
		chosen[card.id] = true
	var before: int = state["hands"][seat].size()
	var remaining: Array = []
	for card in state["hands"][seat]:
		if not chosen.has(card.id):
			remaining.append(card)
	state["hands"][seat] = remaining
	if remaining.size() == before:
		return false

	state["currentCombo"] = move["combo"]
	state["currentCards"] = move["cards"].duplicate()
	state["lastPlaySeat"] = seat
	state["passCount"] = 0
	state["playedCards"].append_array(move["cards"])
	if not state.has("cardsPlayed") or state["cardsPlayed"] == null:
		var counts: Array = []
		for _index in int(state["playerCount"]):
			counts.append(0)
		state["cardsPlayed"] = counts
	state["cardsPlayed"][seat] = int(state["cardsPlayed"][seat]) + move["cards"].size()
	state["history"].append({ "seat": seat, "type": "play", "combo": move["combo"], "cards": move["cards"] })
	state["turns"] = int(state["turns"]) + 1

	if state["hands"][seat].is_empty():
		finish_player(state, seat)
	else:
		state["turnSeat"] = next_unfinished(state, seat)
	return true


static func apply_pass(state: Dictionary, seat: int) -> bool:
	if state["winnerCamp"] != null or state["turnSeat"] == null or int(state["turnSeat"]) != seat:
		return false
	var current = state["currentCombo"]
	if current == null or (current is Dictionary and current.is_empty()):
		return false
	var plan := TurnFlow.plan_pass(state.hands, seat, state.passCount, state.lastPlaySeat)
	state.passCount = plan.nextPassCount
	state.turnSeat = plan.nextSeat
	state["history"].append({ "seat": seat, "type": "pass" })
	state["turns"] = int(state["turns"]) + 1
	if plan.trickEnded:
		state.currentCombo = null
		state.currentCards = []
		state.lastPlaySeat = null
	return true
