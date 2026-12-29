extends SceneTree
## V4 Sharp 对 V4 的六人双地主对照，并记录 V4 Sharp 的可疑操作。

const Agent = preload("res://scripts/ai/agent.gd")
const Heuristic = preload("res://scripts/ai/heuristic_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")
const Combo = preload("res://scripts/core/combo.gd")

var invalid := false
var audit_role := ""
var stats := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var first := int(args[0]) if args.size() >= 1 else 9100001
	var count := int(args[1]) if args.size() >= 2 else 1000
	if first < 1 or count < 1:
		printerr("请传入正整数起始种子和牌组数")
		quit(1)
		return
	_reset_stats()
	var original = Agent.get_policy("six3")
	var base := Heuristic.new(original.weights, original.value_model, {
		"pimc": false,
		"endgameValueModel": original.endgame_value_models,
	})
	var v4 := Agent.make_advanced_policy("fourth", base, true)
	var sharp := Agent.make_advanced_policy("fourthSharp", base, true)
	var args_variant := str(args[2]) if args.size() >= 3 else "sharp"
	if args_variant == "mirror":
		sharp = v4
	elif args_variant == "lead":
		sharp = Agent.make_advanced_policy("fourthSharpLead", base, true)
	elif args_variant == "team":
		sharp = Agent.make_advanced_policy("fourthTeamFollow", base, true)
	elif args_variant in ["team_mid", "team_last"]:
		sharp = Agent.make_advanced_policy("fourthTeamFollow", base, true)
		sharp.team_mode = "middle" if args_variant == "team_mid" else "last"
	var wins := {"landlord": 0, "farmer": 0}
	var paired := [0, 0, 0]
	var completed := 0
	for deal in range(first, first + count):
		var pair_wins := 0
		for camp in ["landlord", "farmer"]:
			invalid = false
			audit_role = camp
			var result := Simulator.play_game({
				"seed": deal,
				"modeId": "six3",
				"policyFor": func(state, seat): return sharp if state.roles[seat] == camp else v4,
				"onDecision": _audit_decision,
			})
			if invalid or result.winnerCamp == null:
				printerr("失败种子 ", deal, " 阵营 ", camp)
				quit(1)
				return
			if result.winnerCamp == camp:
				wins[camp] += 1
				pair_wins += 1
			stats.games += 1
		paired[pair_wins] += 1
		completed += 1
		if completed % 100 == 0:
			print("已完成 %d/%d 局，当前种子 %d" % [completed, count * 2, deal])
	print("SEEDS,%d,%d" % [first, first + count - 1])
	print("WINS,landlord,%d,farmer,%d,total,%d/%d" % [wins.landlord, wins.farmer, wins.landlord + wins.farmer, count * 2])
	print("PAIRED,double_loss,%d,split,%d,double_win,%d" % [paired[0], paired[1], paired[2]])
	print("AUDIT,games,%d,invalid,%d" % [stats.games, stats.invalid])
	print("AUDIT,last_farmer_low_lead,%d,opponent_can_beat,%d" % [stats.last_farmer_low_lead, stats.last_farmer_low_lead_beatable])
	print("AUDIT,attachment_n4_plus,%d,attachment_n4_plus_nonfinish,%d" % [stats.attachments, stats.attachments_nonfinish])
	print("AUDIT,broken_bomb,%d,pass_with_ordinary_reply,%d" % [stats.broken_bomb, stats.pass_with_ordinary_reply])
	print("AUDIT,team_pass_opportunity,%d,team_pass,%d,team_play_against,%d" % [stats.team_pass_opportunity, stats.team_pass, stats.team_play_against])
	print("AUDIT,team_low_single_opportunity,%d,team_low_single_pass,%d,team_low_single_play,%d,team_low_card_play,%d" % [stats.team_low_single_opportunity, stats.team_low_single_pass, stats.team_low_single_play, stats.team_low_card_play])
	print("AUDIT,bombs,%d,bomb_with_ordinary_reply,%d,bomb_on_teammate,%d,bomb_lead,%d" % [stats.bombs, stats.bomb_with_ordinary_reply, stats.bomb_on_teammate, stats.bomb_lead])
	print("SAMPLES,last_farmer_low_lead,%s" % JSON.stringify(stats.samples_low))
	print("SAMPLES,attachments,%s" % JSON.stringify(stats.samples_attachment))
	print("SAMPLES,broken_bomb,%s" % JSON.stringify(stats.samples_bomb))
	print("SAMPLES,pass_with_ordinary_reply,%s" % JSON.stringify(stats.samples_pass))
	print("SAMPLES,team_play_against,%s" % JSON.stringify(stats.samples_team))
	print("SAMPLES,team_low_single,%s" % JSON.stringify(stats.samples_team_low))
	print("SAMPLES,team_low_card_play,%s" % JSON.stringify(stats.samples_team_low_card))
	quit(0)


