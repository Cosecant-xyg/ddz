extends RefCounted
## 顶栏与对局概览：把状态快照映射为纯文本，不持有场景节点。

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
	mode_label: Label,
	phase_label: Label,
	state: Dictionary
) -> void:
	var mode: Dictionary = state.get("mode", {})
	room_label.text = "房间 %s" % str(state.get("roomCode", ""))
	mode_label.text = "%s · 第 %d 局" % [
		str(mode.get("name", "")),
		maxi(1, int(state.get("round", 0))),
	]
	var phase := str(state.get("phase", "waiting"))
	phase_label.text = str(PHASE_TEXT.get(phase, phase))


static func render_overview(
	lines: Array,
	state: Dictionary,
	seat_name: Callable,
	format_score: Callable
) -> void:
	if lines.size() < 3:
		return
	var mode: Dictionary = state.get("mode", {})
	var landlord_names: PackedStringArray = []
	for player in state.get("players", []):
		if bool(player.get("isLandlord", false)):
			landlord_names.append(str(player.get("name", "")))
	var landlord_text := "、".join(landlord_names) if not landlord_names.is_empty() else "未确定"
	var current := "—"
	if state.get("turnSeat") != null:
		current = "%s 出牌" % str(seat_name.call(int(state["turnSeat"])))
	elif state.get("bidTurnSeat") != null:
		current = "%s 叫分" % str(seat_name.call(int(state["bidTurnSeat"])))
	elif state.get("pendingAssignmentSeat") != null:
		current = "%s 指定地主" % str(seat_name.call(int(state["pendingAssignmentSeat"])))
	elif str(state.get("phase", "")) == "landlordCardSelection":
		current = "地主选牌"
	elif str(state.get("phase", "")) == "postLandlordDecision":
		current = "加倍/明牌询问"
	elif str(state.get("phase", "")) == "firstPlayerSelection":
		current = "决定先手"
	lines[0].text = "地主：%s · 名额 %s" % [
		landlord_text,
		str(mode.get("landlordSlots", 1)),
	]
	lines[1].text = "当前：%s · 地主 %s/%s · 农民 %s/%s" % [
		current,
		str(state.get("landlordFinishedMarkers", 0)),
		str(state.get("landlordWinNeed", "?")),
		str(state.get("farmerFinishedCount", 0)),
		str(state.get("farmerWinNeed", "?")),
	]
	lines[2].text = "总分 %s · 倍率 x%s · 炸弹 %d · 胜者 %s" % [
		str(format_score.call(state.get("baseScore", 0))),
		str(format_score.call(state.get("multiplier", 1))),
		int(state.get("bombCount", 0)),
		str(seat_name.call(int(state.get("winnerSeat", -1)))) if state.get("winnerSeat") != null else "—",
	]