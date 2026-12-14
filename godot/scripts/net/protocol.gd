extends RefCounted
## 传输层报文编解码：Godot 原生 Variant 二进制（var_to_bytes）。
## 收发两端都是同版本 Godot，二进制比 JSON 更快更小；不允许反序列化对象。

static func encode(message: Dictionary) -> PackedByteArray:
	return var_to_bytes(message)


static func decode(packet: PackedByteArray) -> Dictionary:
	if packet.is_empty():
		return {}
	var parsed = bytes_to_var(packet)
	if parsed == null or not (parsed is Dictionary):
		return {}
	return parsed
