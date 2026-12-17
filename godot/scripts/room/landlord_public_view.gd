extends RefCounted
## 地主公共牌面投影：根据阶段、可见性和查看者座位生成脱敏快照。

const Cards = preload("res://scripts/core/cards.gd")


static func public_groups(phase: String, groups: Array, cards_visible: bool,
		viewer_seat: int = -1) -> Array:
	if phase == "waiting" or groups.is_empty():
		return []
	var selection_phase := phase == "landlordCardSelection" or phase == "firstPlayerSelection"
	var after_claim := phase == "playing" or phase == "ended" \
		or phase == "postLandlordDecision"
	var result: Array = []
	for group in groups:
		# 可见模式下，选组前就公开各组牌；隐藏模式下，只有认领者在本局开始后能看到自己那组。
		var revealed := (selection_phase or after_claim) if cards_visible \
			else (after_claim and group["claimedBy"] != null and int(group["claimedBy"]) == viewer_seat)
		var cards: Array = []
		if revealed:
			cards = Cards.clone_cards(group["cards"])
		else:
			for index in group["cards"].size():
				cards.append({ "id": "hidden-%s-%d" % [str(group["id"]), index], "hidden": true })
		result.append({
			"id": group["id"],
			"claimedBy": group["claimedBy"],
			"cards": cards,
		})
	return result


static func public_bottom_cards(public_groups_result: Array) -> Array:
	var result: Array = []
	for group in public_groups_result:
		result.append_array(group["cards"])
	return result
