extends RefCounted
## 大额积分在牌桌中缩写，悬停详情和文本导出保留原有的十进制格式。

const SCIENTIFIC_THRESHOLD := 1_000_000.0


static func format_score(value) -> String:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return "0"
	var number := float(value)
	if not is_finite(number):
		return "—"
	var magnitude := absf(number)
	if magnitude < SCIENTIFIC_THRESHOLD:
		return format_full_score(value)
	var exponent := floori(log(magnitude) / log(10.0))
	var mantissa := roundf(magnitude / pow(10.0, exponent) * 10.0) / 10.0
	if mantissa >= 10.0:
		mantissa = 1.0
		exponent += 1
	return "%s%sE%d" % ["-" if number < 0.0 else "", format_full_score(mantissa), exponent]


static func format_full_score(value) -> String:
	if typeof(value) == TYPE_INT:
		return str(value)
	if typeof(value) != TYPE_FLOAT:
		return "0"
	var number := float(value)
	if not is_finite(number):
		return "—"
	if absf(number - roundf(number)) < 0.0001:
		return "%.0f" % number
	return "%.1f" % number
