extends RefCounted
## 对局导出纯模型：把牌局状态、完整历史事件与结算信息整理成可写入文件的文本。

const Util = preload("res://scripts/core/util.gd")
const ScoreFormat = preload("res://scripts/ui/table_number_format.gd")


static func build_export_text(room_state: Dictionary, events: Array) -> String:
	var lines: PackedStringArray = []
	lines.append("斗地主对局记录")
	lines.append("房间：%s" % str(room_state.get("roomCode", "")))
	lines.append("模式：%s" % export_mode_text(room_state))
	lines.append("局数：第 %d 局" % int(room_state.get("round", 0)))
	lines.append("导出时间：%s" % export_timestamp())
	lines.append("")
	var exported_events: Array = events
	if not exported_events.is_empty():
		for entry in exported_events:
			lines.append(history_event_text(entry))
	else:
		for entry in room_state.get("history", []):
			if typeof(entry) == TYPE_DICTIONARY and int(entry.get("round", -1)) == int(room_state.get("round", -1)):
				lines.append(str(entry.get("text", "")))
	lines.append("")
	var settlement = room_state.get("settlement")
	if typeof(settlement) == TYPE_DICTIONARY:
		var pool = settlement.get("poolScore")
		if not Util.is_number(pool):
			pool = settlement.get("unitScore")
		if not Util.is_number(pool):
			pool = 0
		lines.append("结算：本局总分 %s，倍率 x%s，%s" % [
			ScoreFormat.format_full_score(pool),
			ScoreFormat.format_full_score(settlement.get("multiplier", 1)),
			"地主阵营获胜" if bool(settlement.get("landlordWon", false)) else "农民阵营获胜",
		])
		for player in room_state.get("players", []):
			if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
				continue
			if not Util.is_number(player.get("roundDelta")):
				continue
			var delta = player["roundDelta"]
			lines.append("%s：%s %s%s = %s（打出 %d 张，出完奖励 %s）" % [
				str(player.get("name", "")),
				ScoreFormat.format_full_score(player.get("roundStartScore", 0)),
				"+" if delta >= 0 else "",
				ScoreFormat.format_full_score(delta),
				ScoreFormat.format_full_score(player.get("score", 0)),
				int(player.get("cardsPlayed", 0)),
				ScoreFormat.format_full_score(player.get("finishBonus", 0)),
			])
	var remaining: Array = room_state.get("remainingHands", [])
	if not remaining.is_empty():
		lines.append("")
		lines.append("终局剩余手牌：")
		for hand in remaining:
			if typeof(hand) != TYPE_DICTIONARY:
				continue
			var cards: Array = hand.get("cards", [])
			lines.append("%s-%s-剩余 %d 张：%s" % [
				str(hand.get("role", "")), str(hand.get("name", "")), cards.size(),
				cards_display_text(cards),
			])
	return "\r\n".join(lines)


static func export_filename(room_state: Dictionary) -> String:
	var clock: Dictionary = Time.get_datetime_dict_from_system()
	return "斗地主-%s-第%d局-%04d%02d%02d-%02d%02d.txt" % [
		str(room_state.get("roomCode", "")), int(room_state.get("round", 0)),
		int(clock["year"]), int(clock["month"]), int(clock["day"]), int(clock["hour"]), int(clock["minute"]),
	]


static func export_timestamp() -> String:
	var clock: Dictionary = Time.get_datetime_dict_from_system()
	return "%04d/%02d/%02d %02d:%02d:%02d" % [
		int(clock["year"]), int(clock["month"]), int(clock["day"]),
		int(clock["hour"]), int(clock["minute"]), int(clock["second"]),
	]


static func export_mode_text(room_state: Dictionary) -> String:
	var mode = room_state.get("mode")
	if typeof(mode) != TYPE_DICTIONARY:
		return "-"
	var text := "%d 人 · %d 副 · %d 地主" % [
		int(mode.get("playerCount", 0)), int(mode.get("deckCount", 0)), int(mode.get("landlordSlots", 0)),
	]
	if not bool(mode.get("testMode", false)):
		return text
	var settings = room_state.get("roundSettings")
	var config = room_state.get("testConfig")
	if typeof(settings) != TYPE_DICTIONARY:
		settings = {}
	if typeof(config) != TYPE_DICTIONARY:
		config = {}
	var landlord_need = 1
	if settings.get("landlordWinNeed") != null:
		landlord_need = settings["landlordWinNeed"]
	elif config.get("landlordWinNeed") != null:
		landlord_need = config["landlordWinNeed"]
	var farmer_need: Variant = "auto"
	if room_state.get("farmerWinNeed") != null:
		farmer_need = room_state["farmerWinNeed"]
	elif config.get("farmerWinNeed") != null:
		farmer_need = config["farmerWinNeed"]
	var visible := true
	if settings.has("landlordCardsVisible"):
		visible = settings.get("landlordCardsVisible") != false
	elif config.has("landlordCardsVisible"):
		visible = config.get("landlordCardsVisible") != false
	text += "（测试模式：手牌%d/地主%s/农民%s/地主牌%s）" % [
		int(mode.get("farmerHandCount", 0)), str(landlord_need), str(farmer_need),
		"可见" if visible else "隐藏",
	]
	return text


