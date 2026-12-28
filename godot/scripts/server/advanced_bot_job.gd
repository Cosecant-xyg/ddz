extends RefCounted
## 利用既有出牌间隔计算战术AI。工作线程只得到只读观测和独立策略，主线程不等待搜索。
const Agent = preload("res://scripts/ai/agent.gd")
const HeuristicPolicy = preload("res://scripts/ai/heuristic_policy.gd")

var _level: String
var _round: int
var _seq: int
var _seat: int
var _player_id: String
var _task_id: int
var _action := {}
var _broker = null
var _remote_task_id := ""
var _observation: Dictionary = {}
var _policy: RefCounted = null
var _fallback_started := false


func start(room, player: Dictionary, broker = null) -> void:
	_level = player.get("aiLevel", "advanced")
	_round = room.round
	_seq = room.lastActionSeq
	_seat = player.seat
	_player_id = player.id
	var deadline := Time.get_ticks_msec() + 1100
	var obs := Agent.advanced_observation(room, _seat)
	obs["searchDeadlineMs"] = deadline
	_observation = obs
	var base = Agent.get_policy(obs.modeId)
	var policy := HeuristicPolicy.new(base.weights, base.value_model, {
		"pimc": false, "endgameValueModel": base.endgame_value_models,
	})
	_policy = policy
	_broker = broker
	if _level == "advanced" and broker != null and int(broker.mode) == 1:
		var task: Dictionary = broker.submit("advanced_ai", obs, Time.get_ticks_msec() + 1100, "builtin-advanced")
		_remote_task_id = str(task.get("taskId", ""))
		_task_id = -1
		return
	_start_local()


func _start_local() -> void:
	if _task_id > 0:
		return
	_task_id = WorkerThreadPool.add_task(_think.bind(_observation, _policy), false, "MFL advanced AI")


func _think(obs: Dictionary, policy: RefCounted) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = hash([obs.seat, obs.playedCounts, obs.hand.size()])
	var strategy := Agent.make_advanced_policy(_level, policy, true)
	var action: Dictionary = strategy.choose_action(obs, random.randf)
	# 传递自身引用，即使牌局已关闭也能在主线程回收完成的任务。
	_publish.call_deferred(self, action)


static func _publish(job, action: Dictionary) -> void:
	WorkerThreadPool.wait_for_task_completion(job._task_id)
	job._action = action


func result(room, player: Dictionary) -> Dictionary:
	if room.phase != "playing" or room.round != _round or room.lastActionSeq != _seq \
			or room.turnSeat != _seat or player.id != _player_id or player.seat != _seat:
		return {}
	if _remote_task_id != "" and _broker != null:
		var task: Dictionary = _broker.get_task(_remote_task_id)
		if str(task.get("status", "")) == "completed":
			var result: Dictionary = task.get("result", {})
			var remote_action: Dictionary = result.get("action", {})
			if not remote_action.is_empty():
				return remote_action
			if not _fallback_started:
				_fallback_started = true
				_start_local()
			return {}
	return _action
