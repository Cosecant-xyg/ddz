extends RefCounted
## 地主选组统一入口。具体算法、历史格式和先手判定分别由独立纯模块承担。

const MultiGroupPlanner = preload("res://scripts/game/landlord_multi_group_planner.gd")
const TwoGroupPlanner = preload("res://scripts/game/landlord_two_group_planner.gd")
const PreferenceFormatter = preload("res://scripts/game/landlord_preference_formatter.gd")
const FirstPlayerPlanner = preload("res://scripts/game/first_player_planner.gd")


static func build_plan(context: Dictionary) -> Dictionary:
	var landlord_seats: Array = context.get("landlordSeats", [])
	var groups: Array = context.get("landlordGroups", [])
	if landlord_seats.size() == 2 and groups.size() == 2:
		return TwoGroupPlanner.build_plan(context)
	return MultiGroupPlanner.build_plan(context)


static func build_multi_group_plan(context: Dictionary) -> Dictionary:
	return MultiGroupPlanner.build_plan(context)


## 先手判定已拆到 first_player_planner.gd；以下代理保留旧公开接口。
static func landlord_gap_info(landlord_seats: Array, seat_count: int) -> Dictionary:
	return FirstPlayerPlanner.landlord_gap_info(landlord_seats, seat_count)


static func choose_by_first_player_priority(gap_info: Dictionary, first_candidate: int, second_candidate: int) -> int:
	return FirstPlayerPlanner.choose_by_first_player_priority(gap_info, first_candidate, second_candidate)


static func landlord_first_player_advantage(hand_features: Callable, hand: Array, seat: int) -> Dictionary:
	return FirstPlayerPlanner.landlord_first_player_advantage(hand_features, hand, seat)


static func rank_first_player_advantages(landlord_seats: Array, hands: Array, hand_features: Callable) -> Array:
	return FirstPlayerPlanner.rank_first_player_advantages(landlord_seats, hands, hand_features)


## 把 AI 偏好转成可写入历史的消息，保持文本与事件字段不变。
static func format_preference_history(preferences: Array, assignment: Array, reason: String) -> Dictionary:
	return PreferenceFormatter.format(preferences, assignment, reason)
