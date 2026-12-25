class_name Hud
extends CanvasLayer
## 戰鬥畫面上的所有資訊。面板用一般控制項；血條、數字、提示框直接畫在 overlay 上。

var battle: Battle
var root := Control.new()
var overlay := Control.new()
var order_row := HBoxContainer.new()
var face := TextureRect.new()
var name_label := Label.new()
var vitals := Control.new()
var tiles := HFlowContainer.new()
var info := PanelContainer.new() # 技能或單位說明
var info_text := RichTextLabel.new()
var end_button := Button.new()
var auto_button := Button.new()
var host_panel := PanelContainer.new() # 選誰交給 AI
var _host_rows := {} # 鬥士 -> 開關
var _host_all := Button.new()
var menu_button := Button.new()
var log_box := RichTextLabel.new()
var log_panel := PanelContainer.new() # 完整紀錄，按「紀錄」才打開
var _recent := RichTextLabel.new() # 平常只浮出最近幾行，過一會兒淡掉，不擋滑鼠
var _quiet := 0.0
var bottom := PanelContainer.new()
var pops := []
var rolls := [] # 目標旁邊的 d20
var edge := ColorRect.new() # 畫面邊緣：平常微暗，我方受傷時泛紅
var _last: Unit
var font: Font
var _hover_skill := {}
var _shown_hp := {} # 血條的延遲下降
var _call: Control # 出招名稱橫幅


func _ready() -> void:
	root.theme = Look.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	font = root.theme.default_font
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(_draw_overlay)
	var glass := ShaderMaterial.new()
	glass.shader = Shader.new()
	glass.shader.code = """
shader_type canvas_item;
uniform float pain = 0.0;
void fragment() {
	float d = smoothstep(0.42, 0.78, length((UV - 0.5) * vec2(1.05, 0.95)));
	COLOR = mix(vec4(0.02, 0.01, 0.03, d * 0.5), vec4(0.6, 0.03, 0.02, d), pain);
}
"""
	edge.material = glass
	edge.set_anchors_preset(Control.PRESET_FULL_RECT)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(edge)
	root.add_child(overlay)
	battle.logged.connect(write)
	battle.banner.connect(show_banner)
	_build_top()
	_build_log()
	_build_bottom()
	_build_info()
	_build_hosts()


func _build_top() -> void:
	var top := CenterContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 10
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	order_row.add_theme_constant_override("separation", 5)
	top.add_child(order_row)
	root.add_child(top)


func write(line: String) -> void:
	log_box.append_text(line + "\n")
	_recent.append_text(line + "\n")
	_quiet = 0.0


func _build_log() -> void:
	_recent.bbcode_enabled = true
	_recent.scroll_following = true
	_recent.scroll_active = false
	_recent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recent.add_theme_font_size_override("normal_font_size", 14)
	_recent.add_theme_constant_override("outline_size", 5)
	_recent.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_recent.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_recent.offset_left = -320
	_recent.offset_right = -14
	_recent.offset_top = 98
	_recent.offset_bottom = 98 + 5 * 19 # 剛好五行，不切字
	root.add_child(_recent)
	log_panel.hide()
	log_panel.add_theme_stylebox_override("panel", Look.panel(0.72, 10))
	log_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	log_panel.offset_left = -336
	log_panel.offset_right = -14
	log_panel.offset_top = 96
	log_panel.offset_bottom = 330
	root.add_child(log_panel)
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.add_theme_font_size_override("normal_font_size", 14)
	log_box.add_theme_font_size_override("bold_font_size", 14)
	log_panel.add_child(log_box)
	var b := Button.new()
	b.text = "紀錄"
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 14)
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	b.offset_left = -76
	b.offset_right = -14
	b.offset_top = 56
	b.offset_bottom = 90
	b.pressed.connect(func(): log_panel.visible = not log_panel.visible)
	root.add_child(b)
	menu_button.text = "選單"
	menu_button.focus_mode = Control.FOCUS_NONE
	menu_button.add_theme_font_size_override("font_size", 14)
	menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -76
	menu_button.offset_right = -14
	menu_button.offset_top = 14
	menu_button.offset_bottom = 48
	root.add_child(menu_button)


