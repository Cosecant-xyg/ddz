extends SceneTree
## 三人模式固定种子换边对照。-- 后可传起始种子和牌局对数，例如 -- 145 96。
## 模拟器不含叫分、明牌及 1.5 秒时间限制，结果只比较打牌策略。

const Agent = preload("res://scripts/ai/agent.gd")
const AdvancedPolicy = preload("res://scripts/ai/advanced_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var first := int(args[0]) if args.size() > 0 else 1
	var pairs := int(args[1]) if args.size() > 1 else 10
	if first < 1 or pairs < 1:
		printerr("起始种子和牌局对数必须为正数")
		quit(1)
		return
	var base = Agent.get_policy("classic3")
	var advanced := AdvancedPolicy.new(base)
	var wins := { "landlord": 0, "farmer": 0 }
	for seed_value in range(first, first + pairs):
		for camp in ["landlord", "farmer"]:
			var result := Simulator.play_game({
				"seed": seed_value,
				"modeId": "classic3",
				"policyFor": func(state, seat):
					return advanced if state.roles[seat] == camp else base,
			})
			if result.winnerCamp == null:
				printerr("种子 %d 未正常结束" % seed_value)
				quit(1)
				return
			if result.winnerCamp == camp:
				wins[camp] += 1
		print("种子 %d，战术AI 累计胜局，地主 %d，农民 %d" % [seed_value, wins.landlord, wins.farmer])
	print("战术AI 共赢 %d / %d 局" % [wins.landlord + wins.farmer, pairs * 2])
	quit(0)
