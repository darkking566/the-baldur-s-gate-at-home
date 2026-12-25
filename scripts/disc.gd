class_name Disc
extends Control
## 天賦圓盤：四條支線從中間發散出去，點過的發亮，可以點的呼吸。滑過顯示說明，點一下選取，連點兩下直接點上。

signal picked(id: String, twice: bool)
signal looked(id: String)

const TINT := {"small": Color("8fb7d8"), "mid": Color("ffd873"), "big": Color("ff9a5a")}
const BIG := {"core": 34.0, "small": 14.0, "mid": 23.0, "big": 33.0}

var hero: Unit
var points := 0
var at := "" # 目前選取
var _hover := ""


static func make(u: Unit, left: int, on: String, px: float) -> Disc:
	var d := Disc.new()
	d.hero = u
	d.points = left
	d.at = on
	d.custom_minimum_size = Vector2(px, px)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d.mouse_exited.connect(func():
		d._hover = ""
		d.looked.emit(d.at))
	return d


func _process(_dt: float) -> void:
	queue_redraw()


func spot(n: Dictionary) -> Vector2:
	return size / 2 + n.at * (minf(size.x, size.y) / 2 - 42)


func _near(p: Vector2) -> String:
	var all := Talents.disc(hero.cls)
	for id in all:
		if id != "core" and spot(all[id]).distance_to(p) <= BIG[all[id].size] + 5:
			return id
	return ""


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var id := _near(e.position)
		if id != _hover:
			_hover = id
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if id else Control.CURSOR_ARROW
			looked.emit(id if id else at)
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		var id := _near(e.position)
		if id:
			at = id
			picked.emit(id, e.double_click)


func _draw() -> void:
	var all := Talents.disc(hero.cls)
	var paths: Dictionary = Data.CLASSES[hero.cls].paths
	var got := Talents.spread(hero)
	var mid := size / 2
	var far := minf(size.x, size.y) / 2 - 42
	var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	draw_circle(mid, far + 40, Color(0.05, 0.04, 0.07, 0.9), true, -1, true)
	for k in [[1.0, 0.22], [0.64, 0.3], [0.35, 0.2]]:
		draw_circle(mid, far * k[0], Color(Look.GOLD, k[1]), false, 1.0, true)
	draw_circle(mid, far + 40, Look.GOLD.darkened(0.3), false, 2.0, true)
	var has := func(id: String) -> bool: return id == "core" or hero.talents.has(id)
	for id in all:
		for to in all[id].links:
			if id < to:
				var lit: bool = has.call(id) and has.call(to)
				var half: bool = has.call(id) or has.call(to)
				draw_line(spot(all[id]), spot(all[to]), Look.GOLD if lit else Color(0.62, 0.52, 0.36, 0.8) if half else Color(0.33, 0.29, 0.31, 0.8), 4.0 if lit else 2.0, true)
	var f := get_theme_default_font()
	for id in all:
		var n: Dictionary = all[id]
		var p := spot(n)
		var r: float = BIG[n.size]
		if id == "core":
			draw_circle(p, r, hero.color.darkened(0.5), true, -1, true)
			draw_circle(p, r, Look.GOLD, false, 3.0, true)
			var w := f.get_string_size(str(points), HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
			draw_string(f, p + Vector2(-w / 2, 4), str(points), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
			draw_string(f, p + Vector2(-13, 20), "點數", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Look.DIM)
			continue
		var on: bool = hero.talents.has(id)
		var open := not on and points > 0 and Talents.blocked(hero, id) == ""
		var c: Color = TINT[n.size]
		if open:
			draw_circle(p, r + 5 + beat * 4, Color(c, 0.28), true, -1, true)
		draw_circle(p, r, c.darkened(0.35) if on else Color(0.1, 0.08, 0.11), true, -1, true)
		draw_circle(p, r, Look.GOLD.lightened(0.3) if on else c if open else Color(0.4, 0.36, 0.37), false, 3.0 if on or n.size == "big" else 2.0, true)
		if id == at or id == _hover:
			draw_circle(p, r + 5, Color.WHITE, false, 2.0, true)
		var px := r * 1.25
		draw_texture_rect(Look.icon(n.icon), Rect2(p - Vector2(px, px) / 2, Vector2(px, px)), false, Color.WHITE if on else c if open else Color(0.6, 0.56, 0.56))
	for i in paths.size(): # 流派名寫在支線旁的外圈
		var k: String = paths.keys()[i]
		var words := "%s %d" % [paths[k].name, got[k]]
		var w := f.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
		var p: Vector2 = mid + Vector2.from_angle(TAU * i / 4 - PI / 2) * far * 0.985
		p += [Vector2(42, 0), Vector2(-w * 0.62, -44), Vector2(42, 12), Vector2(-w * 0.38, -44)][i]
		draw_string_outline(f, p, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, 6, Color(0, 0, 0, 0.85))
		draw_string(f, p, words, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Look.GOLD if got[k] else Color(0.8, 0.74, 0.64))