func _build_bottom() -> void:
	bottom.add_theme_stylebox_override("panel", Look.panel(0.93, 12))
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 150
	bottom.offset_right = -150
	bottom.offset_bottom = -12
	bottom.visible = false # 開場運鏡時先不顯示
	root.add_child(bottom)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	bottom.add_child(row)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", Look.box(Color("1c1620"), 2, Look.GOLD, 6, 2))
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.custom_minimum_size = Vector2(104, 104)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(face)
	row.add_child(frame)
	var mid := VBoxContainer.new()
	mid.custom_minimum_size.x = 230
	mid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.add_theme_font_override("font", Look.title_font())
	name_label.add_theme_font_size_override("font_size", 25)
	mid.add_child(name_label)
	vitals.custom_minimum_size = Vector2(230, 78)
	vitals.draw.connect(_draw_vitals)
	mid.add_child(vitals)
	row.add_child(mid)
	tiles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiles.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tiles.add_theme_constant_override("h_separation", 6)
	tiles.add_theme_constant_override("v_separation", 6)
	row.add_child(tiles)
	end_button.text = "結束回合"
	end_button.tooltip_text = "空白鍵"
	end_button.custom_minimum_size = Vector2(120, 64)
	end_button.focus_mode = Control.FOCUS_NONE
	end_button.pressed.connect(battle.end_player_turn)
	auto_button.tooltip_text = "T 鍵．選擇哪些鬥士交給 AI 操作"
	auto_button.custom_minimum_size.y = 36
	auto_button.focus_mode = Control.FOCUS_NONE
	auto_button.add_theme_font_size_override("font_size", 15)
	auto_button.pressed.connect(func(): host_panel.visible = not host_panel.visible)
	var side := VBoxContainer.new()
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_theme_constant_override("separation", 4)
	side.add_child(end_button)
	side.add_child(auto_button)
	row.add_child(side)


## AI 託管面板：一人一個開關
func _build_hosts() -> void:
	host_panel.hide()
	host_panel.add_theme_stylebox_override("panel", Look.panel(0.95, 14))
	host_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	host_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	host_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	host_panel.offset_right = -150
	host_panel.offset_bottom = -168 # 在底部面板上方
	root.add_child(host_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	host_panel.add_child(v)
	var t := Label.new()
	t.text = "誰交給 AI？"
	t.add_theme_font_size_override("font_size", 18)
	t.add_theme_color_override("font_color", Look.GOLD)
	v.add_child(t)
	var heroes := battle.units.filter(func(x): return x.team == 0 and x.owner_unit == null)
	for x: Unit in heroes:
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.icon = Look.face(x, self)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(250, 46)
		b.add_theme_constant_override("icon_max_width", 34)
		b.add_theme_font_size_override("font_size", 16)
		for k in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(k, Look.picked())
		b.toggled.connect(func(on): battle.set_hosted([x], on))
		v.add_child(b)
		_host_rows[x] = b
	_host_all.focus_mode = Control.FOCUS_NONE
	_host_all.add_theme_font_size_override("font_size", 15)
	_host_all.pressed.connect(func(): battle.set_hosted(heroes, not heroes.all(func(x): return x.hosted)))
	v.add_child(_host_all)
	var note := Label.new()
	note.text = "AI 也會用道具。召喚物跟著主人。"
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Look.DIM)
	v.add_child(note)
	_update_hosts()


func _update_hosts() -> void:
	var on := 0
	for x: Unit in _host_rows:
		on += int(x.hosted)
		_host_rows[x].set_pressed_no_signal(x.hosted)
		_host_rows[x].text = "%s　%s" % [x.title, "AI 託管" if x.hosted else "自己操作"]
	_host_all.text = "全部收回" if on == _host_rows.size() else "全部託管"
	auto_button.text = "託管 %d / %d" % [on, _host_rows.size()] if on else "AI 託管"


func _build_info() -> void:
	info.add_theme_stylebox_override("panel", Look.panel(0.94, 14))
	info.set_anchors_preset(Control.PRESET_TOP_LEFT)
	info.position = Vector2(14, 96)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_text.bbcode_enabled = true
	info_text.fit_content = true
	info_text.custom_minimum_size.x = 300
	info_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_text.add_theme_font_size_override("normal_font_size", 15)
	info_text.add_theme_font_size_override("bold_font_size", 15)
	info.add_child(info_text)
	info.visible = false
	root.add_child(info)


