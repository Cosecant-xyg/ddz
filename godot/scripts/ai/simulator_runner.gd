extends RefCounted
## 自对弈运行器：连接发牌、策略决策和规则推进，不直接实现牌局规则。

const Util = preload("res://scripts/core/util.gd")
const SimulatorDealer = preload("res://scripts/ai/simulator_dealer.gd")
const SimulatorRules = preload("res://scripts/ai/simulator_rules.gd")


## policy_for(state, seat) 返回一个带 choose_action(observation, rng) 的策略对象。
static func play_game(options: Dictionary = {}) -> Dictionary:
	var seed_value: int = int(Util.default(options.get("seed"), 0))
	var mode_id: String = str(Util.default(options.get("modeId"), "six3"))
	var policy_for = options.get("policyFor")
	var max_turns: int = int(Util.default(options.get("maxTurns"), 4000))
	var on_decision = options.get("onDecision")
	var state := SimulatorDealer.deal_mode(seed_value, mode_id)
	var policies: Array = []
	for seat in int(state["playerCount"]):
		policies.append(policy_for.call(state, seat) if policy_for != null else null)

	while state["winnerCamp"] == null and int(state["turns"]) < max_turns:
		if state["turnSeat"] == null:
			break
		var seat := int(state["turnSeat"])
		var policy = policies[seat]
		if policy == null:
			push_error("seat %d has no policy" % seat)
			break
		var observation := SimulatorRules.observe(state, seat)
		var action: Dictionary = policy.choose_action(observation, state["rng"])
		if on_decision != null:
			on_decision.call({
				"state": state,
				"seat": seat,
				"observation": observation,
				"action": action,
			})
		var applied := false
		if action == null or action.get("action") == "pass":
			applied = SimulatorRules.apply_pass(state, seat)
		elif action.get("action") == "play":
			applied = SimulatorRules.apply_move(state, seat, action["move"])
		else:
			push_error("unknown action %s" % str(action.get("action")))
			break
		if not applied:
			# 领出时不能 pass、动作被拒时保底打第一手合法牌。
			var fallback: Array = SimulatorRules.legal_moves(state, seat)
			if fallback.is_empty():
				break
			SimulatorRules.apply_move(state, seat, fallback[0])

	return {
		"winnerCamp": state["winnerCamp"],
		"winnerSeat": state["winnerSeat"],
		"turns": state["turns"],
		"modeId": state["modeId"],
		"state": state,
	}
