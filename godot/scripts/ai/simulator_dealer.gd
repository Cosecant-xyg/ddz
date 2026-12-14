extends RefCounted
## 模拟器发牌：只负责模式配置、牌组切分和初始状态构造。

const Cards = preload("res://scripts/core/cards.gd")
const Modes = preload("res://scripts/core/modes.gd")
const Util = preload("res://scripts/core/util.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const SimulatorRng = preload("res://scripts/ai/simulator_rng.gd")


static func group_sizes_for(mode: Dictionary) -> Array:
	var sizes = mode.get("landlordGroupSizes")
	if sizes is Array and not sizes.is_empty():
		return sizes.duplicate()
	var result: Array = []
	for _index in int(mode["landlordSlots"]):
		result.append(int(mode["landlordGroupSize"]))
	return result


## 每个地主按自己的手牌，从剩余组里挑让手牌最整齐的组合。
static func choose_groups(
	state: Dictionary,
	groups: Array,
	landlord_seats: Array,
	entitlements: Array,
	visible: bool = true
) -> Dictionary:
	var claimed: Dictionary = {}
	var remaining: Array = []
	for index in groups.size():
		remaining.append(index)
	var hands: Array = state["hands"]
	for seat in landlord_seats:
		var picks := maxi(0, int(entitlements[int(seat)]))
		var chosen: Array = []
		for _pick in picks:
			if remaining.is_empty():
				break
			var best_index := -1
			var best_moves := 999999
			if visible:
				for group_index in remaining:
					var candidate: Array = hands[int(seat)].duplicate()
					candidate.append_array(chosen)
					candidate.append_array(groups[int(group_index)])
					var moves: int = Evaluate.hand_features(candidate)["moves"]
					if moves < best_moves:
						best_moves = moves
						best_index = int(group_index)
			if best_index == -1:
				best_index = int(remaining[0])
			chosen.append_array(groups[best_index])
			remaining.erase(best_index)
		claimed[int(seat)] = chosen
	return claimed


## 通用发牌：从 GAME_MODES 读取人数、副数、地主名额、农民手牌、地主组大小。
static func deal_mode(seed_value: int, mode_id: String = "six3") -> Dictionary:
	var mode: Dictionary = Modes.get_mode_config(mode_id)
	var player_count := int(mode["playerCount"])
	var farmer_hand_count := int(mode["farmerHandCount"])
	var group_sizes := group_sizes_for(mode)
	var group_count := group_sizes.size()
	var marker_count := int(mode["landlordSlots"])
	var rng := SimulatorRng.make_rng(seed_value)

	var deck := SimulatorRng.shuffle(Cards.create_deck(int(mode["deckCount"])), rng)
	var landlord_card_count := 0
	for size in group_sizes:
		landlord_card_count += int(size)
	var landlord_cards: Array = deck.slice(0, landlord_card_count)
	var rest: Array = deck.slice(landlord_card_count, deck.size())
	var groups: Array = []
	var group_offset := 0
	for size in group_sizes:
		groups.append(Cards.sort_cards(landlord_cards.slice(group_offset, group_offset + int(size))))
		group_offset += int(size)

	# 标记牌从剩余牌中随机落点；落点则决定它属于哪名玩家的手牌。
	var marker_positions: Dictionary = {}
	while marker_positions.size() < marker_count:
		marker_positions[int(floor(float(rng.call()) * float(rest.size())))] = true
	var marker_counts: Array = []
	for _seat in player_count:
		marker_counts.append(0)
	for position in marker_positions.keys():
		marker_counts[int(position) / farmer_hand_count] += 1

	var hands: Array = []
	for seat in player_count:
		hands.append(Cards.sort_cards(rest.slice(seat * farmer_hand_count, (seat + 1) * farmer_hand_count)))
	var landlord_seats: Array = []
	for seat in player_count:
		if int(marker_counts[seat]) > 0:
			landlord_seats.append(seat)
	var entitlements: Array = marker_counts.duplicate()
	var claimed := choose_groups(
		{ "hands": hands },
		groups,
		landlord_seats,
		entitlements,
		mode.get("landlordCardsVisible", true) != false
	)
	for seat in landlord_seats:
		var merged: Array = hands[int(seat)].duplicate()
		merged.append_array(claimed.get(int(seat), []))
		hands[int(seat)] = Cards.sort_cards(merged)

	var roles: Array = []
	for seat in player_count:
		roles.append("landlord" if landlord_seats.has(seat) else "farmer")
	var farmer_seats: Array = []
	for seat in player_count:
		if roles[seat] == "farmer":
			farmer_seats.append(seat)
	var farmer_count := player_count - landlord_seats.size()
	var landlord_marker_total := 0
	for seat in landlord_seats:
		landlord_marker_total += int(entitlements[int(seat)])
	var landlord_win_need = mode.get("landlordWinNeed")
	if not Util.is_number(landlord_win_need):
		landlord_win_need = int(ceil(float(landlord_marker_total) / 2.0))
	var farmer_win_need = mode.get("farmerWinNeed")
	if not Util.is_number(farmer_win_need):
		farmer_win_need = int(ceil(float(farmer_count) / 2.0))

	# 首家：地主到下一地主之间农民数最多者；并列随机。
	var gaps: Array = []
	var max_gap := 0
	for from_seat in landlord_seats:
		var farmers_passed := 0
		for offset in range(1, player_count + 1):
			var seat: int = (int(from_seat) + offset) % player_count
			if roles[seat] == "landlord":
				break
			farmers_passed += 1
		gaps.append({ "seat": int(from_seat), "farmersPassed": farmers_passed })
		max_gap = maxi(max_gap, farmers_passed)
	var candidates: Array = []
	for item in gaps:
		if int(item["farmersPassed"]) == max_gap:
			candidates.append(int(item["seat"]))
	var first_seat: int = candidates[int(floor(float(rng.call()) * float(candidates.size())))]

	var initial_hand_sizes: Array = []
	for hand in hands:
		initial_hand_sizes.append(hand.size())
	var cards_played: Array = []
	var finished: Array = []
	for _seat in player_count:
		cards_played.append(0)
		finished.append(false)

	return {
		"seed": seed_value,
		"rng": rng,
		"modeId": str(mode["id"]),
		"playerCount": player_count,
		"deckCount": int(mode["deckCount"]),
		"farmerHandCount": farmer_hand_count,
		"landlordGroupSize": int(group_sizes[0]),
		"landlordGroupSizes": group_sizes,
		"landlordGroupCount": group_count,
		"landlordCardsVisible": mode.get("landlordCardsVisible", true) != false,
		"hands": hands,
		"initialHandSizes": initial_hand_sizes,
		"roles": roles,
		"landlordSeats": landlord_seats,
		"farmerSeats": farmer_seats,
		"entitlements": entitlements,
		"markerCounts": marker_counts,
		"landlordGroups": groups,
		"landlordMarkerTotal": landlord_marker_total,
		"landlordWinNeed": int(landlord_win_need),
		"farmerWinNeed": int(farmer_win_need),
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 0,
		"finished": finished,
		"finishedOrder": [],
		"currentCombo": null,
		"currentCards": [],
		"lastPlaySeat": null,
		"turnSeat": first_seat,
		"passCount": 0,
		"playedCards": [],
		"cardsPlayed": cards_played,
		"history": [],
		"turns": 0,
		"winnerCamp": null,
		"winnerSeat": null,
	}


static func deal_standard(seed_value: int, mode_id: String = "six3") -> Dictionary:
	return deal_mode(seed_value, mode_id)