func rebuild() -> void:
	if battle.active == null: # 開打前自動放的招式（開場詠唱）還沒輪到誰
		return
	for c in order_row.get_children() + tiles.get_children():
		c.get_parent().remove_child(c)
		c.queue_free()
	_hover_skill = {}
	var u := battle.active
	for x in battle.order:
		if x.alive() or (x.team == 0 and x.owner_unit == null):
			order_row.add_child(_chip(x, x == u))
	face.texture = Look.face(u, self)
	name_label.text = u.title
	if u != _last: # 換人時頭像彈一下、技能列滑進來
		_last = u
		face.pivot_offset = face.custom_minimum_size / 2
		face.scale = Vector2.ONE * 0.8
		face.create_tween().tween_property(face, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tiles.modulate.a = 0.0
		tiles.create_tween().tween_property(tiles, "modulate:a", 1.0, 0.25)
	end_button.disabled = battle.busy or u.team == 1
	end_button.text = "敵方行動" if u.team == 1 else "AI 行動" if battle.piloted(u) else "結束回合"
	_update_hosts()
	bottom.visible = true
	bottom.modulate.a = 1.0 if u.team == 0 else 0.75
	if u.team == 1:
		return
	var list := battle.ability_list(u)
	for i in list.size():
		var s: Dictionary = list[i]
		var t := Tile.make(s)
		t.disabled = battle.busy or battle.afford(u, s) != ""
		t.hotkey = str(i + 1) if i < 9 else ""
		t.count = battle.items[s.item] if s.has("item") else -1
		t.cool = u.wait(s.id)
		t.holes = Gems.slots(u, s.id) if u.skills.has(s.id) and not u.owner_unit else 0
		t.chosen = battle.selected.get("id") == s.id
		t.pressed.connect(battle.pick.bind(s))
		t.mouse_entered.connect(func(): _hover_skill = s)
		t.mouse_exited.connect(func():
			if _hover_skill == s:
				_hover_skill = {})
		tiles.add_child(t)


func _chip(x: Unit, now: bool) -> Control:
	var px := 62.0 if now else 48.0
	var b := Button.new()
	b.custom_minimum_size = Vector2(px, px + 6)
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.focus_mode = Control.FOCUS_NONE
	for k in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, StyleBoxEmpty.new())
	b.pressed.connect(func(): battle.cam_at = x.position)
	b.tooltip_text = x.title
	var pic := Look.face(x, self)
	b.draw.connect(func():
		if not is_instance_valid(x):
			return
		var col: Color = Marks.TEAM[x.team]
		b.draw_style_box(Look.box(col.darkened(0.72), 0, Look.GOLD if now else col.darkened(0.2), 6, 3 if now else 2), Rect2(0, 0, px, px))
		b.draw_texture_rect(pic, Rect2(3, 3, px - 6, px - 6), false, Color.WHITE if x.alive() else Color(0.35, 0.3, 0.3))
		b.draw_rect(Rect2(2, px + 1, px - 4, 5), Color(0, 0, 0, 0.7))
		b.draw_rect(Rect2(2, px + 1, (px - 4) * x.hp / x.max_hp, 5), col))
	return b


# ---------- 通知 ----------

func pop(at: Vector3, text: String, color: Color, big := false) -> void:
	pops.append({"at": at, "text": text, "color": color, "big": big,
		"t": -0.14 * pops.filter(func(p): return p.at.distance_to(at) < 0.6 and p.t < 0.35).size()})


## 我方受傷：amount 是掉了幾成血
func sting(amount: float) -> void:
	var tw := edge.create_tween()
	tw.tween_method(func(v: float): edge.material.set_shader_parameter("pain", v), clampf(0.35 + amount, 0, 0.95), 0.0, 0.7)


## 骰子開始滾；結果出來時 settle
func spin(x: Unit, color: Color) -> void:
	rolls = rolls.filter(func(o): return o.x != x)
	Sound.play("dice", -4.0)
	rolls.append({"x": x, "at": head(x), "n": randi_range(1, 20), "t": 0.0, "color": color, "text": ""})


## tone：-1 失敗、0 普通成功、1 重擊
func settle(x: Unit, n: int, text: String, tone: int, color: Color) -> void:
	if not rolls.any(func(o): return o.x == x and o.text == ""):
		spin(x, color)
	for o in rolls:
		if o.x == x and o.text == "":
			o.merge({"n": n, "t": 0.0, "text": text, "tone": tone}, true)


## 誰用了什麼招，短暫顯示在畫面上方
func announce(u: Unit, s: Dictionary) -> void:
	if is_instance_valid(_call):
		_call.queue_free()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Look.box(Color(0.06, 0.05, 0.07, 0.85), 9, Data.ELEMS[s.elem].color.darkened(0.15), 6, 2))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	p.add_child(row)
	var pic := TextureRect.new()
	pic.texture = Look.icon(s.icon)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.custom_minimum_size = Vector2(28, 28)
	pic.modulate = Data.ELEMS[s.elem].color.lightened(0.3)
	row.add_child(pic)
	var l := Label.new()
	l.text = "%s．%s" % [u.title, s.name]
	l.add_theme_font_size_override("font_size", 19)
	row.add_child(l)
	root.add_child(p)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	p.offset_top = 92
	_call = p
	var tw := p.create_tween()
	p.modulate.a = 0
	tw.tween_property(p, "modulate:a", 1.0, 0.1)
	tw.tween_interval(1.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.35)
	tw.tween_callback(p.queue_free)


