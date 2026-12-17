extends RefCounted
## 中央牌桌回合倒计时控制器：拥有本地/服务端 deadline，视图渲染委托 TableCountdownView。
## 不改变 TableCountdownView 的静态 API，手牌区仍可独立复用预览倒计时。

const TableCountdownView = preload("res://scripts/ui/table_countdown_view.gd")

const TURN_TIMEOUT_MS := 30000

var client_deadline := 0
var server_deadline := 0
var _state: Dictionary = {}


func sync_turn(
	state: Dictionary,
	panel: PanelContainer,
	prompt: Label,
	seconds_label: Label,
	bar: ProgressBar,
	seat_name: Callable
) -> void:
	_state = state
	var phase_timeout := int(state.get("phaseTimeoutMs", 0))
	var result := TableCountdownView.sync_turn(
		panel,
		prompt,
		seconds_label,
		bar,
		phase_timeout if phase_timeout > 0 else TURN_TIMEOUT_MS,
		state,
		seat_name,
		client_deadline,
		server_deadline
	)
	client_deadline = int(result["clientDeadline"])
	server_deadline = int(result["serverDeadline"])


func update_turn(
	state: Dictionary,
	prompt: Label,
	seconds_label: Label,
	bar: ProgressBar,
	seat_name: Callable
) -> void:
	if state.is_empty():
		return
	_state = state
	var phase_timeout := int(state.get("phaseTimeoutMs", 0))
	TableCountdownView.update_turn(
		prompt,
		seconds_label,
		bar,
		phase_timeout if phase_timeout > 0 else TURN_TIMEOUT_MS,
		state,
		seat_name,
		client_deadline
	)


static func seat_name_from_state(room_state: Dictionary, seat: int) -> String:
	for player in room_state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		if int(player.get("seat", -1)) == seat:
			return str(player.get("name", "座位 %d" % (seat + 1)))
	return "座位 %d" % (seat + 1)
