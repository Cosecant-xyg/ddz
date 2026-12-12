extends RefCounted
## 地主选组与先手优先级的纯规划逻辑。
## 本模块只读取显式 context，不修改 Room、不写历史、不触发随机数。

const HISTORY_EVENT_TYPE := "aiPreference"


static func build_plan(context: Dictionary) -> Dictionary:
	var landlord_seats: Array = context.get("landlordSeats", [])
	var groups: Array = context.get("landlordGroups", [])
	if landlord_seats.size() == 2 and groups.size() == 2:
		return _build_two_group_plan(context)
	return build_multi_group_plan(context)


## 任意地主数 / 组数：逐个地主评估每组，再用穷举分配避免多人抢同一组。
static func build_multi_group_plan(context: Dictionary) -> Dictionary:
	var groups: Array = context.get("landlordGroups", [])
	var landlord_seats: Array = context.get("landlordSeats", [])
	var entitlements: Array = context.get("landlordEntitlements", [])
	var hands: Array = context.get("hands", [])
	if groups.is_empty() or landlord_seats.is_empty():
		return _no_plan()
	if not _context_ready(context):
		return _no_plan()

	var slots: Array = []
	for seat in landlord_seats:
		var entitlement_index := int(seat)
		var entitlement := int(entitlements[entitlement_index]) if entitlement_index >= 0 and entitlement_index < entitlements.size() else 0
		for _index in maxi(0, entitlement):
			slots.append(seat)
	if slots.size() != groups.size():
		return _no_plan()

	var hand_features: Callable = context["handFeatures"]
	var moves_by_seat_group: Dictionary = {}
	for seat in landlord_seats:
		var hand: Array = hands[int(seat)]
		for group_index in groups.size():
			var merged: Array = hand.duplicate()
			merged.append_array(groups[group_index]["cards"])
			moves_by_seat_group["%d:%d" % [seat, group_index]] = int(
				hand_features.call(merged).get("moves", 0)
			)

	var state := { "best": null, "bestScore": -INF }
	var used: Array = _filled(groups.size(), false)
	var assignment: Array = _filled(slots.size(), -1)
	_search_group_assignment(0, 0.0, slots, groups, used, assignment, moves_by_seat_group, state)
	if state["best"] == null:
		return _no_plan()

	var preferences: Array = []
	for seat in landlord_seats:
		var scored: Array = []
		var preferred = null
		for index in groups.size():
			var moves := int(moves_by_seat_group.get("%d:%d" % [seat, index], 0))
			var item := {
				"groupId": groups[index]["id"],
				"index": index + 1,
				"score": roundf(100.0 / (1.0 + moves) * 10.0) / 10.0,
			}
			scored.append(item)
			if preferred == null or float(item["score"]) > float(preferred["score"]):
				preferred = item
		preferences.append({
			"seat": seat,
			"name": _seat_name(context, int(seat)),
			"groups": scored,
			"preferredGroupId": preferred["groupId"] if preferred != null else null,
			"preferredGroupIndex": preferred["index"] if preferred != null else null,
			"preferredScore": preferred["score"] if preferred != null else 0,
		})

	var plan: Dictionary = {}
	var best: Array = state["best"]
	for slot_index in best.size():
		plan[groups[int(best[slot_index])]["id"]] = slots[slot_index]
	var assignment_list: Array = []
	for index in groups.size():
		var seat = plan[groups[index]["id"]]
		assignment_list.append({
			"groupId": groups[index]["id"],
			"index": index + 1,
			"seat": seat,
			"name": _seat_name(context, int(seat)),
		})
	return _plan_result(plan, preferences, assignment_list, "多地主按各自手牌偏好全局分配")


static func _search_group_assignment(position: int, score: float, slots: Array, groups: Array, used: Array,
		assignment: Array, moves_by_seat_group: Dictionary, state: Dictionary) -> void:
	if position == slots.size():
		if score > float(state["bestScore"]):
			state["bestScore"] = score
			state["best"] = assignment.duplicate()
		return
	var seat: int = slots[position]
	for group_index in groups.size():
		if used[group_index]:
			continue
		used[group_index] = true
		assignment[position] = group_index
		_search_group_assignment(
			position + 1,
			score - float(moves_by_seat_group.get("%d:%d" % [seat, group_index], 0)),
			slots,
			groups,
			used,
			assignment,
			moves_by_seat_group,
			state
		)
		assignment[position] = -1
		used[group_index] = false