## 做到精彩打法時從上方滑進來的小牌子
func praise(id: String) -> void:
	var f: Dictionary = Data.FEATS[id]
	Sound.play("coin", -4.0)
	var wide := 270.0
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = Vector2(wide, 52)
	c.position = Vector2(root.size.x / 2 - wide / 2, 172 + 58 * _praised)
	_praised += 1
	var icon := Look.icon(f.icon)
	c.draw.connect(func():
		c.draw_style_box(Look.box(Color(0.09, 0.06, 0.05, 0.94), 0, Look.GOLD, 6, 2), Rect2(26, 6, wide - 26, 40))
		c.draw_circle(Vector2(26, 26), 25, Color("2a1c0c"), true, -1, true)
		c.draw_circle(Vector2(26, 26), 25, Look.GOLD, false, 2.5, true)
		c.draw_texture_rect(icon, Rect2(11, 11, 30, 30), false, Look.GOLD.lightened(0.3))
		c.draw_string(Look.title_font(), Vector2(62, 34), f.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, Look.GOLD.lightened(0.25))
		c.draw_string(font, Vector2(0, 32), "獎金 +%d%%" % roundi(f.gold * 100), HORIZONTAL_ALIGNMENT_RIGHT, wide - 14, 15, Look.TEXT))
	root.add_child(c)
	c.modulate.a = 0.0
	c.pivot_offset = c.size / 2
	c.scale = Vector2.ONE * 1.4
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(c, "modulate:a", 1.0, 0.15)
	tw.tween_interval(1.7)
	tw.tween_property(c, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func():
		_praised -= 1
		c.queue_free())


var _praised := 0 # 同時掛著幾塊，往下排

func show_banner(text: String, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", Look.title_font())
	l.add_theme_font_size_override("font_size", 74)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 18)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.offset_bottom = -220
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band := Control.new() # 暗色橫帶與往兩側展開的金線
	band.set_anchors_preset(Control.PRESET_FULL_RECT)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.draw.connect(_draw_band.bind(band, text, color))
	root.add_child(band)
	var open := band.create_tween()
	open.tween_method(func(k): band.set_meta("k", k); band.queue_redraw(), 0.0, 1.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	open.tween_interval(0.72)
	open.tween_property(band, "modulate:a", 0.0, 0.4)
	open.tween_callback(band.queue_free)
	root.add_child(l)
	l.pivot_offset = root.size / 2 - Vector2(0, 110)
	l.scale = Vector2.ONE * 1.5
	l.modulate.a = 0
	var tw := l.create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.16)
	tw.parallel().tween_property(l, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)


func _draw_band(band: Control, text: String, color: Color) -> void:
	var k: float = band.get_meta("k", 0.0)
	var c := root.size / 2 - Vector2(0, 110)
	var half := (Look.title_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 74).x / 2 + 220) * k
	var dark := Color(0.04, 0.025, 0.05, 0.82)
	var none := Color(dark, 0.0)
	for s in [-1.0, 1.0]:
		var core := c + Vector2(half * 0.45 * s, 0)
		var tip := c + Vector2(half * 1.5 * s, 0)
		var up := Vector2(0, -62)
		band.draw_polygon([c + up, core + up, core - up, c - up], [dark, dark, dark, dark])
		band.draw_polygon([core + up, tip + up, tip - up, core - up], [dark, none, none, dark])
		for y in [up, -up]:
			band.draw_polyline_colors([c + y, core + y, tip + y], [color, color, Color(color, 0.0)], 2.5, true)
			var m: Vector2 = c + y + Vector2(half * 0.62 * s, 0)
			band.draw_colored_polygon([m + Vector2(-9, 0), m + Vector2(0, -5), m + Vector2(9, 0), m + Vector2(0, 5)], color)
	for y in [-62.0, 62.0]:
		var m := c + Vector2(0, y)
		band.draw_colored_polygon([m + Vector2(-13, 0), m + Vector2(0, -8), m + Vector2(13, 0), m + Vector2(0, 8)], color)


func _process(dt: float) -> void:
	for p in pops:
		p.t += dt
	pops = pops.filter(func(p): return p.t < 1.4)
	for o in rolls:
		if o.text == "" and int(o.t / 0.06) != int((o.t + dt) / 0.06):
			o.n = randi_range(1, 20)
		o.t += dt
	rolls = rolls.filter(func(o): return o.t < (1.5 if o.text else 3.0))
	for x in battle.units:
		_shown_hp[x] = move_toward(_shown_hp.get(x, float(x.hp)), x.hp, dt * x.max_hp * 0.7)
	_quiet += dt
	_recent.visible = not log_panel.visible
	_recent.modulate.a = clampf(5.0 - _quiet, 0.0, 1.0)
	_update_info()
	vitals.queue_redraw()
	overlay.queue_redraw()


func _update_info() -> void:
	var text := ""
	var s := _hover_skill if not _hover_skill.is_empty() else battle.selected
	var t: Unit = battle.aim.get("t")
	if not _hover_skill.is_empty():
		text = Look.skill_text(s)
		var why := battle.afford(battle.active, s)
		if why and not battle.busy:
			text += "\n[color=#ff8a78]%s[/color]" % why
	elif t:
		text = Look.unit_text(t)
	elif not s.is_empty():
		text = Look.skill_text(s)
	info.visible = text != ""
	if text != info_text.text:
		info_text.text = text
		info.reset_size()


# ---------- 直接畫在畫面上的東西 ----------

