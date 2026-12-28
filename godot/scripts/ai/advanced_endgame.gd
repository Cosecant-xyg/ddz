extends RefCounted
## 以战术风险和剩余手数筛选候选，共享同一批未知牌样本，比较各阵营胜负。
const Pimc = preload("res://scripts/ai/pimc.gd")
const HeuristicPolicy = preload("res://scripts/ai/heuristic_policy.gd")


static func choose(obs: Dictionary, ranked: Array, allow_pass: bool, base, search_limit: int,
		table_limit: int) -> Dictionary:
	var six: bool = obs.playerCount == 6
	if obs.playerCount not in [3, 6] or obs.hand.size() > search_limit:
		return {}
	if six:
		# 局面仍大时限制推演成本，过早出到短手的玩家走快速战术评分。
		var total := 0
		for player in obs.players:
			total += int(player.count)
		if total > table_limit:
			return {}
	if ranked.size() < 2 and not allow_pass:
		return {}
	var candidates := []
	for item in ranked:
		if item.score > ranked[0].score + 110.0 and ranked[0].score >= 0:
			break
		candidates.append(item.move)
		if candidates.size() >= (3 if six else 4):
			break
	var rollout = HeuristicPolicy.new(base.weights, base.value_model, { "pimc": false })
	var result = Pimc.choose_endgame_action({
		"observation": obs,
		"candidates": candidates,
		"passAllowed": allow_pass,
		"rolloutPolicy": rollout,
		"worlds": 6 if six else 10,
		"pinned": obs.get("knownHands", {}),
		"deadline": obs.get("searchDeadlineMs", 0),
	})
	return result if result != null else {}
