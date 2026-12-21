extends RefCounted
## 顶栏状态映射：把状态快照压成房间身份、阶段徽标和一行关键状态。

const PHASE_TEXT: Dictionary = {
	"waiting": "等待开局",
	"landlordAssignment": "地主标记 · 指定地主",
	"landlordCardSelection": "地主标记 · 挑选地主牌",
	"postLandlordDecision": "加倍卡 · 明牌询问",
	"firstPlayerSelection": "地主标记 · 决定先手",
	"bidding": "叫分",
	"playing": "出牌中",
	"ended": "本局结束",
}


static func render_topbar(
	room_label: Label,
	mode_button: Button,
	phase_label: Label,
	state: Dictionary
) -> void:
	var mode: Dictionary = state.get("mode", {})
	var round_text := "第 %d 局" % maxi(1, int(state.get("round", 0)))
	room_label.text = "房间 %s · %s" % [str(state.get("roomCode", "")), round_text]
	mode_button.text = "%s  ▾" % str(mode.get("name", "模式"))
	var phase := str(state.get("phase", "waiting"))
	var phase_text := str(PHASE_TEXT.get(phase, phase))
	var settlement = state.get("settlement")
	if phase == "ended" and typeof(settlement) == TYPE_DICTIONARY:
		phase_text = "地主获胜" if bool(settlement.get("landlordWon", false)) else "农民获胜"
	phase_label.text = phase_text


static func render_overview(
	lines: Array,
	state: Dictionary,
	seat_name: Callable,
	format_score: Callable
) -> void:
	if lines.is_empty() or not (lines[0] is Label):
		return
	var phase := str(state.get("phase", "waiting"))
	var summary_parts: PackedStringArray = []
	if phase == "waiting":
		var occupied := 0
		for player in state.get("players", []):
			if typeof(player) == TYPE_DICTIONARY and not bool(player.get("empty", false)):
				occupied += 1
		var total := int(state.get("mode", {}).get("playerCount", 0))
		if total > 0:
			summary_parts.append("已入座 %d/%d" % [occupied, total])
		else:
			summary_parts.append("已入座 %d 人" % occupied)
	elif phase == "ended":
		var settlement = state.get("settlement")
		if typeof(settlement) == TYPE_DICTIONARY:
			var data: Dictionary = settlement
			summary_parts.append("胜者：%s" % ("地主" if bool(data.get("landlordWon", false)) else "农民"))
			if data.get("poolScore") != null:
				summary_parts.append("总分 %s" % str(format_score.call(data.get("poolScore"))))
			if data.get("multiplier") != null:
				summary_parts.append("倍率 ×%s" % str(format_score.call(data.get("multiplier"))))
	else:
		var current := _current_actor_text(state, seat_name)
		if current != "":
			summary_parts.append(current)
		var landlord_need := int(state.get("landlordWinNeed", 0))
		var farmer_need := int(state.get("farmerWinNeed", 0))
		if landlord_need > 0:
			summary_parts.append("地主 %d/%d" % [int(state.get("landlordFinishedMarkers", 0)), landlord_need])
		if farmer_need > 0:
			summary_parts.append("农民 %d/%d" % [int(state.get("farmerFinishedCount", 0)), farmer_need])
		if state.get("roundScore") != null:
			summary_parts.append("总分 %s" % str(format_score.call(state.get("roundScore"))))
		if state.get("multiplier") != null:
			summary_parts.append("倍率 ×%s" % str(format_score.call(state.get("multiplier"))))
	if summary_parts.is_empty():
		summary_parts.append("等待牌局状态")
	var status_label: Label = lines[0]
	status_label.text = " · ".join(summary_parts)
	status_label.tooltip_text = status_label.text
	status_label.custom_minimum_size.x = 86 if phase == "waiting" else 335


static func _current_actor_text(state: Dictionary, seat_name: Callable) -> String:
	if state.get("turnSeat") != null:
		return "当前：%s 出牌" % str(seat_name.call(int(state["turnSeat"])))
	if state.get("bidTurnSeat") != null:
		return "当前：%s 叫分" % str(seat_name.call(int(state["bidTurnSeat"])))
	if state.get("pendingAssignmentSeat") != null:
		return "当前：%s 指定地主" % str(seat_name.call(int(state["pendingAssignmentSeat"])))
	var phase := str(state.get("phase", ""))
	match phase:
		"landlordCardSelection":
			return "当前：地主选牌"
		"postLandlordDecision":
			return "当前：加倍/明牌询问"
		"firstPlayerSelection":
			return "当前：决定先手"
	return ""
