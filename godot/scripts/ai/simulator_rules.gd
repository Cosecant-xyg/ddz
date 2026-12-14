extends RefCounted
## 模拟器牌局规则：只处理观察、合法动作与单个动作的状态推进。

const Combo = preload("res://scripts/core/combo.gd")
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
	if state.get("landlordCardsVisible", true) != false:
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
	var moves := Movegen.generate_moves(state["hands"][seat])
	var current = state["currentCombo"]
	if current == null or (current is Dictionary and current.is_empty()):
		return moves
	var result: Array = []
	for move in moves:
		if Combo.can_beat(move["combo"], current):
			result.append(move)
	return result


static func finish_player(state: Dictionary, seat: int) -> void:
	state["finished"][seat] = true
	state["finishedOrder"].append(seat)

	if state["roles"][seat] == "landlord":
		state["landlordFinishedMarkers"] = int(state["landlordFinishedMarkers"]) + int(state["entitlements"][seat])
	else:
		state["farmerFinishedCount"] = int(state["farmerFinishedCount"]) + 1

	var landlord_won: bool = int(state["landlordFinishedMarkers"]) >= int(state["landlordWinNeed"])
	var farmer_won: bool = int(state["farmerFinishedCount"]) >= int(state["farmerWinNeed"])
	state["currentCombo"] = null
	state["currentCards"] = []
	state["lastPlaySeat"] = null
	if landlord_won or farmer_won:
		state["winnerCamp"] = "landlord" if landlord_won else "farmer"
		state["winnerSeat"] = seat
		state["turnSeat"] = null
		return

	state["passCount"] = 0
	state["turnSeat"] = next_unfinished(state, seat)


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
	state["passCount"] = int(state["passCount"]) + 1
	state["history"].append({ "seat": seat, "type": "pass" })
	state["turns"] = int(state["turns"]) + 1
	var required := maxi(1, active_count(state) - 1)
	if int(state["passCount"]) >= required:
		state["currentCombo"] = null
		state["currentCards"] = []
		state["turnSeat"] = state["lastPlaySeat"]
		state["lastPlaySeat"] = null
		state["passCount"] = 0
	else:
		state["turnSeat"] = next_unfinished(state, seat)
	return true