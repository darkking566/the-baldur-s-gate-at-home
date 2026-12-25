class_name Tile
extends Button
## 技能格：圖示、消耗標記、快捷鍵、數量。

var skill := {}
var hotkey := ""
var count := -1
var chosen := false
var cool := 0 # 還要冷卻幾回合
var holes := 0 # 插槽數，0 就不畫


static func make(s: Dictionary, px := 58.0) -> Tile:
	var t := Tile.new()
	t.skill = s
	t.custom_minimum_size = Vector2(px, px)
	t.focus_mode = Control.FOCUS_NONE
	t.set_meta("label", s.name)
	for k in ["normal", "hover", "pressed", "disabled"]:
		t.add_theme_stylebox_override(k, StyleBoxEmpty.new())
	t.mouse_entered.connect(func():
		t.queue_redraw()
		if not t.disabled:
			Sound.play("hover", -8.0))
	t.mouse_exited.connect(t.queue_redraw)
	return t


func _draw() -> void:
	var c: Color = Data.ELEMS[skill.get("elem", "phys")].color
	var r := Rect2(Vector2.ZERO, size)
	var hot := is_hovered() and not disabled
	var edge := Look.GOLD if hot or chosen else Color(0.45, 0.37, 0.25)
	draw_style_box(Look.box(c.darkened(0.78) if not chosen else c.darkened(0.55), 0, edge, 7, 3 if chosen else 2), r)
	draw_style_box(Look.box(Color(c.r, c.g, c.b, 0.10 if not hot else 0.2), 0, Color.TRANSPARENT, 5), Rect2(4, 4, size.x - 8, size.y * 0.5))
	var pad := size.x * 0.2
	var tint := Color(0.42, 0.4, 0.4) if disabled else c.lightened(0.35 if not hot else 0.6)
	draw_texture_rect(Look.icon(skill.icon), Rect2(pad + 1.5, pad * 0.8 + 2, size.x - pad * 2, size.y - pad * 2), false, Color(0, 0, 0, 0.6))
	draw_texture_rect(Look.icon(skill.icon), Rect2(pad, pad * 0.8, size.x - pad * 2, size.y - pad * 2), false, tint)
	# 消耗：圓點是動作，三角是附贈動作，藍菱形是能量
	var x := 7.0
	var y := size.y - 8.0
	var dim := 0.45 if disabled else 1.0
	match skill.get("cost", ""):
		"a": draw_circle(Vector2(x + 2, y), 4.2, Color(0.45, 0.95, 0.5) * dim)
		"b": draw_colored_polygon([Vector2(x - 3, y + 4), Vector2(x + 7, y + 4), Vector2(x + 2, y - 5)], Color(1.0, 0.65, 0.25) * dim)
	for i in skill.get("sp", 0):
		var m := Vector2(size.x - 8 - i * 9, y)
		draw_colored_polygon([m + Vector2(0, -5), m + Vector2(4, 0), m + Vector2(0, 5), m + Vector2(-4, 0)], Color(0.5, 0.78, 1.0) * dim)
	if skill.has("mastery"): # 右上角金色小星：已精通
		var at := Vector2(size.x - 10, 10)
		var star := PackedVector2Array()
		for i in 10:
			star.append(at + Vector2.UP.rotated(TAU * i / 10) * (6.5 if i % 2 == 0 else 2.9))
		draw_circle(at, 8.5, Color(0, 0, 0, 0.6))
		draw_colored_polygon(star, Look.GOLD * Color(dim, dim, dim, 1.0))
	var f := get_theme_default_font()
	var set_in: Array = skill.get("g", {}).keys()
	for i in maxi(holes, set_in.size()): # 右側由上往下：裝了什麼寶石
		var m := Vector2(size.x - 7, 25 + i * 10)
		draw_circle(m, 4.4, Color(0, 0, 0, 0.75))
		if i < set_in.size():
			draw_circle(m, 3.3, Gems.KINDS[Gems.GEMS[set_in[i]].kind].color * Color(dim, dim, dim, 1.0))
		else:
			draw_arc(m, 3.0, 0, TAU, 12, Color(0.6, 0.55, 0.45), 1.0)
	if cool > 0:
		var w := f.get_string_size(str(cool), HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		draw_string_outline(f, Vector2((size.x - w) / 2, size.y / 2 + 10), str(cool), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, 8, Color(0, 0, 0, 0.9))
		draw_string(f, Vector2((size.x - w) / 2, size.y / 2 + 10), str(cool), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color("9fd0ff"))
	if hotkey:
		draw_string_outline(f, Vector2(6, 16), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.8))
		draw_string(f, Vector2(6, 16), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.8, 0.7) * dim)
	if count >= 0:
		var w := f.get_string_size(str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		draw_string_outline(f, Vector2(size.x - w - 6, 18), str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color(0, 0, 0, 0.9))
		draw_string(f, Vector2(size.x - w - 6, 18), str(count), HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
