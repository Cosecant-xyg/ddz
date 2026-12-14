extends RefCounted
## 两个地主 / 两组牌的特殊分配：各自只用自身手牌形成偏好，再处理冲突。

const FirstPlayerPlanner = preload("res://scripts/game/first_player_planner.gd")
const Support = preload("res://scripts/game/landlord_plan_support.gd")

## 两个地主 / 两组：各自只用自己的手牌形成偏好，再按偏好与先手优先级分配。
static func build_plan(context: Dictionary) -> Dictionary:
	if not Support.context_ready(context):
		return Support.no_plan()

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
			"name": Support.seat_name(context, int(seat)),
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
				winner = FirstPlayerPlanner.choose_by_first_player_priority(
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
		var winner: int = FirstPlayerPlanner.choose_by_first_player_priority(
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
			"name": Support.seat_name(context, int(seat)),
		})
	return Support.plan_result(plan, preferences, assignment, reason)


static func _group_by_id(first_group: Dictionary, second_group: Dictionary, group_id) -> Dictionary:
	return first_group if group_id == first_group["group"]["id"] else second_group


static func _other_group(first_group: Dictionary, second_group: Dictionary, group: Dictionary) -> Dictionary:
	return second_group if group == first_group else first_group
