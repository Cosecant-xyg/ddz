extends SceneTree
## 同牌换边，包含独龙。使用服务端后台策略，离线不限定思考时间。
const Agent = preload("res://scripts/ai/agent.gd")
const Advanced = preload("res://scripts/ai/advanced_policy.gd")
const Third = preload("res://scripts/ai/third_policy.gd")
const Heuristic = preload("res://scripts/ai/heuristic_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")

var invalid := false


func _check(entry: Dictionary) -> void:
	var obs: Dictionary = entry.observation
	var action: Dictionary = entry.action
	if action.action == "play":
		invalid = invalid or not obs.legalMoves.has(action.move)
	else:
		invalid = invalid or action.action != "pass" or obs.currentCombo == null


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var first := int(args[0])
	var count := int(args[1])
	var original = Agent.get_policy("six3")
	var base := Heuristic.new(original.weights, original.value_model, {
		"pimc": false, "endgameValueModel": original.endgame_value_models,
	})
	var third := Third.new(base)
	var advanced := Advanced.new(base)
	for deal in range(first, first + count):
		var wins := []
		for camp in ["landlord", "farmer"]:
			var result := Simulator.play_game({
				"seed": deal,
				"modeId": "six3",
				"policyFor": func(state, seat): return third if state.roles[seat] == camp else advanced,
				"onDecision": _check,
			})
			if invalid or result.winnerCamp == null:
				printerr("失败种子 ", deal)
				quit(1)
				return
			wins.append(int(result.winnerCamp == camp))
		print("PAIR,%d,%d,%d" % [deal, wins[0], wins[1]])
	quit()