## 血條的世界座標；點選判定也用這個位置
func head(x: Unit) -> Vector3:
	return x.position + Vector3.UP * (2.35 * x.size if x.alive() and not x.has("prone") else 1.0)


## 血條在畫面上的位置；會被上方行動順序蓋住的往下讓
func bar_at(x: Unit) -> Vector2:
	return _spots.get(x, _bar_home(x))


## 血條與名牌互相讓位：輪到的人和目標不動，其他人擋到就往上挪
func _place_bars(a: Dictionary) -> void:
	_spots.clear()
	var list := battle.units.filter(func(x): return _has_bar(x) and x.team != 2 and not battle.cam.is_position_behind(head(x)))
	var home := {}
	var rank := {}
	for x in list:
		home[x] = _bar_home(x)
		rank[x] = home[x].y + (20000.0 if x == battle.active else 10000.0 if a.get("t") == x else 0.0)
	list.sort_custom(func(x, y): return rank[x] > rank[y])
	var used: Array[Rect2] = []
	for x in list:
		var named := _named(x, a)
		var wide := 96.0 if x.boss else 58.0
		if named:
			wide = maxf(74.0, font.get_string_size(_name(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 4)
		var low := (27.0 if named else 9.0) + (18.0 if x.status.keys().any(func(k): return k != "disengage") else 0.0)
		var box := Rect2(home[x].x - wide / 2, home[x].y - (22 if named else 3), wide, low + (22 if named else 3))
		var from := box.position.y
		var hit := used.filter(func(o): return o.intersects(box))
		while not hit.is_empty():
			box.position.y = hit[0].position.y - box.size.y - 1
			hit = used.filter(func(o): return o.intersects(box))
		if box.position.y < (125.0 if absf(home[x].x - overlay.size.x / 2) < 310 and battle.units.any(func(b): return b.boss) else 100.0): # 再往上會撞到行動順序，寧可疊著
			box.position.y = from
		used.append(box)
		_spots[x] = home[x] + Vector2(0, box.position.y - from)


func _has_bar(x: Unit) -> bool:
	return x.visible and (x.alive() or (x.team == 0 and not x.owner_unit))


func _named(x: Unit, a: Dictionary) -> bool:
	return x == battle.active or a.get("t") == x or (a.get("hits", []).size() == 1 and a.hits[0] == x) or not x.alive()


func _bar_home(x: Unit) -> Vector2:
	var at := _pt(head(x))
	if order_row.visible and at.y > -60 and at.y < 122 and absf(at.x - overlay.size.x / 2) < order_row.size.x / 2 + 50:
		at.y = 122
	if at.y > -60 and at.y < 148 and absf(at.x - overlay.size.x / 2) < 310 and battle.units.any(func(b): return b.boss):
		at.y = 148 # 讓開首領的大血條
	return at


func _pt(p: Vector3) -> Vector2:
	return battle.cam.unproject_position(p)


func _text(on: CanvasItem, at: Vector2, text: String, size: int, color: Color, middle := true) -> void:
	if middle:
		at.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x / 2
	on.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 4), Color(0, 0, 0, 0.85 * color.a))
	on.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _draw_vitals() -> void:
	var u := battle.active
	if u == null:
		return
	var w := vitals.size.x
	vitals.draw_style_box(Look.box(Color("0d0a0f"), 0, Color("4a3d2c"), 4), Rect2(0, 0, w, 22))
	vitals.draw_style_box(Look.box(Color("b83a30") if u.hp * 3 > u.max_hp else Color("e0452f"), 0, Color.TRANSPARENT, 3), Rect2(2, 2, maxf(4, (w - 4) * u.hp / u.max_hp), 18))
	if u.temp > 0:
		vitals.draw_rect(Rect2(2, 15, minf(w - 4, (w - 4) * u.temp / u.max_hp), 5), Color("8fc8ff"))
	_text(vitals, Vector2(w / 2, 17), "%d / %d%s" % [u.hp, u.max_hp, "　護盾 %d" % u.temp if u.temp > 0 else ""], 15, Color.WHITE)
	for i in u.max_sp:
		var m := Vector2(9 + i * minf(18, (w - 16) / u.max_sp), 35)
		var c := Color("6fb7f0") if i < u.sp else Color("2a3340")
		vitals.draw_colored_polygon([m + Vector2(0, -8), m + Vector2(7, 0), m + Vector2(0, 8), m + Vector2(-7, 0)], c)
	# 動作、附贈動作、移動
	var y := 62.0
	for i in maxi(1, u.action):
		vitals.draw_circle(Vector2(10 + i * 20, y), 8, Color("6fe07a") if i < u.action else Color("29352a"))
	var bx := 24.0 + maxi(1, u.action) * 20
	for i in maxi(1, u.bonus):
		bx += 20.0 * mini(i, 1)
		vitals.draw_colored_polygon([Vector2(bx - 9, y + 8), Vector2(bx + 9, y + 8), Vector2(bx, y - 9)], Color("ffa640") if u.bonus > 0 else Color("3a2f22"))
	var mx := bx + 24
	vitals.draw_style_box(Look.box(Color("0d0a0f"), 0, Color("4a3d2c"), 4), Rect2(mx, y - 10, w - mx, 20))
	var full := maxf(u.speed, u.move)
	vitals.draw_style_box(Look.box(Color("9a7428"), 0, Color.TRANSPARENT, 3), Rect2(mx + 2, y - 8, maxf(0, (w - mx - 4) * u.move / full), 16))
	_text(vitals, Vector2((mx + w) / 2, y + 5), "%.1f 公尺" % u.move, 14, Color.WHITE)


