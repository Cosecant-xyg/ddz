extends RefCounted
## 可选志愿计算节点调度器。服务器始终可以回退到本地计算。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")

enum Mode { SERVER_ONLY, ASSISTED }

var mode := Mode.SERVER_ONLY
var nodes: Dictionary = {}
var tasks: Dictionary = {}


func set_mode(value: int) -> void:
	mode = Mode.ASSISTED if value == Mode.ASSISTED else Mode.SERVER_ONLY


func register_node(node_id: String, capabilities: Dictionary = {}) -> Dictionary:
	if node_id.strip_edges().is_empty():
		return {"ok": false, "error": "缺少计算节点 ID。"}
	var node := {
		"nodeId": node_id,
		"capabilities": capabilities.duplicate(true),
		"registeredAt": Time.get_unix_time_from_system(),
		"lastSeenAt": Time.get_unix_time_from_system(),
		"busy": false,
	}
	nodes[node_id] = node
	return {"ok": true, "node": node.duplicate(true)}


func unregister_node(node_id: String) -> void:
	nodes.erase(node_id)


func get_task(task_id: String) -> Dictionary:
	return tasks.get(task_id, {})


func submit(task_type: String, observation: Dictionary, deadline_ms: int, model_hash: String = "") -> Dictionary:
	var task := {
		"taskId": HouseCrypto.random_id("compute"),
		"type": task_type,
		"observation": observation.duplicate(true),
		"stateHash": HouseCrypto.canonical_digest(observation),
		"modelHash": model_hash,
		"deadlineMs": deadline_ms,
		"status": "queued",
		"createdAt": Time.get_unix_time_from_system(),
		"nodeId": "",
	}
	tasks[task.taskId] = task
	return task.duplicate(true)


func claim(node_id: String, now_ms: int = -1) -> Dictionary:
	var now: int = int(Time.get_unix_time_from_system() * 1000) if now_ms < 0 else now_ms
	for task_id in tasks:
		var task: Dictionary = tasks[task_id]
		if str(task.get("status", "")) != "queued":
			continue
		if int(task.get("deadlineMs", 0)) > 0 and int(task.get("deadlineMs", 0)) <= now:
			task["status"] = "expired"
			continue
		task["status"] = "leased"
		task["nodeId"] = node_id
		task["leaseUntilMs"] = now + 15000
		if nodes.has(node_id):
			nodes[node_id]["busy"] = true
		return task.duplicate(true)
	return {}


func complete(task_id: String, node_id: String, result: Dictionary) -> Dictionary:
	var task: Dictionary = tasks.get(task_id, {})
	if task.is_empty() or str(task.get("nodeId", "")) != node_id or str(task.get("status", "")) != "leased":
		return {"ok": false, "error": "计算任务租约无效。"}
	if str(result.get("stateHash", task.get("stateHash", ""))) != str(task.get("stateHash", "")):
		return {"ok": false, "error": "计算结果状态哈希不匹配。"}
	task["status"] = "completed"
	task["result"] = result.duplicate(true)
	task["completedAt"] = Time.get_unix_time_from_system()
	if nodes.has(node_id):
		nodes[node_id]["busy"] = false
	return {"ok": true, "task": task.duplicate(true)}


func cancel_expired(now_ms: int = -1) -> int:
	var now: int = int(Time.get_unix_time_from_system() * 1000) if now_ms < 0 else now_ms
	var count := 0
	for task_id in tasks:
		var task: Dictionary = tasks[task_id]
		if str(task.get("status", "")) == "leased" and int(task.get("leaseUntilMs", 0)) <= now:
			task["status"] = "queued"
			task["nodeId"] = ""
			count += 1
	return count
