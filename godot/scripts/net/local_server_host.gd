extends RefCounted
const EnetServer = preload("res://scripts/net/enet_server.gd")
## 本机服务器宿主：封装 EnetServer 节点的创建、替换、启动和失败清理。
##
## 它不负责连接 UI，也不保存大厅状态；调用方仍持有 server 字段做停止操作。


static func replace(parent: Node, current: Node, port: int) -> Dictionary:
	stop(current)
	var server: Node = EnetServer.new()
	parent.add_child(server)
	var error: Error = server.start(port)
	if error != OK:
		server.queue_free()
		return { "server": null, "error": error }
	return { "server": server, "error": OK }


static func stop(server: Node) -> void:
	if server == null:
		return
	server.stop()
	server.queue_free()