extends RefCounted
## 地主选组模块共享的纯输入校验与结果构造工具。


static func context_ready(context: Dictionary) -> bool:
	if not bool(context.get("cardsVisible", false)):
		return false
	if not bool(context.get("allLandlordsAreBots", false)):
		return false
	var callback = context.get("handFeatures")
	return typeof(callback) == TYPE_CALLABLE and callback.is_valid()


static func seat_name(context: Dictionary, seat: int) -> String:
	var names: Array = context.get("seatNames", [])
	if seat < 0 or seat >= names.size():
		return "空位"
	return str(names[seat])


static func plan_result(plan: Dictionary, preferences: Array, assignment: Array, reason: String) -> Dictionary:
	return {
		"plan": plan,
		"preferences": preferences,
		"assignment": assignment,
		"reason": reason,
	}


static func no_plan() -> Dictionary:
	return {
		"plan": null,
		"preferences": null,
		"assignment": [],
		"reason": "",
	}


static func filled(size: int, value) -> Array:
	var result: Array = []
	result.resize(size)
	result.fill(value)
	return result