func _reset_stats() -> void:
	stats = {
		"games": 0,
		"invalid": 0,
		"last_farmer_low_lead": 0,
		"last_farmer_low_lead_beatable": 0,
		"attachments": 0,
		"attachments_nonfinish": 0,
		"broken_bomb": 0,
		"pass_with_ordinary_reply": 0,
		"team_pass_opportunity": 0,
		"team_pass": 0,
		"team_play_against": 0,
		"team_low_single_opportunity": 0,
		"team_low_single_pass": 0,
		"team_low_single_play": 0,
		"team_low_card_play": 0,
		"bombs": 0,
		"bomb_with_ordinary_reply": 0,
		"bomb_on_teammate": 0,
		"bomb_lead": 0,
		"samples_low": [],
		"samples_attachment": [],
		"samples_bomb": [],
		"samples_pass": [],
		"samples_team": [],
		"samples_team_low": [],
		"samples_team_low_card": [],
	}


func _audit_decision(entry: Dictionary) -> void:
	var state: Dictionary = entry.state
	var seat := int(entry.seat)
	var obs: Dictionary = entry.observation
	var action: Dictionary = entry.action
	obs["seed"] = state.get("seed", -1)
	if state.roles[seat] != audit_role:
		return
	if action.action == "play":
		if not obs.legalMoves.has(action.move):
			invalid = true
			stats.invalid += 1
		_audit_play(state, obs, action, seat)
		return
	if action.action != "pass" or obs.currentCombo == null:
		invalid = true
		stats.invalid += 1
		return
	_audit_pass(state, obs, seat)


func _audit_play(state: Dictionary, obs: Dictionary, action: Dictionary, seat: int) -> void:
	var move: Dictionary = action.move
	var combo: Dictionary = move.combo
	var current_empty: bool = obs.currentCombo == null or obs.currentCombo.is_empty()
	var is_whole: bool = move.cards.size() >= obs.hand.size()
	if obs.role == "farmer" and current_empty and not is_whole and combo.type == "single" \
			and int(combo.mainRank) <= 10 and _unfinished_farmers(obs) <= 1:
		stats.last_farmer_low_lead += 1
		var next = Simulator.next_unfinished(state, seat)
		if next != null and state.roles[next] == "landlord" and _can_beat_from_hand(state.hands[next], combo):
			stats.last_farmer_low_lead_beatable += 1
			_add_sample("samples_low", _snapshot(obs, action, "next landlord can beat"))
	if combo.type == "attachment" and int(combo.get("n", 0)) >= 4:
		stats.attachments += 1
		if not is_whole:
			stats.attachments_nonfinish += 1
			_add_sample("samples_attachment", _snapshot(obs, action, "attachment n>=4"))
	if _breaks_four_of_kind(obs.hand, move.cards, combo):
		stats.broken_bomb += 1
		_add_sample("samples_bomb", _snapshot(obs, action, "breaks four of a kind"))
	if combo.type in ["bomb", "kingBomb"]:
		stats.bombs += 1
		if current_empty:
			stats.bomb_lead += 1
		elif obs.players[obs.lastPlaySeat].role == obs.role:
			stats.bomb_on_teammate += 1
		if obs.legalMoves.any(func(candidate): return candidate.combo.type not in ["bomb", "kingBomb"]):
			stats.bomb_with_ordinary_reply += 1
			_add_sample("samples_bomb", _snapshot(obs, action, "bomb while ordinary reply exists"))
	if not current_empty and obs.players[obs.lastPlaySeat].role == obs.role:
		stats.team_pass_opportunity += 1
		stats.team_play_against += 1
		_add_sample("samples_team", _snapshot(obs, action, "played against teammate"))
		if obs.role == "farmer" and obs.currentCombo.type == "single" and int(obs.currentCombo.mainRank) <= 10:
			stats.team_low_single_opportunity += 1
			stats.team_low_single_play += 1
			if combo.type == "single" and int(combo.mainRank) <= 10:
				stats.team_low_card_play += 1
				_add_sample("samples_team_low_card", _snapshot(obs, action, "played low card against teammate low single"))
			_add_sample("samples_team_low", _snapshot(obs, action, "played against teammate low single"))


