extends RefCounted
## 启动参数解析测试：验证一键开服/加入脚本传入的命令行参数能正确变成大厅提交数据。

const LaunchArgs = preload("res://scripts/core/launch_args.gd")


static func title() -> String:
	return "斗地主启动参数解析"


static func run(t) -> bool:
	_empty(t)
	_host(t)
	_join(t)
	_watch(t)
	_prefill_only(t)
	_invalid(t)
	_public_modes(t)
	_flags(t)
	_account(t)
	_server(t)
	return true


static func _args(items: Array) -> PackedStringArray:
	var result := PackedStringArray()
	for item in items:
		result.append(str(item))
	return result


static func _parse(t, items: Array) -> Dictionary:
	var args: Dictionary = LaunchArgs.parse(_args(items))
	t.eq(args.get("error", ""), "", "参数 %s 解析无错误" % str(items))
	return args


static func _empty(t) -> void:
	var args: Dictionary = LaunchArgs.parse(_args([]))
	t.eq(bool(args["auto"]), false, "没有参数时不自动进房")
	t.eq(str(args["host"]), "127.0.0.1", "默认主机为本机")
	t.eq(int(args["port"]), 27960, "默认端口为 27960")


static func _host(t) -> void:
	var args := _parse(t, ["--host"])
	t.eq(bool(args["auto"]), true, "--host 触发自动进房")
	t.eq(bool(args["host_local"]), true, "--host 标记为本机开服")
	t.eq(int(args["port"]), 27960, "--host 不带端口时用默认端口")
	var custom := _parse(t, ["--host=28123", "--room=abcd12", "--mode=six3", "--name=阿明"])
	t.eq(int(custom["port"]), 28123, "--host=端口 指定开服端口")
	t.eq(str(custom["roomCode"]), "ABCD12", "房间码统一大写")
	t.eq(str(custom["mode"]), "six3", "保留指定模式")
	t.eq(str(custom["name"]), "阿明", "保留昵称")


static func _join(t) -> void:
	var args := _parse(t, ["--join=192.168.1.7:28000", "--room=zz9"])
	t.eq(bool(args["host_local"]), false, "--join 不在本机开服")
	t.eq(str(args["host"]), "192.168.1.7", "解析出主机地址")
	t.eq(int(args["port"]), 28000, "解析出地址内的端口")
	t.eq(str(args["roomCode"]), "ZZ9", "加入时保留房间码")
	var explicit := _parse(t, ["--join=10.0.0.2", "--port=29000"])
	t.eq(int(explicit["port"]), 29000, "--port 覆盖默认端口")
	var later := _parse(t, ["--join=10.0.0.2:29000", "--port=27000"])
	t.eq(int(later["port"]), 27000, "显式 --port 优先于地址内端口")


static func _watch(t) -> void:
	var watch := _parse(t, ["--watch", "--join=10.0.0.2"])
	t.eq(bool(watch["auto"]), true, "--watch 搭配 --join 会自动进入观战流程")
	t.eq(bool(watch["watch"]), true, "--watch 标记为观战")
	t.eq(bool(watch["host_local"]), false, "--watch 不在本机开服")
	t.eq(str(watch["host"]), "10.0.0.2", "--watch 解析加入地址")
	var bad_server: Dictionary = LaunchArgs.parse(_args(["--watch", "--server"]))
	t.eq(bool(bad_server["auto"]), false, "--watch 不能和 --server 同时使用")
	t.ok(str(bad_server["error"]) != "", "--watch 与 --server 组合会报错")
	var bad_host: Dictionary = LaunchArgs.parse(_args(["--watch", "--host"]))
	t.eq(bool(bad_host["auto"]), false, "--watch 不能和 --host 同时使用")
	t.ok(str(bad_host["error"]) != "", "--watch 与 --host 组合会报错")
	var missing_join: Dictionary = LaunchArgs.parse(_args(["--watch"]))
	t.eq(bool(missing_join["auto"]), false, "--watch 单独使用时不自动进房")
	t.ok(str(missing_join["error"]) != "", "--watch 缺少 --join 时会报错")

static func _prefill_only(t) -> void:
	var args := _parse(t, ["--room=abc-123!", "--name=小明"])
	t.eq(bool(args["auto"]), false, "只给房间码不自动进房")
	t.eq(str(args["roomCode"]), "ABC123", "房间码过滤非法字符并截断")
	t.eq(str(args["name"]), "小明", "昵称可用于预填")


