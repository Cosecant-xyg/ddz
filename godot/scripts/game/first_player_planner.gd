extends RefCounted
## 先手决定逻辑：只读取显式 context，不修改 Room、不写历史、不触发随机数。
##
## 输出 decision 字段说明：
## - startPlaying：Room 直接让 firstSeat 开始出牌；
## - manualSelection：先手候选并列，需要玩家选择。
## advantages 仅在 AI 地主优势比较时非空。

static func decide(context: Dictionary) -> Dictionary:
	var landlord_seats: Array = context.get("landlordSeats", [])
	var seat_count := int(context.get("seatCount", 0))
	var gap_info := landlord_gap_info(landlord_seats, seat_count)
	var candidates: Array = gap_info["candidates"].duplicate()

	var result := {
		"decision": "manualSelection",
		"source": "candidatesTied",
		"candidates": candidates,
		"firstSeat": null,
		"gapInfo": gap_info,
		"advantages": [],
	}
	if candidates.size() == 1:
		result["decision"] = "startPlaying"
		result["source"] = "singleCandidate"
		result["firstSeat"] = candidates[0]
		return result

	var hand_features = context.get("handFeatures")
	if candidate_has_ai_advantage(landlord_seats, candidates, context, hand_features):
		var advantages := rank_first_player_advantages(
			landlord_seats,
			context.get("hands", []),
			hand_features,
		)
		result["decision"] = "startPlaying"
		result["source"] = "aiAdvantage"
		result["firstSeat"] = int(advantages[0]["seat"])
		result["advantages"] = advantages
	return result


static func candidate_has_ai_advantage(landlord_seats: Array, candidates: Array, context: Dictionary, hand_features) -> bool:
	return candidates.size() > 1 \
		and landlord_seats.size() > 1 \
		and bool(context.get("allLandlordsAreBots", false)) \
		and typeof(hand_features) == TYPE_CALLABLE \
		and hand_features.is_valid()


## 地主到下一地主之间农民数最多者拥有先手优先权。
static func landlord_gap_info(landlord_seats: Array, seat_count: int) -> Dictionary:
	if seat_count <= 0:
		return { "gaps": [], "maxGap": 0, "candidates": [] }
	var gaps: Array = []
	for from_seat in landlord_seats:
		var farmers_passed := 0
		for offset in range(1, seat_count + 1):
			var seat: int = (int(from_seat) + offset) % seat_count
			if landlord_seats.has(seat):
				break
			farmers_passed += 1
		gaps.append({ "seat": from_seat, "farmersPassed": farmers_passed })
	var max_gap := 0
	for item in gaps:
		max_gap = maxi(max_gap, int(item["farmersPassed"]))
	var candidates: Array = []
	for item in gaps:
		if int(item["farmersPassed"]) == max_gap:
			candidates.append(item["seat"])
	return { "gaps": gaps, "maxGap": max_gap, "candidates": candidates }


static func choose_by_first_player_priority(gap_info: Dictionary, first_candidate: int, second_candidate: int) -> int:
	var first_gap := -1
	var second_gap := -1
	for item in gap_info.get("gaps", []):
		if int(item["seat"]) == first_candidate:
			first_gap = int(item["farmersPassed"])
		if int(item["seat"]) == second_candidate:
			second_gap = int(item["farmersPassed"])
	if first_gap != second_gap:
		return first_candidate if first_gap > second_gap else second_candidate
	return mini(first_candidate, second_candidate)


static func landlord_first_player_advantage(hand_features: Callable, hand: Array, seat: int) -> Dictionary:
	var features: Dictionary = hand_features.call(hand)
	# 只看自己的牌：手数越少、炸弹/高牌越多，先手优势越大。
	var bombs := int(features.get("bombs", 0))
	var high_cards := int(features.get("highCards", 0))
	var jokers := int(features.get("jokers", 0))
	var twos := int(features.get("twos", 0))
	var moves := int(features.get("moves", 0))
	return {
		"seat": seat,
		"moves": moves,
		"bombs": bombs,
		"highCards": high_cards,
		"jokers": jokers,
		"score": bombs * 120 + high_cards * 9 + jokers * 18 + twos * 4 - moves * 100,
	}


static func rank_first_player_advantages(landlord_seats: Array, hands: Array, hand_features: Callable) -> Array:
	var advantages: Array = []
	for seat in landlord_seats:
		advantages.append(landlord_first_player_advantage(hand_features, hands[int(seat)], int(seat)))
	advantages.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["score"] != b["score"]:
			return float(a["score"]) > float(b["score"])
		if a["bombs"] != b["bombs"]:
			return int(a["bombs"]) > int(b["bombs"])
		if a["highCards"] != b["highCards"]:
			return int(a["highCards"]) > int(b["highCards"])
		return int(a["seat"]) < int(b["seat"]))
	return advantages