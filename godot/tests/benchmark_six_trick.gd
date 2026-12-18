extends SceneTree
## 六人双地主同牌换边。-- 后依次传起始种子、有效牌组数、对照策略 previous 或 classic。
## 两方使用相同的终手轮转规则。previous 只关闭新版领出权策略，其他决策逻辑完全相同。
const Agent = preload("res://scripts/ai/agent.gd")
const Advanced = preload("res://scripts/ai/advanced_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")

var opportunities := [0, 0]
var covers := [0, 0]
var invalid := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_value := int(args[0]) if args.size() >= 1 else 1
	var pairs := int(args[1]) if args.size() >= 2 else 10
	var opponent := str(args[2]) if args.size() >= 3 else "previous"
	if seed_value < 1 or pairs < 1 or opponent not in ["previous", "classic"]:
		printerr("请传入正整数起始种子、牌组数以及 previous 或 classic")
		quit(1)
		return
	var base = Agent.get_policy("six3")
	var previous := Advanced.new(base)
	previous.consider_finished_lead = false
	var baseline = previous if opponent == "previous" else base
	var advanced := Advanced.new(base)
	var wins := { "landlord": 0, "farmer": 0 }
	var both := [0, 0, 0]
	var valid := 0
	while valid < pairs:
		var current_seed := seed_value
		seed_value += 1
		# 两个地主名额同属一人时农民需要走三家，排除在本次对照之外。
		if Simulator.deal_mode(current_seed, "six3").farmerWinNeed != 2:
			continue
		var pair_wins := 0
		for camp in ["landlord", "farmer"]:
			var result := Simulator.play_game({
				"seed": current_seed,
				"modeId": "six3",
				"policyFor": func(state, seat): return advanced if state.roles[seat] == camp else baseline,
				"onDecision": _check_action.bind(camp),
			})
			if result.winnerCamp == null or invalid > 0:
				printerr("对局未正常结束或出现非法动作，种子 %d" % current_seed)
				quit(1)
				return
			if result.winnerCamp == camp:
				wins[camp] += 1
				pair_wins += 1
		both[pair_wins] += 1
		valid += 1
		if valid % 10 == 0:
			print("已完成 %d 组，当前种子 %d" % [valid, current_seed])
	print("对照 %s，战术AI 地主赢 %d 局，农民赢 %d 局，共 %d/%d 局" % [
		opponent, wins.landlord, wins.farmer, wins.landlord + wins.farmer, valid * 2])
	print("同牌双负、各胜一局、双胜组数 ", both)
	print("紧随走完农民的地主可压但不能直接走完时，对照压牌 %d/%d 次，新版 %d/%d 次" % [
		covers[0], opportunities[0], covers[1], opportunities[1]])
	quit(0)


func _check_action(entry: Dictionary, camp: String) -> void:
	var obs: Dictionary = entry.observation
	var play: bool = entry.action.action == "play"
	if (play and not obs.legalMoves.has(entry.action.move)) or (not play and obs.currentCombo == null):
		invalid += 1
	if obs.currentCombo == null or obs.passCount != 0 or obs.role != "landlord":
		return
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if not owner.finished or owner.role != "farmer" or obs.legalMoves.is_empty():
		return
	if obs.legalMoves.any(func(move): return move.cards.size() == obs.hand.size()):
		return
	var index := 1 if obs.role == camp else 0
	opportunities[index] += 1
	if play:
		covers[index] += 1
