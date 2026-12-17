extends RefCounted
## 牌桌数值格式：统一处理整数与一位小数展示，供规则、计分榜和导出复用。


static func format_score(value) -> String:
	var number := float(value) if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT else 0.0
	if absf(number - roundf(number)) < 0.0001:
		return str(int(roundf(number)))
	return "%.1f" % number