func _audit_pass(state: Dictionary, obs: Dictionary, seat: int) -> void:
	var owner = obs.players[obs.lastPlaySeat] if obs.lastPlaySeat != null else null
	if owner == null or obs.legalMoves.is_empty():
		return
	if owner.role == obs.role:
		stats.team_pass_opportunity += 1
		stats.team_pass += 1
		if obs.role == "farmer" and obs.currentCombo.type == "single" and int(obs.currentCombo.mainRank) <= 10:
			stats.team_low_single_opportunity += 1
			stats.team_low_single_pass += 1
			_add_sample("samples_team_low", _snapshot(obs, {"action": "pass"}, "passed teammate low single"))
		return
	var ordinary := false
	for move in obs.legalMoves:
		if move.combo.type not in ["bomb", "kingBomb"]:
			ordinary = true
			break
	if ordinary:
		stats.pass_with_ordinary_reply += 1
		_add_sample("samples_pass", _snapshot(obs, {"action": "pass"}, "pass with ordinary reply"))


func _unfinished_farmers(obs: Dictionary) -> int:
	var result := 0
	for player in obs.players:
		if player.role == "farmer" and not player.finished and int(player.count) > 0:
			result += 1
	return result


func _can_beat_from_hand(hand: Array, combo: Dictionary) -> bool:
	for move in Movegen.generate_moves(hand):
		if Combo.can_beat(move.combo, combo):
			return true
	return false


func _breaks_four_of_kind(hand: Array, played: Array, combo: Dictionary) -> bool:
	if combo.type in ["bomb", "kingBomb"]:
		return false
	var before := {}
	var used := {}
	for card in hand:
		before[card.rank] = int(before.get(card.rank, 0)) + 1
	for card in played:
		used[card.rank] = int(used.get(card.rank, 0)) + 1
	for rank in used:
		if int(before.get(rank, 0)) >= 4 and int(used[rank]) > 0 and int(used[rank]) < 4:
			return true
	return false


func _snapshot(obs: Dictionary, action: Dictionary, reason: String) -> Dictionary:
	var combo = action.move.combo if action.action == "play" else obs.currentCombo
	var ordinary_replies := 0
	for candidate in obs.legalMoves:
		if candidate.combo.type not in ["bomb", "kingBomb"]:
			ordinary_replies += 1
	return {
		"seed": obs.get("seed", -1),
		"seat": obs.seat,
		"role": obs.role,
		"hand": obs.hand.size(),
		"current": obs.currentCombo.type if obs.currentCombo != null and not obs.currentCombo.is_empty() else "lead",
		"action": action.action,
		"combo": combo.type if combo != null else "none",
		"mainRank": combo.get("mainRank") if combo != null else null,
		"bombKind": combo.get("bombKind") if combo != null else null,
		"cards": action.move.cards.size() if action.action == "play" else 0,
		"ordinaryReplies": ordinary_replies,
		"ownerRole": obs.players[obs.lastPlaySeat].role if obs.lastPlaySeat != null else "none",
		"passCount": obs.passCount,
		"handRanks": obs.hand.map(func(card): return card.rank),
		"moveRanks": action.move.cards.map(func(card): return card.rank) if action.action == "play" else [],
		"legalTypes": obs.legalMoves.map(func(move): return move.combo.type),
		"reason": reason,
	}


func _add_sample(name: String, value: Dictionary) -> void:
	var samples: Array = stats[name]
	if samples.size() < 12:
		samples.append(value)
