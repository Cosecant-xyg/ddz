extends RefCounted
## 任意地主数 / 组数：逐个地主评估每组，再穷举分配避免多人抢同一组。

const Support = preload("res://scripts/game/landlord_plan_support.gd")

## 任意地主数 / 组数：逐个地主评估每组，再用穷举分配避免多人抢同一组。
static func build_plan(context: Dictionary) -> Dictionary:
	var groups: Array = context.get("landlordGroups", [])
	var landlord_seats: Array = context.get("landlordSeats", [])
	var entitlements: Array = context.get("landlordEntitlements", [])
	var hands: Array = context.get("hands", [])
	if groups.is_empty() or landlord_seats.is_empty():
		return Support.no_plan()
	if not Support.context_ready(context):
		return Support.no_plan()

	var slots: Array = []
	for seat in landlord_seats:
		var entitlement_index := int(seat)
		var entitlement := int(entitlements[entitlement_index]) if entitlement_index >= 0 and entitlement_index < entitlements.size() else 0
		for _index in maxi(0, entitlement):
			slots.append(seat)
	if slots.size() != groups.size():
		return Support.no_plan()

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
	var used: Array = Support.filled(groups.size(), false)
	var assignment: Array = Support.filled(slots.size(), -1)
	_search_group_assignment(0, 0.0, slots, groups, used, assignment, moves_by_seat_group, state)
	if state["best"] == null:
		return Support.no_plan()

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
			"name": Support.seat_name(context, int(seat)),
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
			"name": Support.seat_name(context, int(seat)),
		})
	return Support.plan_result(plan, preferences, assignment_list, "多地主按各自手牌偏好全局分配")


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