var _spots := {} # Unit -> 血條這一格畫在哪
var _taken: Array[Rect2] = [] # 這一格已經放了預估數字的位置，後面的往上讓

func _draw_overlay() -> void:
	_taken.clear()
	var a := battle.aim
	_place_bars(a)
	for x in battle.units:
		if _has_bar(x):
			_draw_bar(x, a)
	for p in pops:
		if p.t > 0 and not battle.cam.is_position_behind(p.at):
			var col: Color = p.color
			col.a = clampf((1.4 - p.t) * 2.5, 0, 1)
			var punch := 1.0 + maxf(0, 0.16 - p.t) * 4.0
			_text(overlay, _pt(p.at) + Vector2(0, -32 - ease(p.t, 0.4) * 48), p.text, int((36 if p.big else 25) * punch), col)
	for o in rolls:
		if not battle.cam.is_position_behind(o.at):
			_draw_die(o)
	for x in battle.units:
		if x.boss:
			_draw_boss(x)
		if x.team == 1 and x.alive():
			_draw_offscreen(x)
	if not battle.busy and a.has("text"):
		_draw_tip(a)


## 敵人在畫面外（或被上方的行動順序擋住）時，邊緣畫一個指向他的箭頭
func _draw_offscreen(x: Unit) -> void:
	var at := battle.cam.unproject_position(x.position + Vector3.UP * x.size)
	if battle.cam.is_position_behind(x.position):
		at = overlay.size - at
	var view := Rect2(24, 90, overlay.size.x - 48, overlay.size.y - 256)
	if Rect2(Vector2.ZERO, overlay.size).has_point(at) and (at.y > 90 or not order_row.visible or absf(at.x - overlay.size.x / 2) > 260):
		return
	var edge := at.clamp(view.position, view.end)
	if edge.x > overlay.size.x - 350 and edge.y < (340 if log_panel.visible else 210): # 右上角是紀錄欄
		edge.x = overlay.size.x - 350
	if edge.y < 145 and absf(edge.x - overlay.size.x / 2) < 290 and battle.units.any(func(b): return b.boss):
		edge.y = 145 # 讓開首領血條
	var dir := (at - edge).normalized()
	var side := dir.orthogonal()
	for k in [[15.0, Color(0, 0, 0, 0.75)], [11.0, Marks.TEAM[1]]]:
		overlay.draw_colored_polygon([edge + dir * k[0], edge - dir * k[0] * 0.6 + side * k[0] * 0.8, edge - dir * k[0] * 0.6 - side * k[0] * 0.8], k[1])


## 首領的大血條：中間的菱形是狂暴與絕招的門檻
func _draw_boss(x: Unit) -> void:
	var w := 520.0
	var at := Vector2(overlay.size.x / 2 - w / 2, 112)
	var rage := x.has("enrage")
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
	overlay.draw_style_box(Look.box(Color(0.05, 0.04, 0.05, 0.8), 0, Color.TRANSPARENT, 4, 0), Rect2(at + Vector2(w / 2 - 80, -30), Vector2(160, 28)))
	_text(overlay, at + Vector2(w / 2, -8), _name(x) + ("．狂暴" if rage else ""), 19, Color("ff8a68") if rage else Look.GOLD)
	overlay.draw_style_box(Look.box(Color(0.05, 0.04, 0.05, 0.92), 0, Look.GOLD.darkened(0.25) if not rage else Color("ff5a3a").lerp(Color("8a2a1c"), pulse), 4, 2), Rect2(at - Vector2(4, 4), Vector2(w + 8, 20)))
	overlay.draw_rect(Rect2(at, Vector2(w * _shown_hp.get(x, x.hp) / x.max_hp, 12)), Color("fff0c0"))
	overlay.draw_rect(Rect2(at, Vector2(w * x.hp / x.max_hp, 12)), Color("d23a2c") if rage else Color("a8281f"))
	overlay.draw_rect(Rect2(at, Vector2(w * x.hp / x.max_hp, 4)), Color(1, 1, 1, 0.16))
	if x.temp > 0:
		overlay.draw_rect(Rect2(at + Vector2(0, 9), Vector2(minf(w, w * x.temp / x.max_hp), 3)), Color("9fd0ff"))
	var m := at + Vector2(w / 2, 6)
	overlay.draw_colored_polygon([m + Vector2(0, -11), m + Vector2(7, 0), m + Vector2(0, 11), m + Vector2(-7, 0)], Color("4a3a24") if rage else Look.GOLD)
	_text(overlay, at + Vector2(w - 34, 11), "%d / %d" % [x.hp, x.max_hp], 13, Color.WHITE)


