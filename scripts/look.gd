class_name Look
## 全遊戲共用的字型、介面樣式、圖示與頭像。

const GOLD := Color("d8b25c")
const DIM := Color("b3a994")
const TEXT := Color("f1e9d8")
const INK := Color("100d13")
const RED := Color("e8604c")
const GREEN := Color("7fd08a")
const BLUE := Color("6fb7f0")
const STATUS_ICON := {"prone": "down", "rooted": "chain", "slow": "snow", "stun": "star", "poison": "drop", "burn": "fire", "fear": "skull", "rout": "boot", "mark": "target",
	"hex": "eye", "taunt": "roar", "rage": "axe", "bless": "sun", "guard": "shield", "hidden": "moon", "haste": "hourglass", "undying": "heart",
	"regen": "cross", "enrage": "horns", "disengage": "back",
	"sunder": "hammer", "open": "ambush", "endure": "dome", "zest": "banner", "quick": "wind", "barbs": "fang", "fervor": "rage"}

static var _theme: Theme
static var _title: SystemFont
static var _plates := {}
static var _icons := {}
static var _faces := {} # 頭像 key -> SubViewport


static func box(bg: Color, pad: int, border := Color.TRANSPARENT, radius := 5, width := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	if border.a > 0:
		s.set_border_width_all(width)
		s.border_color = border
	return s


static func panel(alpha := 0.9, pad := 16) -> StyleBoxTexture:
	return _plate(Color(0.115, 0.09, 0.115, alpha), Color(0.05, 0.042, 0.062, alpha), GOLD.darkened(0.12), pad, true)


## 鑲邊的底板，程式畫一次後當九宮格用。ornate 多一圈內線與四角菱形，外面帶陰影
static func _plate(up: Color, low: Color, edge: Color, pad: int, ornate := false) -> StyleBoxTexture:
	var key := "%s%s%s%s" % [up, low, edge, ornate]
	var rim := 10 if ornate else 0 # 陰影佔的寬度
	var cut := 20 if ornate else 8 # 角落保留的寬度
	if not _plates.has(key):
		var n := Vector2i.ONE * 72 if ornate else Vector2i(24, 48)
		var img := Image.create(n.x, n.y, false, Image.FORMAT_RGBA8)
		var half := Vector2(n) / 2 - Vector2.ONE * rim
		for y in n.y:
			for x in n.x:
				var q := (Vector2(x + 0.5, y + 0.5) - Vector2(n) / 2).abs()
				var v := (q - half + Vector2.ONE * 6).max(Vector2.ZERO)
				var d := 6.0 - v.length() if v.x > 0 and v.y > 0 else minf(half.x - q.x, half.y - q.y) # 離外緣多深
				var c := up.lerp(low, float(y) / n.y)
				var light := 1.2 - 0.55 * y / n.y # 上緣亮、下緣暗，像金屬
				if d < 0:
					c = Color(0, 0, 0, 0.42 * pow(maxf(0, 1 + d / maxf(1, rim)), 2.0) if rim else 0.0)
				elif d < 1:
					c = Color(0.02, 0.015, 0.02, 1)
				elif d < 2.6:
					c = Color(edge.r * light, edge.g * light, edge.b * light, edge.a)
				elif d < 3.6:
					c = Color(c.darkened(0.6), maxf(c.a, 0.8))
				elif ornate and d >= 5.0 and d < 6.0:
					c = c.lerp(edge, 0.32)
				elif not ornate and d < 4.6 and y < n.y / 2:
					c = c.lightened(0.12)
				if ornate:
					var k := half - q - Vector2.ONE * 5.5 # 四角菱形
					var r := absf(k.x) + absf(k.y)
					if r < 4.2:
						c = Color(edge.lightened(0.25) * light, 1) if r < 3.0 else Color(0.03, 0.02, 0.03, 1)
				img.set_pixel(x, y, c)
		_plates[key] = ImageTexture.create_from_image(img)
	var s := StyleBoxTexture.new()
	s.texture = _plates[key]
	s.set_texture_margin_all(cut)
	s.set_expand_margin_all(rim)
	s.set_content_margin_all(pad)
	return s


## 目前選中的分頁或難度
static func picked() -> StyleBoxTexture:
	return _btn(Color("7d5c20"), GOLD.lightened(0.15))


## 標題用的襯線／楷書字
static func title_font() -> Font:
	if _title == null:
		_title = SystemFont.new()
		_title.font_names = PackedStringArray(["Noto Serif TC", "Noto Serif CJK TC", "Source Han Serif TC", "DFKai-SB", "BiauKai", "PMingLiU", "serif"])
		_title.font_weight = 700
	return _title


static func icon(id: String) -> Texture2D:
	if not _icons.has(id):
		_icons[id] = load("res://icons/%s.svg" % id)
	return _icons[id]


static func theme() -> Theme:
	if _theme:
		return _theme
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft JhengHei UI", "Microsoft JhengHei", "PingFang TC", "Noto Sans CJK TC", "sans-serif"])
	f.font_weight = 600
	var t := Theme.new()
	t.default_font = f
	t.default_font_size = 17
	for k in ["Label", "Button", "OptionButton", "CheckButton"]:
		t.set_color("font_color", k, TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_color("font_hover_color", "Button", Color("fff6dd"))
	t.set_color("font_disabled_color", "Button", Color("7d7568"))
	t.set_stylebox("normal", "Button", _btn(Color("2e2730"), Color("6b5a3c")))
	t.set_stylebox("hover", "Button", _btn(Color("473a40"), GOLD))
	t.set_stylebox("pressed", "Button", _btn(Color("6b4f1c"), GOLD))
	t.set_stylebox("disabled", "Button", _btn(Color("1d191f"), Color("38313a")))
	t.set_stylebox("focus", "Button", box(Color.TRANSPARENT, 9, Color("ffffffaa"), 5, 2))
	t.set_stylebox("panel", "PanelContainer", panel())
	t.set_stylebox("panel", "TooltipPanel", panel(0.97, 10))
	t.set_stylebox("slider", "HSlider", box(Color("3a323c"), 4))
	t.set_stylebox("grabber_area", "HSlider", box(Color("a8874a"), 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(GOLD, 4))
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.25), 3))
	t.set_stylebox("grabber", "VScrollBar", box(Color("6b5a3c"), 3))
	t.set_constant("separation", "HBoxContainer", 10)
	t.set_constant("separation", "VBoxContainer", 8)
	_theme = t
	return t


