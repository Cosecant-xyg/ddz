extends RefCounted
## 利用既有出牌间隔计算战术AI。工作线程只得到只读观测和独立策略，主线程不等待搜索。
const Agent = preload("res://scripts/ai/agent.gd")
const AdvancedPolicy = preload("res://scripts/ai/advanced_policy.gd")
const HeuristicPolicy = preload("res://scripts/ai/heuristic_policy.gd")

var _round: int
var _seq: int
var _seat: int
var _player_id: String
var _task_id: int
var _action := {}


func start(room, player: Dictionary) -> void:
	_round = room.round
	_seq = room.lastActionSeq
	_seat = player.seat
	_player_id = player.id
	var deadline := Time.get_ticks_msec() + 1100
	var obs := Agent.advanced_observation(room, _seat)
	obs["searchDeadlineMs"] = deadline
	var base = Agent.get_policy(obs.modeId)
	var policy := HeuristicPolicy.new(base.weights, base.value_model, {
		"pimc": false, "endgameValueModel": base.endgame_value_models,
	})
	_task_id = WorkerThreadPool.add_task(_think.bind(obs, policy), false, "MFL advanced AI")


func _think(obs: Dictionary, policy: RefCounted) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = hash([obs.seat, obs.playedCounts, obs.hand.size()])
	var action := AdvancedPolicy.new(policy).choose_action(obs, random.randf)
	# 传递自身引用，即使牌局已关闭也能在主线程回收完成的任务。
	_publish.call_deferred(self, action)


static func _publish(job, action: Dictionary) -> void:
	WorkerThreadPool.wait_for_task_completion(job._task_id)
	job._action = action


func result(room, player: Dictionary) -> Dictionary:
	if room.phase != "playing" or room.round != _round or room.lastActionSeq != _seq \
			or room.turnSeat != _seat or player.id != _player_id or player.seat != _seat:
		return {}
	return _action
