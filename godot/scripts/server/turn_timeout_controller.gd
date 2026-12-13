extends RefCounted
## 真人回合超时控制：把超时规划转换为一次真实的出牌阶段动作。
##
## 本模块不读写服务器 runtime、不广播，也不建立下一回合计时。
## ServerTickController 负责判断当前截止时间是否归属该座位，并在执行后刷新状态。

const HintPlanner = preload("res://scripts/server/hint_planner.gd")
const AutomationPlanner = preload("res://scripts/server/automation_planner.gd")
const PlayingPhaseActions = preload("res://scripts/server/playing_phase_actions.gd")


## 执行当前座位的超时动作。返回：
## { handled: bool, action: "pass" | "play" | "none", reason: String }
static func execute(room, player: Dictionary) -> Dictionary:
	var seat := int(player.get("seat", -1))
	if seat < 0:
		return _unhandled("none")
	var hand: Array = room.hands[seat] if seat < room.hands.size() else []
	var legal_moves: Array = []
	if room.currentCombo == null or room.currentCombo.is_empty():
		legal_moves = HintPlanner.sorted_hint_moves(room, hand)
	var timeout_plan := AutomationPlanner.timeout_action(
		room.currentCombo,
		not legal_moves.is_empty(),
	)
	var action := str(timeout_plan.get("action", "none"))
	var reason := str(timeout_plan.get("reason", ""))
	match action:
		"pass":
			var pass_result: Dictionary = PlayingPhaseActions.pass_turn(room, player, reason)
			return _result(bool(pass_result.get("ok", false)), "pass", reason)
		"play":
			var move: Dictionary = legal_moves[0]
			var play_result: Dictionary = PlayingPhaseActions.play(
				room, player, move["cards"], move["combo"],
			)
			if bool(play_result.get("ok", false)):
				room.push_history("%s %s" % [str(player["name"]), reason])
			return _result(bool(play_result.get("ok", false)), "play", reason)
	return _unhandled(action)


static func _result(handled: bool, action: String, reason: String) -> Dictionary:
	return { "handled": handled, "action": action, "reason": reason }


static func _unhandled(action: String) -> Dictionary:
	return { "handled": false, "action": action, "reason": "" }