static func _btn(bg: Color, border: Color) -> StyleBoxTexture:
	return _plate(bg.lightened(0.08), bg.darkened(0.35), border, 9)


## 單位頭像：每種單位只渲染一次
static func face(u: Unit, host: Node) -> Texture2D:
	var key := u.cls + ("*" if u.affixes else "")
	if not _faces.has(key) or not is_instance_valid(_faces[key]):
		var v := stage(u, Vector2i(160, 160), true)
		host.get_tree().root.add_child(v)
		_faces[key] = v
	return _faces[key].get_texture()


static func face_of(id: String, host: Node) -> Texture2D:
	if _faces.has(id):
		return _faces[id].get_texture()
	var u := Unit.make(id, Data.CLASSES.get(id, Data.ENEMIES.get(id)), 0)
	var t := face(u, host)
	u.free()
	return t


## 小舞台：把一個單位的模型放進獨立畫面。close 是頭部特寫。
static func stage(u: Unit, px: Vector2i, close: bool) -> SubViewport:
	var v := SubViewport.new()
	v.size = px
	v.own_world_3d = true
	v.transparent_bg = true
	v.msaa_3d = Viewport.MSAA_4X
	v.render_target_update_mode = SubViewport.UPDATE_ONCE if close else SubViewport.UPDATE_ALWAYS
	var fig := Figure.new()
	fig.build(u)
	fig.name = "Figure"
	v.add_child(fig)
	if close:
		fig.process_mode = Node.PROCESS_MODE_DISABLED
		if fig.weapon: # 大頭照不讓武器擋臉
			fig.weapon.hide()
	if u.affixes:
		fig.elite_glow()
	var cam := Camera3D.new()
	cam.fov = 30
	v.add_child(cam)
	var low: bool = u.look in ["wolf", "spider", "lizard", "barrel", "slime"]
	var eye := Vector3(0.52, 1.64, -1.62) if close else Vector3(0, 1.35, -4.4)
	var mark := Vector3(0, 1.57, 0) if close else Vector3(0, 0.98, 0)
	if low:
		mark = Vector3(0, 0.62, -0.25)
		eye = Vector3(1.4, 1.3, -2.7)
	elif u.look == "drake":
		mark = Vector3(0, 1.1, -0.5)
		eye = Vector3(1.5, 1.7, -3.3)
	cam.look_at_from_position(eye, mark)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8c93b8")
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	cam.environment = env
	for l in [[Vector3(-35, 150, 0), Color("ffe0b4"), 1.6], [Vector3(-10, -40, 0), Color("7f9cff"), 0.9]]:
		var d := DirectionalLight3D.new()
		d.rotation_degrees = l[0]
		d.light_color = l[1]
		d.light_energy = l[2]
		v.add_child(d)
	return v


# ---------- 說明文字：戰鬥技能列與營地共用 ----------

static func cost_text(s: Dictionary) -> String:
	var t: String = {"a": "動作", "b": "附贈動作", "": "免費"}[s.cost]
	if s.get("sp", 0) > 0:
		t += "．%d 能量" % s.sp
	if s.get("hp_cost", 0.0) > 0:
		t += "．%d%% 生命" % roundi(s.hp_cost * 100)
	if s.get("cd", 0) > 0:
		t += "．冷卻 %d 回合" % s.cd
	return t