## 二十面骰：外圈六角，中間一個三角面寫點數
func _draw_die(o: Dictionary) -> void:
	var rest: bool = o.text != ""
	var c := _pt(o.at) + Vector2(74, -14)
	var r := 27.0
	var turn := 0.0
	var a := 1.0
	var col: Color = o.color.darkened(0.45)
	var line := Look.GOLD
	if rest:
		r *= 1.0 + maxf(0, 0.18 - o.t) * 3.2
		a = clampf((1.5 - o.t) * 3.0, 0, 1)
		line = [Color("ff6a55"), Color("f3e3bd"), Color("ffd24a")][o.tone + 1]
		col = [Color("5a1d1a"), col, Color("8a5a10")][o.tone + 1]
	else:
		turn = o.t * 13.0
		c.y -= absf(sin(o.t * 9.0)) * 16.0
	var out := PackedVector2Array()
	var tri := PackedVector2Array()
	for i in 6:
		out.append(c + Vector2.UP.rotated(turn + TAU * i / 6) * r)
	for i in 3:
		tri.append(c + Vector2.UP.rotated(turn + TAU * i / 3) * r * 0.66)
	if rest and o.tone == 1:
		overlay.draw_circle(c, r * (1.3 + o.t * 0.5), Color(1, 0.8, 0.25, 0.25 * a * maxf(0, 1 - o.t)))
	overlay.draw_circle(c + Vector2(2, 4), r, Color(0, 0, 0, 0.35 * a))
	for i in 6:
		var near := tri[(i + 1) / 2 % 3]
		overlay.draw_colored_polygon([out[i], out[(i + 1) % 6], near], Color(col.lightened(0.05 + 0.05 * ((i * 2) % 5)), a))
	for i in 3:
		overlay.draw_colored_polygon([tri[i], tri[(i + 1) % 3], out[i * 2 + 1]], Color(col.darkened(0.12 * i), a))
	overlay.draw_colored_polygon(tri, Color(col.lightened(0.24), a))
	line.a = a
	for i in 6:
		overlay.draw_line(out[i], out[(i + 1) % 6], line, 2.2, true)
		overlay.draw_line(out[i], tri[(i + 1) / 2 % 3], Color(line, a * 0.55), 1.2, true)
	for i in 3:
		overlay.draw_line(tri[i], tri[(i + 1) % 3], Color(line, a * 0.8), 1.4, true)
	_text(overlay, c + Vector2(0, 7), str(o.n), 20, Color(1, 1, 1, a))
	if rest:
		_text(overlay, c + Vector2(0, r + 20), o.text, 15, line)


## 敵人的名字後面帶等級
func _name(x: Unit) -> String:
	return x.title + ("　%d 級" % x.lvl if x.team == 1 else "")