static func export_round_events(room_state: Dictionary) -> Array:
	var result: Array = []
	for entry in room_state.get("history", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int(entry.get("round", -1)) != int(room_state.get("round", -1)):
			continue
		if entry.get("event") != null:
			result.append(entry)
	return result


static func history_event_text(entry: Dictionary) -> String:
	var event = entry.get("event")
	if typeof(event) != TYPE_DICTIONARY:
		return str(entry.get("text", ""))
	var data: Dictionary = event
	match str(data.get("type", "")):
		"setup":
			return "\r\n".join(setup_event_lines(data))
		"aiPreference":
			return ai_preference_event_text(data)
		"play":
			return "%s（%s）——%s：%s" % [
				str(data.get("name", "")), str(data.get("role", "")),
				str(data.get("comboLabel", "")), str(data.get("cardText", "")),
			]
		"lowCards":
			return "%s（%s）剩余 %d 张牌" % [
				str(data.get("name", "")), str(data.get("role", "")), int(data.get("count", 0)),
			]
		"finish":
			return "%s-%s-已出完牌" % [str(data.get("role", "")), str(data.get("name", ""))]
		"victory":
			return "%s阵营胜利" % str(data.get("camp", ""))
	return str(entry.get("text", ""))


static func setup_event_lines(event: Dictionary) -> PackedStringArray:
	var player_parts: PackedStringArray = []
	for player in event.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var entitlement := int(player.get("entitlement", 1))
		player_parts.append("%s（%s%s）" % [
			str(player.get("name", "")), str(player.get("role", "")),
			"×%d" % entitlement if entitlement > 1 else "",
		])
	var group_parts: PackedStringArray = []
	for group in event.get("landlordGroups", []):
		if typeof(group) != TYPE_DICTIONARY:
			continue
		var name := str(group.get("name", "")) if group.get("name") != null else "未选择"
		var role := "（%s）" % str(group["role"]) if group.get("role") != null else ""
		group_parts.append("%s%s 第%d组：%s" % [
			name, role, int(group.get("index", 0)), cards_display_text(group.get("cards", [])),
		])
	return PackedStringArray([
		"开局身份：%s" % "、".join(player_parts),
		"地主牌：%s" % "；".join(group_parts),
	])


static func ai_preference_event_text(event: Dictionary) -> String:
	var preference_parts: PackedStringArray = []
	for player in event.get("preferences", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var score_parts: PackedStringArray = []
		for group in player.get("groups", []):
			if typeof(group) == TYPE_DICTIONARY:
				score_parts.append("第%d组 %s" % [int(group.get("index", 0)), str(group.get("score", 0))])
		var preferred := "偏好第%d组" % int(player.get("preferredGroupIndex", 0)) \
			if player.get("preferredGroupId") != null else "无明确偏好"
		preference_parts.append("%s：%s，%s" % [
			str(player.get("name", "")), " / ".join(score_parts), preferred,
		])
	var assignment_parts: PackedStringArray = []
	for item in event.get("assignment", []):
		if typeof(item) == TYPE_DICTIONARY:
			assignment_parts.append("%s 第%d组" % [str(item.get("name", "")), int(item.get("index", 0))])
	return "AI地主偏好：%s；分配：%s" % ["；".join(preference_parts), "；".join(assignment_parts)]


static func cards_display_text(cards) -> String:
	if typeof(cards) != TYPE_ARRAY:
		return ""
	var sorted: Array = (cards as Array).duplicate()
	sorted.sort_custom(func(a, b) -> bool:
		var rank_a := int(a.get("rank", 0)) if typeof(a) == TYPE_DICTIONARY else 0
		var rank_b := int(b.get("rank", 0)) if typeof(b) == TYPE_DICTIONARY else 0
		if rank_a != rank_b:
			return rank_a > rank_b
		return suit_order_of(a) < suit_order_of(b))
	var parts: PackedStringArray = []
	for card in sorted:
		if typeof(card) == TYPE_DICTIONARY:
			parts.append(str(card.get("display", card.get("label", "?"))))
		else:
			parts.append(str(card))
	return " ".join(parts)


static func suit_order_of(card) -> int:
	if typeof(card) != TYPE_DICTIONARY:
		return 99
	match str(card.get("suit", "")):
		"S":
			return 0
		"H":
			return 1
		"C":
			return 2
		"D":
			return 3
		"SJ":
			return 4
		"BJ":
			return 5
	return 99