## 两个地主 / 两组：各自只用自己的手牌形成偏好，再按偏好与先手优先级分配。
static func _build_two_group_plan(context: Dictionary) -> Dictionary:
	if not _context_ready(context):
		return _no_plan()

	var landlord_seats: Array = context.get("landlordSeats", [])
	var landlord_groups: Array = context.get("landlordGroups", [])
	var hands: Array = context.get("hands", [])
	var hand_features: Callable = context["handFeatures"]
	var groups: Array = []
	for index in landlord_groups.size():
		groups.append({ "group": landlord_groups[index], "index": index + 1 })

	var preferences: Array = []
	for seat in landlord_seats:
		var hand: Array = hands[int(seat)]
		# 只使用“自己的手牌 + 这一组地主牌”，不触碰另一个 AI 的手牌。
		var moves: Array = []
		for item in groups:
			var merged: Array = hand.duplicate()
			merged.append_array(item["group"]["cards"])
			moves.append(int(hand_features.call(merged).get("moves", 0)))
		var total := int(moves[0]) + int(moves[1])
		var score0 := roundf(100.0 * float(moves[1]) / float(total) * 10.0) / 10.0 if total > 0 else 50.0
		var score1 := roundf((100.0 - score0) * 10.0) / 10.0
		var preferred_group = null
		if score0 > score1:
			preferred_group = groups[0]
		elif score1 > score0:
			preferred_group = groups[1]
		var group_scores: Array = []
		for index in groups.size():
			group_scores.append({
				"groupId": groups[index]["group"]["id"],
				"index": groups[index]["index"],
				"score": score0 if index == 0 else score1,
			})
		preferences.append({
			"seat": seat,
			"name": _seat_name(context, int(seat)),
			"groups": group_scores,
			"preferredGroupId": preferred_group["group"]["id"] if preferred_group != null else null,
			"preferredGroupIndex": preferred_group["index"] if preferred_group != null else null,
			"preferredScore": maxf(score0, score1) if preferred_group != null else 50,
			"moves": moves,
		})

	var first_preference: Dictionary = preferences[0]
	var second_preference: Dictionary = preferences[1]
	var first_group: Dictionary = groups[0]
	var second_group: Dictionary = groups[1]
	var assignment_by_seat: Dictionary = {}
	var reason := ""

	if first_preference["preferredGroupId"] != null and second_preference["preferredGroupId"] != null:
		if first_preference["preferredGroupId"] != second_preference["preferredGroupId"]:
			assignment_by_seat[first_preference["seat"]] = _group_by_id(
				first_group, second_group, first_preference["preferredGroupId"]
			)
			assignment_by_seat[second_preference["seat"]] = _group_by_id(
				first_group, second_group, second_preference["preferredGroupId"]
			)
			reason = "偏好组不同"
		else:
			var preferred: Dictionary = _group_by_id(
				first_group, second_group, first_preference["preferredGroupId"]
			)
			var winner: int
			if first_preference["preferredScore"] != second_preference["preferredScore"]:
				winner = first_preference["seat"] if float(first_preference["preferredScore"]) > float(second_preference["preferredScore"]) else second_preference["seat"]
				reason = "偏好组相同，偏好分高者优先"
			else:
				winner = choose_by_first_player_priority(
					context.get("gapInfo", {}), first_preference["seat"], second_preference["seat"]
				)
				reason = "偏好组相同且同分，按先出牌地主优先"
			var loser: int = second_preference["seat"] if winner == first_preference["seat"] else first_preference["seat"]
			assignment_by_seat[winner] = preferred
			assignment_by_seat[loser] = _other_group(first_group, second_group, preferred)
	elif first_preference["preferredGroupId"] != null or second_preference["preferredGroupId"] != null:
		var decided: Dictionary = first_preference if first_preference["preferredGroupId"] != null else second_preference
		var flexible: Dictionary = second_preference if decided == first_preference else first_preference
		var preferred: Dictionary = _group_by_id(first_group, second_group, decided["preferredGroupId"])
		assignment_by_seat[decided["seat"]] = preferred
		assignment_by_seat[flexible["seat"]] = _other_group(first_group, second_group, preferred)
		reason = "一方无明确偏好"
	else:
		var winner: int = choose_by_first_player_priority(
			context.get("gapInfo", {}), first_preference["seat"], second_preference["seat"]
		)
		var loser: int = second_preference["seat"] if winner == first_preference["seat"] else first_preference["seat"]
		assignment_by_seat[winner] = first_group
		assignment_by_seat[loser] = second_group
		reason = "双方均无明确偏好，按先出牌地主优先"

	var plan: Dictionary = {}
	for seat in assignment_by_seat.keys():
		plan[assignment_by_seat[seat]["group"]["id"]] = seat
	var assignment: Array = []
	for item in groups:
		var seat = plan[item["group"]["id"]]
		assignment.append({
			"groupId": item["group"]["id"],
			"index": item["index"],
			"seat": seat,
			"name": _seat_name(context, int(seat)),
		})
	return _plan_result(plan, preferences, assignment, reason)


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