static func _invalid(t) -> void:
	var bad_port: Dictionary = LaunchArgs.parse(_args(["--host=99999"]))
	t.eq(bool(bad_port["auto"]), false, "非法端口不自动进房")
	t.ok(str(bad_port["error"]) != "", "非法端口给出错误说明")
	var bad_join: Dictionary = LaunchArgs.parse(_args(["--join"]))
	t.eq(bool(bad_join["auto"]), false, "--join 缺地址时报错")
	var bad_mode: Dictionary = LaunchArgs.parse(_args(["--host", "--mode=nine9"]))
	t.eq(bool(bad_mode["auto"]), false, "未知模式不自动进房")
	var unknown: Dictionary = LaunchArgs.parse(_args(["--host", "--lobby"]))
	t.eq(bool(unknown["auto"]), false, "未识别参数报错")


static func _public_modes(t) -> void:
	var Modes = preload("res://scripts/core/modes.gd")
	for mode_id in Modes.public_mode_ids():
		var args := _parse(t, ["--host", "--mode=%s" % mode_id])
		t.eq(str(args["mode"]), str(mode_id), "公开模式 %s 可从启动参数进入" % mode_id)
	for internal_mode in ["six2", "six3test"]:
		var internal: Dictionary = LaunchArgs.parse(_args(["--host", "--mode=%s" % internal_mode]))
		t.eq(bool(internal["auto"]), false, "内部模式 %s 不允许从启动参数进入" % internal_mode)


static func _flags(t) -> void:
	var test := _parse(t, ["--host", "--test"])
	t.eq(bool(test["testMode"]), true, "--test 打开测试模式")
	t.eq(str(test["mode"]), "classic3", "未指定模式时回退经典 3 人")
	var debug_on := _parse(t, ["--host", "--debug"])
	t.eq(bool(debug_on["debug"]), true, "--debug 打开调试")
	var debug_off := _parse(t, ["--host", "--debug=false"])
	t.eq(bool(debug_off["debug"]), false, "--debug=false 关闭调试")


static func _account(t) -> void:
	var plain := _parse(t, ["--host", "--account=二号"])
	t.eq(str(plain["account"]), "二号", "本机多开身份原样保留")
	var unsafe := _parse(t, ["--host", "--account=a/b:c*d"])
	t.eq(str(unsafe["account"]), "a_b_c_d", "身份中的非法文件名字符被替换")


static func _server(t) -> void:
	var plain := _parse(t, ["--server"])
	t.eq(bool(plain["server"]), true, "--server 进入专用服务器模式")
	t.eq(bool(plain["auto"]), false, "专用服务器不自动进房")
	t.eq(int(plain["port"]), 27960, "专用服务器默认端口 27960")
	var custom := _parse(t, ["--server=28123"])
	t.eq(int(custom["port"]), 28123, "--server=端口 指定监听端口")
	var assisted := _parse(t, ["--server=28123", "--compute=assisted", "--data=/var/lib/mfl.json"])
	t.eq(str(assisted["computeMode"]), "assisted", "--compute=assisted 开启志愿计算")
	t.eq(str(assisted["serverData"]), "/var/lib/mfl.json", "--data 指定服务端持久化文件")
	var server_compute_bad: Dictionary = LaunchArgs.parse(_args(["--server", "--compute=remote"]))
	t.ok(str(server_compute_bad["error"]) != "", "未知计算模式报错")
	var override := _parse(t, ["--server", "--port=30001"])
	t.eq(int(override["port"]), 30001, "--port 可覆盖服务器端口")
	var bad_port: Dictionary = LaunchArgs.parse(_args(["--server=abc"]))
	t.ok(str(bad_port["error"]) != "", "非法服务器端口报错")
	var with_join: Dictionary = LaunchArgs.parse(_args(["--server", "--join=1.2.3.4"]))
	t.ok(str(with_join["error"]) != "", "--server 不能和 --join 同时用")
	var with_host: Dictionary = LaunchArgs.parse(_args(["--server", "--host"]))
	t.ok(str(with_host["error"]) != "", "--server 不能和 --host 同时用")
	var none := _parse(t, ["--host"])
	t.eq(str(none["account"]), "", "未指定身份时留空")
	var only := _parse(t, ["--account=x"])
	t.eq(bool(only["auto"]), false, "只给身份不会自动进房")
	t.eq(str(only["account"]), "x", "只给身份时仍会切换存档文件")
	var prefill_port := _parse(t, ["--room=ABC123", "--port=28123"])
	t.eq(bool(prefill_port["auto"]), false, "只预填房间码和端口不会自动进房")
	t.eq(str(prefill_port["roomCode"]), "ABC123", "登录界面预填房间码")
	t.eq(int(prefill_port["port"]), 28123, "登录界面预填自定义端口")