## 傳入 resolve 過的技能，回傳帶顏色的完整說明
static func skill_text(s: Dictionary) -> String:
	var el: Dictionary = Data.ELEMS[s.elem]
	var t := "[font_size=21][color=#%s]%s[/color][/font_size]\n[color=#b3a994]%s" % [el.color.to_html(false), s.name, cost_text(s)]
	if s.rng > 2.5:
		t += "．射程 %d 公尺" % s.rng
	if s.r > 0:
		t += "．半徑 %.1f 公尺" % s.r
	if s.has("line"):
		t += "．直線"
	t += "[/color]\n" + s.desc
	if s.n > 0:
		t += "\n%s [b]%dd%d[/b]%s%s" % ["治療" if s.has("heal") else el.name + "傷害", s.n, s.d, " ×%d" % s.hits if s.hits > 1 else "",
			"，豁免成功減半" if s.kind == "save" and not s.has("heal") else ""]
	if s.has("fx"):
		var st: Dictionary = Data.STATUS[s.fx[0]]
		t += "\n[color=#e9c46a]%s[/color]：%s" % [st.name, st.desc]
	if s.has("surf"):
		var sf: Dictionary = Data.SURFACES[s.surf[0]]
		t += "\n[color=#%s]%s地面[/color]：%s" % [sf.color.lightened(0.3).to_html(false), sf.name, sf.desc]
	if s.pow != 0.0:
		t += "\n威力 [b]%+d%%[/b]" % roundi(s.pow * 100)
	for id in s.g:
		t += "\n[color=#%s]◆ %s[/color]：%s" % [Gems.KINDS[Gems.GEMS[id].kind].color.to_html(false), Gems.GEMS[id].name, Gems.desc(id)]
	if s.has("mastery"):
		t += "\n[color=#ffd873]★ 精通：%s[/color]" % s.mastery
	return t


static func unit_text(u: Unit) -> String:
	var t := "[font_size=21]%s[/font_size]" % u.title
	if u.boss:
		t += "　[color=#ff8a5a]首領[/color]"
	elif u.affixes:
		t += "　[color=#ffc04a]精英[/color]"
	if u.team != 2:
		t += "　%d 級" % u.lvl
	t += "\n生命 %d/%d%s　防禦 %d\n命中 %+d　豁免 %+d　移動 %d" % [u.hp, u.max_hp, "（護盾 %d）" % u.temp if u.temp > 0 else "", u.armor(), u.hit, u.save_bonus(), u.speed]
	if u.atk[2] > 0:
		t += "\n攻擊 %dd%d%+d %s%s" % [u.atk[0], u.atk[1], u.dmg, Data.ELEMS[u.elem].name, "．遠程" if u.atk[2] > 3 else ""]
	var weak := []
	var strong := []
	for k in u.res:
		if u.res[k] > 1:
			weak.append(Data.ELEMS[k].name)
		else:
			strong.append(Data.ELEMS[k].name + ("免疫" if u.res[k] <= 0 else ""))
	if weak:
		t += "\n[color=#ff9f7a]弱點：%s[/color]" % "、".join(weak)
	if strong:
		t += "\n[color=#9fd0ff]抗性：%s[/color]" % "、".join(strong)
	if u.team == 1:
		t += "\n[color=#d8b25c]%s[/color]：%s" % [Data.WITS[u.wits].name, Data.WITS[u.wits].desc]
		var way: Dictionary = Data.STYLES.get(Data.ENEMIES[u.cls].get("style", ""), {})
		if way:
			t += "\n[color=#d8b25c]%s[/color]：%s" % [way.name, way.desc]
		if u.skills:
			t += "\n[color=#d8b25c]招式（能量 %d）[/color]：%s" % [u.sp, "、".join(u.skills.map(func(k): return Data.SKILLS[k].name))]
	var shown := u.affixes.map(func(k): return Data.AFFIXES[k].get("perk", "")) # 詞綴那行已經說明過
	for k in u.affixes:
		t += "\n[color=#ffc04a]◆ %s[/color]：%s" % [Data.AFFIXES[k].name.trim_suffix("的"), Data.affix_desc(k)]
	for k in u.traits():
		if not shown.has(k):
			t += "\n[color=#d8b25c]%s[/color]：%s" % [Data.PERKS[k].name, Data.PERKS[k].desc]
	for k in u.status:
		var st: Dictionary = Data.STATUS[k]
		t += "\n[color=#%s]%s%s[/color]：%s" % ["ff9f7a" if st.has("bad") else "8df0a0", st.name, "" if k == "enrage" else "（%d）" % u.status[k], st.desc]
	return t
