extends SceneTree
## 第四版对第三版，同牌换边，包含独龙。使用服务端后台策略，离线不限定思考时间。
const ControlCandidate = preload("res://tests/fourth_control_candidate.gd")
const ShapeCandidate = preload("res://tests/fourth_shape_candidate.gd")
const PlanCandidate = preload("res://tests/fourth_plan_candidate.gd")
const Agent = preload("res://scripts/ai/agent.gd")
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
	# 种子、牌数之后可指定 shape（散单）、plan（副牌）、turns（手数）、
	# cost（手数和散单、用炸成本）或 blend（叠加规划评分）。
	# before_cover 关闭地主相邻时的拆组让牌。before_bomb_finish 和 before_contest 分别回退大炸收尾和整炸冲刺。
	# intercept 仅胜点拦截。before_team 复现加入末位拦截前的第四版。
	# guard16、guard20 和 guard_all 复现动态分工前的门槛对照，wings 双方均复核副牌。
	# control 优先难接牌，reserve 优先易接牌，finish 两手收尾，surplus 多星炸余张。
	var variant := args[2] if args.size() > 2 else "fourth"
	var original = Agent.get_policy("six3")
	var base := Heuristic.new(original.weights, original.value_model, {
		"pimc": false, "endgameValueModel": original.endgame_value_models,
	})
	var third := Agent.make_advanced_policy("third", base, true)
	var fourth: RefCounted
	var trial: Heuristic
	match variant:
		# 例如 -- 7700001 1000 weight breakBomb 30。只修改当局第四版所属阵营。
		"weight":
			if args.size() != 5 or args[3] not in ["afterMoves", "cardsShed", "highUsed", "valueWeight", "breakBomb"] \
					or not args[4].is_valid_float() or not is_finite(float(args[4])):
				printerr("weight 需要评分权重名和有限数值")
				quit(1)
				return
			trial = Heuristic.new(base.weights, base.value_model, {
				"pimc": false, "endgameValueModel": base.endgame_value_models,
			})
			fourth = Agent.make_advanced_policy("fourth", trial, true)
		"shape": fourth = ShapeCandidate.new(base)
		"plan", "turns", "cost", "blend":
			var candidate := PlanCandidate.new(base)
			candidate.variant = variant
			fourth = candidate
		"intercept", "control", "reserve", "wings", "finish", "surplus":
			var candidate := ControlCandidate.new(base)
			candidate.variant = variant
			fourth = candidate
		"fourth", "before_high", "before_cover", "before_bomb_finish", "before_contest", "before_team", "guard16", "guard20", "guard_all":
			fourth = Agent.make_advanced_policy("fourth", base, true)
			fourth.partner_cover = variant in ["fourth", "before_high"]
			fourth.bomb_finish = variant in ["fourth", "before_high", "before_cover"]
			fourth.contest_finish = variant in ["fourth", "before_high", "before_cover", "before_bomb_finish"]
			var limits := { "before_team": 0, "guard16": 16, "guard20": 20, "guard_all": 32 }
			if limits.has(variant):
				fourth.dynamic_roles = false
				fourth.farmer_guard_limit = limits[variant]
		_:
			printerr("未知第四版实验策略 ", variant)
			quit(1)
			return
	# 拆炸实验以高牌调参后的地主为基线，先前的权重实验保留原基线。
	fourth.reserve_high = variant == "fourth" or (variant == "weight" and args[3] == "breakBomb")
	for deal in range(first, first + count):
		var wins := []
		for camp in ["landlord", "farmer"]:
			if variant == "weight":
				for role in base.weights:
					trial.weights[role][args[3]] = float(args[4]) if role == camp else base.weights[role][args[3]]
			var result := Simulator.play_game({
				"seed": deal,
				"modeId": "six3",
				"policyFor": func(state, seat): return fourth if state.roles[seat] == camp else third,
				"onDecision": _check,
			})
			if invalid or result.winnerCamp == null:
				printerr("失败种子 ", deal)
				quit(1)
				return
			wins.append(int(result.winnerCamp == camp))
		print("PAIR,%d,%d,%d" % [deal, wins[0], wins[1]])
	quit()
