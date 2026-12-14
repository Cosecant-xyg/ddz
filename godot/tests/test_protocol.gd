extends RefCounted
## 传输层编解码测试：Godot 原生二进制往返、异常包不崩溃。

const Protocol = preload("res://scripts/net/protocol.gd")


static func title() -> String:
	return "斗地主传输层编解码"


static func run(t) -> bool:
	_roundtrip(t)
	_invalid(t)
	return true


static func _roundtrip(t) -> void:
	var message := {
		"t": "state",
		"seq": 7,
		"patch": {
			"players": [
				{ "seat": 0, "name": "甲", "score": 100 },
				{ "seat": 1, "empty": true },
			],
			"settlement": null,
			"turnRemainingMs": 15000,
			"currentCombo": { "type": "single", "mainRank": 14, "label": "单张 2" },
		},
		"full": false,
	}
	var decoded: Dictionary = Protocol.decode(Protocol.encode(message))
	t.eq(decoded, message, "字典经二进制往返后内容一致")
	t.eq(str(decoded.get("patch", {}).get("players", [])[0].get("name", "")), "甲", "中文昵称往返正确")
	t.eq(typeof(decoded.get("patch", {}).get("turnRemainingMs", "")), TYPE_INT, "整数类型往返保持")
	t.eq(decoded.get("patch", {}).get("settlement", 0), null, "null 值往返保持")
	var bytes := Protocol.encode(message)
	t.ok(not bytes.is_empty(), "编码结果非空（%d 字节）" % bytes.size())


static func _invalid(t) -> void:
	t.eq(Protocol.decode(PackedByteArray()), {}, "空包解码为空字典")
	t.eq(Protocol.decode(PackedByteArray([0, 1, 2, 3])), {}, "损坏的包解码为空字典")