func _draw_bar(x: Unit, a: Dictionary) -> void:
	var over := head(x)
	if battle.cam.is_position_behind(over):
		return
	var c := bar_at(x)
	var focus: bool = x == battle.active or a.get("t") == x or a.get("hits", []).has(x)
	if x.team == 2:
		if focus:
			_text(overlay, c, x.title, 14, Look.GOLD)
			_draw_estimate(x, a, c + Vector2(0, -18))
		return
	var w := 92.0 if x.boss else (70.0 if focus else 54.0)
	var h := 9.0 if x.boss else 7.0
	var col := Color("56bf6a") if x.team == 0 else Color("e0483a")
	overlay.draw_rect(Rect2(c.x - w / 2 - 2, c.y - 2, w + 4, h + 4), Color(0.05, 0.04, 0.05, 0.9))
	overlay.draw_rect(Rect2(c.x - w / 2, c.y, w * _shown_hp.get(x, x.hp) / x.max_hp, h), Color("fff0c0"))
	overlay.draw_rect(Rect2(c.x - w / 2, c.y, w * x.hp / x.max_hp, h), col)
	if a.has("est") and a.est.has(x) and not battle.busy: # 這一擊大約會扣掉的那一段，閃白
		var cut := w * clampf(a.est[x] - x.temp, 0, x.hp) / x.max_hp
		overlay.draw_rect(Rect2(c.x - w / 2 + w * x.hp / x.max_hp - cut, c.y, cut, h), Color(1, 0.95, 0.8, 0.55 + 0.35 * sin(Time.get_ticks_msec() * 0.008)))
	if x.temp > 0:
		overlay.draw_rect(Rect2(c.x - w / 2, c.y, minf(w, w * x.temp / x.max_hp), 3), Color("9fd0ff"))
	if x.boss or x.affixes:
		overlay.draw_texture_rect(Look.icon("crown" if x.boss else "star"), Rect2(c.x - w / 2 - 22, c.y - 6, 18, 18), false, Color("ffc04a"))
		if x.affixes: # 有幾個詞綴
			_text(overlay, Vector2(c.x - w / 2 - 31, c.y + 9), str(x.affixes.size()), 15, Color("ffc04a"))
	var cmd := battle.told()
	if cmd and (x == cmd.by or x == cmd.target): # 旗子是指揮官，紅色交叉劍是被圍攻的人
		overlay.draw_circle(Vector2(c.x + w / 2 + 13, c.y + 3), 12, Color(0.05, 0.03, 0.05, 0.85), true, -1, true) # 熔岩場地的地面也是橘色，要有底才看得清
		overlay.draw_texture_rect(Look.icon("banner" if x == cmd.by else "swords"), Rect2(c.x + w / 2 + 4, c.y - 6, 18, 18), false, Color("ffb347") if x == cmd.by else Color("ff6a55"))
	var named := _named(x, a)
	if named:
		_text(overlay, c + Vector2(0, -7), _name(x), 15, Color.WHITE)
		_text(overlay, c + Vector2(0, h + 15), "%d/%d" % [x.hp, x.max_hp] if x.alive() else "倒下", 13, Color("f0e6d2"))
	_draw_estimate(x, a, c + Vector2(0, -26 if named else -8))
	var ids := x.status.keys().filter(func(k): return k != "disengage")
	var left := c.x - ids.size() * 9.0
	for i in ids.size():
		var r := Rect2(left + i * 18, c.y + h + (19 if named else 4), 16, 16)
		var bad: bool = Data.STATUS[ids[i]].has("bad")
		overlay.draw_style_box(Look.box(Color("4a1c18") if bad else Color("1b3d24"), 0, Color("ff8a68") if bad else Color("7fd08a"), 3), r)
		overlay.draw_texture_rect(Look.icon(Look.STATUS_ICON[ids[i]]), r.grow(-2), false, Color("ffd9c8") if bad else Color("d8ffe0"))


func _draw_estimate(x: Unit, a: Dictionary, at: Vector2) -> void:
	if a.has("est") and a.est.has(x) and not battle.busy:
		var kill: bool = a.est[x] >= x.hp + x.temp
		var friend: bool = a.get("friends", []).has(x)
		var words := "約 %d" % a.est[x]
		var half := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x / 2 + (11 if kill else 0)
		var box := Rect2(at.x - half - 4, at.y - 16, half * 2 + 8, 20)
		while _taken.any(func(r): return r.intersects(box)):
			box.position.y -= 21
		_taken.append(box)
		var ink := Color("ff6a5a") if friend else Color("ff9a5a") if kill else Color("ffe2b0")
		overlay.draw_style_box(Look.box(Color(0.05, 0.04, 0.06, 0.8), 0, Color(ink, 0.6), 4, 1), box)
		_text(overlay, Vector2(box.position.x + 4, box.position.y + 16), words, 17, ink, false)
		if kill:
			overlay.draw_texture_rect(Look.icon("skull"), Rect2(box.end.x - 22, box.position.y + 1, 18, 18), false, ink)


func _draw_tip(a: Dictionary) -> void:
	var lines := [a.text]
	lines.append_array(a.get("notes", []))
	if not a.get("threat", []).is_empty():
		lines.append("！會被藉機攻擊：" + "、".join(a.threat.map(func(x): return x.title)))
	if not a.get("hazard", []).is_empty():
		lines.append("！會踏進" + "、".join(a.hazard.map(func(sf): return sf.get("name", Data.SURFACES[sf.id].name))))
	if a.has("hits") and a.hits.any(func(x): return x.team == battle.active.team and a.has("est")):
		lines.append("！會傷到隊友")
	if a.get("path", []).size() > 1 and a.has("s"):
		lines.append("先移動 %.1f 公尺" % Arena.length(a.path))
	var wide := 0.0
	for l in lines:
		wide = maxf(wide, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
	var box := Vector2(wide + 22, lines.size() * 23 + 14)
	var at := (battle.mouse + Vector2(22, 18)).min(overlay.size - box - Vector2(8, 170)).max(Vector2(8, 84)) # 下方留給技能面板、上方留給行動順序
	overlay.draw_style_box(Look.box(Color(0.06, 0.05, 0.07, 0.93), 8, Look.GOLD if a.get("ok") else Color("a03d33"), 5, 2), Rect2(at, box))
	for i in lines.size():
		var warn: bool = lines[i].begins_with("！") or (i == 0 and not a.get("ok", false))
		overlay.draw_string(font, at + Vector2(11, 25 + i * 23), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("ff8a78") if warn else (Look.TEXT if i == 0 else Look.DIM))
