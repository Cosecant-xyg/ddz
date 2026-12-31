extends RefCounted
## 局外资源本地存储：管理欢乐豆、魅力等大厅资源，与牌局积分互不影响。
##
## 默认使用 user://mfl_out_of_match_resources.cfg；传入 account 时使用独立
## 存档，便于同一台机器多开测试时各账号保留自己的资源。

const CONFIG_PREFIX := "user://mfl_out_of_match_resources"
const SCHEMA_VERSION := 2
const DEFAULT_BEANS := 10000
const DEFAULT_CHARM := 1000


static func resource_path(account: String = "") -> String:
	var cleaned := account.strip_edges()
	if cleaned == "":
		return CONFIG_PREFIX + ".cfg"
	return "%s_%s.cfg" % [CONFIG_PREFIX, cleaned]


static func default_resources() -> Dictionary:
	return {"beans": DEFAULT_BEANS, "charm": DEFAULT_CHARM}


static func load_resources(path: String = CONFIG_PREFIX + ".cfg") -> Dictionary:
	var resources := default_resources()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return resources
	var version := int(config.get_value("meta", "schemaVersion", 0))
	var saved_charm := _non_negative(config.get_value(
		"resources", "charm", DEFAULT_CHARM), DEFAULT_CHARM)
	resources["beans"] = _non_negative(config.get_value(
		"resources", "beans", DEFAULT_BEANS), DEFAULT_BEANS)
	# 旧存档里魅力曾固定为 0，升级到版本 2 时一次性补发初始魅力；
	# 版本 2 之后明确保存的 0 是真实余额，必须保留。
	if version < SCHEMA_VERSION and saved_charm == 0:
		saved_charm = DEFAULT_CHARM
	resources["charm"] = saved_charm
	return resources


static func save_resources(resources: Dictionary, path: String = CONFIG_PREFIX + ".cfg") -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("meta", "schemaVersion", SCHEMA_VERSION)
	config.set_value("resources", "beans", _non_negative(
		resources.get("beans", DEFAULT_BEANS), DEFAULT_BEANS))
	config.set_value("resources", "charm", _non_negative(
		resources.get("charm", DEFAULT_CHARM), DEFAULT_CHARM))
	return config.save(path)


static func adjust_beans(delta: int, path: String = CONFIG_PREFIX + ".cfg") -> Dictionary:
	var resources := load_resources(path)
	resources["beans"] = maxi(0, int(resources["beans"]) + delta)
	save_resources(resources, path)
	return resources


static func adjust_charm(delta: int, path: String = CONFIG_PREFIX + ".cfg") -> Dictionary:
	var resources := load_resources(path)
	resources["charm"] = maxi(0, int(resources["charm"]) + delta)
	save_resources(resources, path)
	return resources


static func _non_negative(value: Variant, fallback: int) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return fallback
	return maxi(0, int(value))
