extends RefCounted
## 将 AI 地主偏好与分配结果格式化为稳定的历史事件。

const HISTORY_EVENT_TYPE := "aiPreference"


## 把 AI 偏好转成可写入历史的消息，保持文本与事件字段不变。
static func format(preferences: Array, assignment: Array, reason: String) -> Dictionary:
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