## 把 AI 偏好转成可写入历史的消息，保持文本与事件字段不变。
static func format_preference_history(preferences: Array, assignment: Array, reason: String) -> Dictionary:
	var preference_parts: PackedStringArray = []
	var public_preferences: Array = []
	for item in preferences:
		var score_parts: PackedStringArray = []
		for group in item["groups"]:
			score_parts.append("第%d组 %s" % [int(group["index"]), str(group["score"])])
		var preferred := "，偏好第%d组" % int(item["preferredGroupIndex"]) if item["preferredGroupId"] != null else "，无明确偏好"
		preference_parts.append("%s：%s%s" % [str(item["name"]), " / ".join(score_parts), preferred])
		public_preferences.append({
			"seat": item["seat"],
			"name": item["name"],
			"groups": item["groups"],
			"preferredGroupId": item["preferredGroupId"],
			"preferredGroupIndex": item["preferredGroupIndex"],
			"preferredScore": item["preferredScore"],
		})
	var assignment_parts: PackedStringArray = []
	for item in assignment:
		assignment_parts.append("%s 第%d组" % [str(item["name"]), int(item["index"])])
	return {
		"text": "AI地主偏好：%s；分配：%s（%s）" % [
			"；".join(preference_parts),
			"；".join(assignment_parts),
			reason,
		],
		"event": {
			"type": HISTORY_EVENT_TYPE,
			"preferences": public_preferences,
			"assignment": assignment,
			"reason": reason,
		},
	}


static func _context_ready(context: Dictionary) -> bool:
	if not bool(context.get("cardsVisible", false)):
		return false
	if not bool(context.get("allLandlordsAreBots", false)):
		return false
	var callback = context.get("handFeatures")
	return typeof(callback) == TYPE_CALLABLE and callback.is_valid()


static func _seat_name(context: Dictionary, seat: int) -> String:
	var names: Array = context.get("seatNames", [])
	if seat < 0 or seat >= names.size():
		return "空位"
	return str(names[seat])


static func _group_by_id(first_group: Dictionary, second_group: Dictionary, group_id) -> Dictionary:
	return first_group if group_id == first_group["group"]["id"] else second_group


static func _other_group(first_group: Dictionary, second_group: Dictionary, group: Dictionary) -> Dictionary:
	return second_group if group == first_group else first_group


static func _plan_result(plan: Dictionary, preferences: Array, assignment: Array, reason: String) -> Dictionary:
	return {
		"plan": plan,
		"preferences": preferences,
		"assignment": assignment,
		"reason": reason,
	}


static func _no_plan() -> Dictionary:
	return {
		"plan": null,
		"preferences": null,
		"assignment": [],
		"reason": "",
	}


static func _filled(size: int, value) -> Array:
	var result: Array = []
	result.resize(size)
	result.fill(value)
	return result
