extends SyntaxHighlighter
## 给 JSON 对象属性着色，同时保留其余文本的默认颜色。

var _token := RegEx.create_from_string(r'"(?:[^"\\]|\\.)*"\s*(:)?')


func _get_line_syntax_highlighting(line: int) -> Dictionary:
	var editor := get_text_edit()
	var colors := {}
	for matched in _token.search_all(editor.get_line(line)):
		if matched.get_string(1) == ":":
			colors[matched.get_start()] = {"color": Color("#9bd9ff")}
			colors[matched.get_end(1)] = {"color": editor.get_theme_color("font_color")}
	return colors
