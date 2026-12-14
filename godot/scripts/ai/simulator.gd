extends RefCounted
## 自对弈兼容门面：保留原公开 API，具体职责拆分到发牌、规则和运行器模块。

const SimulatorRng = preload("res://scripts/ai/simulator_rng.gd")
const SimulatorDealer = preload("res://scripts/ai/simulator_dealer.gd")
const SimulatorRules = preload("res://scripts/ai/simulator_rules.gd")
const SimulatorRunner = preload("res://scripts/ai/simulator_runner.gd")

const PLAYER_COUNT := 6
const FARMER_HAND := 25
const LANDLORD_GROUP_SIZE := 6
const LANDLORD_GROUP_COUNT := 2


static func make_rng(seed_value: int) -> Callable:
	return SimulatorRng.make_rng(seed_value)


static func shuffle(cards: Array, rng: Callable) -> Array:
	return SimulatorRng.shuffle(cards, rng)


static func next_unfinished(state: Dictionary, from_seat: int):
	return SimulatorRules.next_unfinished(state, from_seat)


static func active_count(state: Dictionary) -> int:
	return SimulatorRules.active_count(state)


static func is_teammate(state: Dictionary, first_seat, second_seat) -> bool:
	return SimulatorRules.is_teammate(state, first_seat, second_seat)


static func group_sizes_for(mode: Dictionary) -> Array:
	return SimulatorDealer.group_sizes_for(mode)


static func choose_groups(
	state: Dictionary,
	groups: Array,
	landlord_seats: Array,
	entitlements: Array,
	visible: bool = true
) -> Dictionary:
	return SimulatorDealer.choose_groups(state, groups, landlord_seats, entitlements, visible)


static func deal_mode(seed_value: int, mode_id: String = "six3") -> Dictionary:
	return SimulatorDealer.deal_mode(seed_value, mode_id)


static func deal_standard(seed_value: int, mode_id: String = "six3") -> Dictionary:
	return SimulatorDealer.deal_standard(seed_value, mode_id)


static func observe(state: Dictionary, seat: int) -> Dictionary:
	return SimulatorRules.observe(state, seat)


static func legal_moves(state: Dictionary, seat: int) -> Array:
	return SimulatorRules.legal_moves(state, seat)


static func finish_player(state: Dictionary, seat: int) -> void:
	SimulatorRules.finish_player(state, seat)


static func apply_move(state: Dictionary, seat: int, move: Dictionary) -> bool:
	return SimulatorRules.apply_move(state, seat, move)


static func apply_pass(state: Dictionary, seat: int) -> bool:
	return SimulatorRules.apply_pass(state, seat)


static func play_game(options: Dictionary = {}) -> Dictionary:
	return SimulatorRunner.play_game(options)
