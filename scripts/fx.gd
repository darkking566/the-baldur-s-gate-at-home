class_name Fx
extends Node3D
## 戰鬥特效：出招動作、投射物、爆炸、地面效果、震動。只管畫面與聲音，不影響規則。
## 會 await 的函式在「打中的瞬間」返回，讓傷害數字跟畫面對上。

var battle: Battle
var _shake := 0.0
var _t := 0.0

var _stains: Array[Decal] = []
static var _tex := {}
static var _blast: Shader
static var _arc: Shader
static var _ball: Shader
static var _flow: Shader
static var _spin: Shader
static var _mat := {}
static var _bubble: Shader
## 身體的材質決定打擊聲與噴出來的東西；沒列的都是血肉
const STUFF := {"fighter": "metal", "cleric": "metal", "warden": "metal", "skeleton": "bone", "lich": "bone", "wraith": "ghost", "barrel": "wood", "banshee": "ghost", "reaper": "ghost", "phantom": "ghost",
	"champion": "metal", "bloodknight": "metal", "golem": "bone", "gargoyle": "bone"}
const BLOOD := {"spider": Color("5c7a14"), "demon": Color("d8480c"), "salamander": Color("d8480c"), "imp": Color("b03008"), "drake": Color("2a6f9c"),
	"matron": Color("5c7a14"), "spiderling": Color("5c7a14"), "slime": Color("4f9c2a"), "slimelet": Color("4f9c2a"), "hound": Color("d8480c")}
const HEAVY := ["execute", "launch", "palm", "bloodcut", "smite", "stunfist", "throat"]

var chain := 0 # 連發招式的第幾發；第二發起不再重新吟唱
var _ending := false
var _worn := {} # 單位 -> {狀態: 節點}

const AURAS := {
	"burn": [Color("ff6a1e"), {"n": 24, "life": 0.6, "speed": 1.4, "spread": 8.0, "gravity": 1.4, "size": 0.62, "disc": 0.3, "tex": "flame", "up": true, "hot": 1.1}],
	"poison": [Color("8fe03a"), {"n": 14, "life": 1.3, "speed": 0.9, "spread": 20.0, "gravity": 0.3, "size": 0.16, "disc": 0.4}],
	"slow": [Color("9fe4ff"), {"n": 16, "life": 1.4, "speed": 0.5, "spread": 60.0, "gravity": -0.2, "size": 0.2, "disc": 0.45, "tex": "star"}],
	"hex": [Color("b04df0"), {"n": 20, "life": 1.2, "speed": 0.9, "spread": 25.0, "gravity": 0.5, "size": 0.3, "disc": 0.5}],
	"fear": [Color("6a4a9a"), {"n": 14, "life": 1.3, "speed": 0.6, "spread": 40.0, "gravity": 0.4, "size": 0.5, "disc": 0.4, "tex": "smoke"}],
	"regen": [Color("7df09a"), {"n": 10, "life": 1.5, "speed": 1.0, "spread": 8.0, "gravity": 0.2, "size": 0.22, "disc": 0.45, "tex": "star"}],
	"bless": [Color("ffe08a"), {"n": 12, "life": 1.6, "speed": 0.9, "spread": 5.0, "gravity": 0.1, "size": 0.15, "disc": 0.5, "tex": "star"}],
	"haste": [Color("ffe95a"), {"n": 22, "life": 0.45, "speed": 3.2, "spread": 6.0, "gravity": 0.0, "size": 0.12, "disc": 0.45}],
	"rage": [Color("ff4a2a"), {"n": 22, "life": 0.8, "speed": 1.8, "spread": 12.0, "gravity": 1.0, "size": 0.2, "disc": 0.45}],
	"enrage": [Color("ff3a1a"), {"n": 46, "life": 1.0, "speed": 2.4, "spread": 16.0, "gravity": 1.2, "size": 0.26, "disc": 0.6}],
}


func _process(dt: float) -> void:
	_t += dt
	_shake = maxf(0, _shake - dt * 1.9)
	_auras(dt)


## 身上有狀態就一直看得到：火焰、毒泡、冰晶、暈眩星星、護盾罩
func _auras(dt: float) -> void:
	for u: Unit in battle.units:
		var on: Dictionary = _worn.get_or_add(u, {})
		for id in AURAS.keys() + ["stun", "shield"]:
			var want: bool = u.alive() and (u.temp > 0 or u.has("guard") if id == "shield" else u.has(id))
			if want and not on.has(id):
				on[id] = _stars() if id == "stun" else (_shield() if id == "shield" else _wisps(id))
				add_child(on[id])
				on[id].scale = Vector3.ONE * u.size
			elif not want and on.has(id):
				var old: Node3D = on[id]
				on.erase(id)
				if old is GPUParticles3D:
					old.emitting = false
				var tw := create_tween()
				if not old is GPUParticles3D:
					tw.tween_property(old, "scale", Vector3.ONE * 0.01, 0.2)
				tw.tween_interval(1.5 if old is GPUParticles3D else 0.0)
				tw.tween_callback(old.queue_free)
		for id in on:
			on[id].position = u.position
			if id == "stun":
				on[id].rotation.y += dt * 3.5


func _wisps(id: String) -> GPUParticles3D:
	var o: Dictionary = AURAS[id][1].duplicate()
	o.merge({"loop": true, "box": true, "damp": 0.1, "dir": Vector3.UP})
	var p := particles(AURAS[id][0], o)
	(p.process_material as ParticleProcessMaterial).emission_ring_height = 1.1
	(p.process_material as ParticleProcessMaterial).emission_shape_offset = Vector3(0, 0.75, 0)
	return p


func _stars() -> Node3D:
	var root := Node3D.new()
	for k in 4:
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 0.42
		var n := MeshInstance3D.new()
		n.mesh = q
		q.material = glow_mat(tex("star"), true)
		q.material.vertex_color_use_as_albedo = false
		q.material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		q.material.albedo_color = Color(3.0, 2.3, 0.7)
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.position = Vector3(0.42, 2.05, 0).rotated(Vector3.UP, k * TAU / 4)
		root.add_child(n)
	return root


func _shield() -> MeshInstance3D:
	if _bubble == null:
		_bubble = Shader.new()
		_bubble.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;
varying vec3 at;
void vertex() { at = VERTEX; }
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.6);
	vec2 g = vec2(atan(at.x, at.z) * 3.2, at.y * 5.5); // 六角格紋
	vec2 s = vec2(1.0, 1.7320508);
	vec2 a = mod(g, s) - s * 0.5;
	vec2 b = mod(g + s * 0.5, s) - s * 0.5;
	vec2 h = abs(dot(a, a) < dot(b, b) ? a : b);
	float edge = smoothstep(0.42, 0.5, max(dot(h, normalize(s)), h.x));
	float sweep = pow(max(0.0, sin(at.y * 2.6 - TIME * 2.2)), 8.0);
	ALBEDO = vec3(0.35, 0.68, 1.0) * (rim * 1.1 + edge * (0.10 + sweep * 0.45));
}
"""
	var m := SphereMesh.new()
	m.radius = 0.85
	m.height = 2.3
	var mat := ShaderMaterial.new()
	mat.shader = _bubble
	m.material = mat
	var n := MeshInstance3D.new()
	n.mesh = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root := MeshInstance3D.new()
	n.position.y = 1.0
	root.add_child(n)
	return root


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount * Settings.shake)


func shake_offset() -> Vector3:
	var a := _shake * _shake * 0.9
	return Vector3(sin(_t * 61.0), sin(_t * 73.0 + 1.0), sin(_t * 67.0 + 2.0)) * a


## 重擊時的短暫停格
func _hitstop(time: float) -> void:
	var speed := Settings.speed()
	Engine.time_scale = 0.08
	await get_tree().create_timer(time, true, false, true).timeout
	if not _ending:
		Engine.time_scale = speed


## 決定勝負的一擊：放慢並拉近到倒下的人
func finale(x: Unit) -> void:
	if _ending:
		return
	_ending = true
	Engine.time_scale = 0.22
	battle.cam_at = x.position + Vector3(0, 0, -1.6 * x.size).rotated(Vector3.UP, battle.cam_yaw) # 讓他落在畫面中間
	create_tween().tween_property(battle, "cam_dist", minf(battle.cam_dist, 11.0), 0.1).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	flash(x.position + Vector3.UP * 1.5, Color("fff0d0"), 1.6, 7.0, 0.12)
	await get_tree().create_timer(1.1, true, false, true).timeout
	Engine.time_scale = Settings.speed()


## 停格或慢動作途中離開戰鬥，也要把速度還原
func _exit_tree() -> void:
	Engine.time_scale = Settings.speed()


# ---------- 貼圖 ----------

static var _sigil: Shader


static func tex(id: String) -> Texture2D:
	if _tex.has(id):
		return _tex[id]
	var n := 128
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.035
	noise.fractal_octaves = 4
	noise.seed = id.hash()
	for y in n:
		for x in n:
			var v := Vector2(x + 0.5, y + 0.5) / n * 2.0 - Vector2.ONE
			var r := v.length()
			var k := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var a := 0.0
			var c := Color.WHITE
			match id:
				"mire": # 往中心轉的沙紋
					var ripple := sin(r * 26.0 + v.angle() * 3.0 + k * 3.0) * 0.5 + 0.5
					a = smoothstep(1.0, 0.8, r + (k - 0.5) * 0.3) * lerpf(0.5, 1.0, ripple)
					c = Color.WHITE * lerpf(1.6, 0.5, smoothstep(0.2, 0.8, ripple))
				"dot": a = pow(clampf(1 - r, 0, 1), 3.0) * 0.8 + smoothstep(0.3, 0.1, r) * 0.4 # 亮芯加淡暈
				"flame", "ghost": # ghost 是不帶顏色的同一種火，給綠火用。上尖下圓，邊緣被雜訊撕開
					var h := (v.y + 1.0) * 0.5 # 0 頂端 / 1 底部
					var wide := 0.62 * pow(h, 0.75) * sqrt(maxf(0.0, 1.0 - pow(h, 7.0)))
					var sway := sin(h * 5.0 + 1.0) * 0.13 * (1.0 - h)
					a = smoothstep(wide, wide * 0.25, absf(v.x + sway) + (k - 0.5) * 0.34) * smoothstep(0.0, 0.2, h) * smoothstep(0.98, 0.8, h)
					var core := smoothstep(0.35, 1.0, a) * smoothstep(0.25, 0.75, h)
					if id == "flame":
						c = Color(1.0, lerpf(0.42, 1.0, core), lerpf(0.12, 0.75, core)) # 外緣紅、根部黃
				"smoke": # 大團的雲塊，明暗畫在顏色裡，透明度保持柔和
					var puff := noise.get_noise_2d(x * 0.45, y * 0.45) * 0.5 + 0.5
					a = pow(smoothstep(1.0, 0.15, r + (puff - 0.5) * 0.9), 1.4) * 0.8
					c = Color.WHITE * lerpf(0.72, 1.0, smoothstep(0.3, 0.7, puff - v.y * 0.2))
				"ring": a = smoothstep(0.80, 0.88, r) * smoothstep(1.0, 0.95, r)
				"wave":
					var gust := 0.45 + 0.55 * smoothstep(0.35, 0.7, noise.get_noise_2d(cos(v.angle()) * 90.0, sin(v.angle()) * 90.0) * 0.5 + 0.5)
					a = pow(smoothstep(0.5, 0.96, r), 3.0) * smoothstep(1.0, 0.965, r) * gust + smoothstep(0.93, 0.955, r) * smoothstep(0.985, 0.96, r) * 0.7
				"disc": a = (0.22 + 0.18 * r + smoothstep(0.90, 0.95, r)) * smoothstep(1.0, 0.975, r)
				"moon": # 夜空的月亮：圓面有暗斑，外面一圈月暈
					a = smoothstep(0.42, 0.40, r) * lerpf(0.55, 1.0, smoothstep(0.35, 0.6, k)) + pow(clampf(1 - r, 0, 1), 2.5) * 0.35
				"splat": # 中間一灘、外面零星的滴濺
					var ink := noise.get_noise_2d(x * 1.5, y * 1.5) * 0.5 + 0.5
					a = smoothstep(0.5, 0.56, ink + (0.42 - r) * 0.75) * smoothstep(1.0, 0.8, r)
				"lane": # 直線技能的地面範圍：兩側亮邊，中間箭紋指向前方（圖的上緣）
					var chev := fposmod(v.y * 3.5 - absf(v.x) * 0.55, 1.0)
					a = 0.2 + smoothstep(0.86, 0.93, absf(v.x)) * 0.8 + smoothstep(0.0, 0.08, chev) * smoothstep(0.34, 0.2, chev) * smoothstep(0.75, 0.6, absf(v.x)) * 0.4
					a *= smoothstep(1.0, 0.985, absf(v.x)) * smoothstep(-1.0, -0.75, v.y) * smoothstep(1.0, 0.85, v.y)
				"star":
					a = clampf(0.05 / (absf(v.x * v.y) * 14.0 + 0.05) * pow(maxf(0.0, 1 - r), 1.6) * 1.3 - 0.03, 0, 1) # 減一點底，不留淡淡的菱形邊
				"blob": a = smoothstep(1.0, 0.72, r + (k - 0.5) * 0.7)
				"cracks":
					var e := absf(noise.get_noise_2d(x * 1.7, y * 1.7))
					a = smoothstep(1.0, 0.75, r + (k - 0.5) * 0.5) * (0.4 + 0.6 * smoothstep(0.09, 0.0, e))
				"rune":
					var ang := fposmod(v.angle() / TAU * 12.0, 1.0)
					a = maxf(smoothstep(0.86, 0.9, r) * smoothstep(0.97, 0.94, r), smoothstep(0.60, 0.63, r) * smoothstep(0.68, 0.65, r))
					a = maxf(a, (1.0 if absf(ang - 0.5) < 0.12 else 0.0) * smoothstep(0.66, 0.7, r) * smoothstep(0.88, 0.84, r) * 0.8)
					a += clampf(1 - r, 0, 1) * 0.12
			img.set_pixel(x, y, Color(c.r, c.g, c.b, clampf(a, 0, 1)))
	img.generate_mipmaps()
	_tex[id] = ImageTexture.create_from_image(img)
	return _tex[id]


## 貼花的發光不看透明度，所以要一張「透明處為黑」的版本
static func glow_tex(id: String) -> Texture2D:
	var key := id + "_glow"
	if not _tex.has(key):
		_tex[key] = blacken(tex(id).get_image())
	return _tex[key]


static func blacken(from: Image) -> ImageTexture:
	var px := from.get_data()
	var n := from.get_width() * from.get_height() # 只處理最大那層
	px.resize(n * 4)
	for i in n:
		var a := px[i * 4 + 3]
		px[i * 4] = a
		px[i * 4 + 1] = a
		px[i * 4 + 2] = a
	return ImageTexture.create_from_image(Image.create_from_data(from.get_width(), from.get_height(), false, Image.FORMAT_RGBA8, px))


static func glow_mat(texture: Texture2D, additive := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = texture
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if not additive: # 煙霧碰到地面時淡掉，不切出硬邊
		m.proximity_fade_enabled = true
		m.proximity_fade_distance = 0.6
	return m


# ---------- 粒子 ----------

## o 可用欄位：n 數量、life、speed、spread、gravity、size、tex、mix（不用加亮混合）、dir、box、loop、local、hot（亮度）
static func particles(color: Color, o := {}) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var m := ParticleProcessMaterial.new()
	var life: float = o.get("life", 0.6)
	var speed: float = o.get("speed", 4.0)
	m.direction = o.get("dir", Vector3.UP)
	m.spread = o.get("spread", 180.0)
	m.initial_velocity_min = speed * 0.35
	m.initial_velocity_max = speed
	m.gravity = Vector3(0, o.get("gravity", -6.0), 0)
	m.damping_min = o.get("damp", 1.5)
	m.damping_max = o.get("damp", 1.5) * 1.6
	m.scale_min = 0.5
	m.scale_max = 1.2
	m.angle_min = -180 if not o.has("up") else -14 # 火舌要朝上
	m.angle_max = 180 if not o.has("up") else 14
	if o.has("box"):
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING if o.has("disc") else ParticleProcessMaterial.EMISSION_SHAPE_BOX
		if o.has("disc"):
			m.emission_ring_axis = Vector3.UP
			m.emission_ring_radius = o.disc
			m.emission_ring_inner_radius = 0.0
			m.emission_ring_height = 0.05
		else:
			m.emission_box_extents = o.box
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.35))
	curve.add_point(Vector2(0.15, 1))
	curve.add_point(Vector2(1, 0.0 if not o.has("mix") else 1.0))
	var ct := CurveTexture.new()
	ct.curve = curve
	m.scale_curve = ct
	var g := Gradient.new()
	var spark: bool = not (o.has("tex") or o.has("mix") or o.has("loop")) # 一次性的光點拉長成火星
	var hot: float = o.get("hot", 2.2 if o.has("tex") else 1.7)
	g.set_color(0, Color(color.r * hot, color.g * hot, color.b * hot, color.a))
	g.set_color(1, Color(color.r * hot * 0.6, color.g * hot * 0.5, color.b * hot * 0.5, 0))
	g.add_point(0.6, Color(color.r * hot, color.g * hot, color.b * hot, color.a * 0.8))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	gt.use_hdr = true
	m.color_ramp = gt
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2.ONE * o.get("size", 0.25)
	if spark:
		q.size *= Vector2(0.42, 2.1)
	if o.has("up"): # 火舌從根部往上長，不要一半埋進地面
		q.center_offset.y = q.size.y * 0.42
	q.material = glow_mat(tex(o.get("tex", "dot")), not o.has("mix"))
	if spark: # 順著飛行方向轉
		q.material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
		p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
		m.angle_min = 0.0
		m.angle_max = 0.0
	p.draw_pass_1 = q
	p.amount = o.get("n", 24)
	p.lifetime = life
	p.explosiveness = 0.0 if o.has("loop") else o.get("burst", 0.95)
	p.one_shot = not o.has("loop")
	p.local_coords = o.has("local")
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.layers = 4 # 地面貼花只打第 1 層，不要投影到煙霧和光上
	p.visibility_aabb = AABB(Vector3.ONE * -8, Vector3.ONE * 16)
	return p


func burst(at: Vector3, color: Color, o := {}) -> void:
	var p := particles(color, o)
	add_child(p)
	p.position = at
	p.emitting = true
	p.finished.connect(p.queue_free)


func flash(at: Vector3, color: Color, energy: float, r: float, time := 0.35) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = r
	l.position = at
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, time)
	tw.tween_callback(l.queue_free)


## 貼在地面的圖，會順著高台與坡道
func decal(at: Vector3, r: float, texture: String, color: Color, glow := 1.0) -> Decal:
	var x := Decal.new()
	x.texture_albedo = tex(texture)
	x.texture_emission = glow_tex(texture)
	x.modulate = color
	x.emission_energy = glow
	x.size = Vector3(r * 2, 3.0, r * 2)
	x.cull_mask = 1
	x.normal_fade = 0.6 # 不要在牆面拉出直條
	x.upper_fade = 0.01
	x.lower_fade = 0.01
	x.position = at
	add_child(x)
	return x


func ring(at: Vector3, r: float, color: Color, time := 0.45, texture := "wave") -> void:
	var x := decal(at, 0.4, texture, color, 1.5)
	var tw := create_tween().set_parallel()
	tw.tween_property(x, "size", Vector3(r * 2.1, 3, r * 2.1), time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(x, "modulate:a", 0.0, time).set_ease(Tween.EASE_IN)
	tw.tween_property(x, "emission_energy", 0.0, time)
	tw.chain().tween_callback(x.queue_free)


## 場上等人撿的寶石：發光的八面體，慢慢轉、上下浮
func gem(at: Vector3, c: Color) -> Node3D:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var cut := SphereMesh.new()
	cut.radial_segments = 6
	cut.rings = 1
	cut.radius = 0.28
	cut.height = 0.8
	var n := _glow_mesh(cut, c, 0.9)
	n.position.y = 0.9
	n.reparent(root, false)
	var dust := particles(c, {"n": 14, "life": 1.2, "speed": 0.4, "gravity": 0.6, "size": 0.12, "loop": true})
	dust.position.y = 0.5
	root.add_child(dust)
	var glow := decal(at, 0.9, "rune", c, 1.6)
	glow.reparent(root)
	var light := OmniLight3D.new()
	light.light_color = c
	light.light_energy = 1.5
	light.omni_range = 3.5
	light.position.y = 1.0
	root.add_child(light)
	var tw := n.create_tween().set_loops()
	tw.tween_property(n, "position:y", 1.1, 1.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(n, "position:y", 0.9, 1.0).set_trans(Tween.TRANS_SINE)
	n.create_tween().set_loops().tween_property(n, "rotation:y", TAU, 3.0).from(0.0)
	return root


func _glow_mesh(mesh: Mesh, color: Color, hot := 2.5) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(color.r * hot, color.g * hot, color.b * hot, color.a)
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


# ---------- 開場 ----------

func intro() -> void:
	var c := battle
	c._focus = Vector3(0, 0, 1 - Arena.HOME)
	c.cam_at = Vector3(0, 0, 3 - Arena.HOME)
	c.cam_dist = 13.0
	c.cam_yaw = 0.5
	Sound.play("horn")
	await battle.pause(1.0)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "cam_dist", 22.0, 1.3)
	tw.tween_property(c, "cam_yaw", 0.0, 1.3)
	tw.tween_property(c, "cam_at", Vector3(0, 0, 2.5), 1.0)
	await tw.finished


# ---------- 出招 ----------

func swing(u: Unit, p: Vector3, s: Dictionary) -> void:
	var hold := 0.17 if s.id in HEAVY else 0.0
	var tw := u.body.thrust(hold) if u.weapon in ["dagger", ""] else u.body.strike(s.n > 2, hold)
	if hold > 0: # 蓄力時光點往身上收
		var c: Color = Data.ELEMS[s.elem].color
		burst(u.position + Vector3.UP * 1.9 * u.size, c, {"n": 1, "speed": 0.0, "size": 1.5, "life": 0.32, "gravity": 0.0, "tex": "star"})
		flash(u.position + Vector3.UP * 1.8 * u.size, c, 2.5, 4.0, 0.35)
		Sound.play("cast")
	Sound.play("swing")
	if u.body.weapon:
		var t := Trail.new()
		add_child(t)
		t.follow(u.body.weapon, Data.ELEMS[s.elem].color)
	await tw.finished
	_strike(u, p, s, Data.ELEMS[s.elem].color)


func _strike(u: Unit, p: Vector3, s: Dictionary, c: Color) -> void:
	var at := p + Vector3.UP * 0.95
	var blood := Color("ff2a20")
	match s.id:
		"execute": # 由上往下的重劈，地面裂開
			_slash(u, p, blood, 1.5, 1.5)
			_erupt(_scatter(p, 1.1, 7), "rock", 0.6, p)
			burst(at, blood, {"n": 40, "speed": 7.0, "size": 0.16, "gravity": -12.0})
			shake(0.6)
		"bloodcut": # 交叉兩刀
			_slash(u, p, blood, 1.25, 0.8)
			_slash(u, p, blood, 1.25, -0.8)
			burst(at, blood, {"n": 46, "speed": 6.0, "size": 0.18, "gravity": -9.0})
		"throat":
			_slash(u, p, blood, 1.1, 0.0)
			burst(at + Vector3.UP * 0.5, blood, {"n": 40, "speed": 5.0, "dir": (p - u.position).cross(Vector3.UP).normalized() + Vector3.UP * 0.4, "spread": 18.0, "size": 0.14, "gravity": -10.0})
		"trip":
			_slash(u, p, c, 1.2, 0.0, 0.3)
			burst(p + Vector3.UP * 0.2, Color("b8a78a"), {"n": 14, "speed": 3.0, "spread": 85.0, "size": 0.6, "tex": "smoke", "mix": true, "hot": 0.8, "gravity": 0.0})
		"palm", "launch":
			for k in 3:
				_shock(u, at, 1.0 + 0.5 * k, Color("ffd9a0") if s.id == "launch" else Color("9fd8ff"), k * 0.05)
			shake(0.6)
		"stunfist":
			_shock(u, at, 1.3, Color("ffe066"))
			burst(at, Color("ffe066"), {"n": 24, "speed": 5.0, "size": 0.3, "tex": "star", "gravity": 0.0})
		_:
			if u.weapon == "": # 拳腳沒有刀光
				_shock(u, at + Vector3(randf_range(-0.25, 0.25), randf_range(-0.3, 0.3), 0), 0.85, c)
			else:
				_slash(u, p, c)


## 拳掌打出的氣浪：正對出手方向、往前推開的環
func _shock(u: Unit, at: Vector3, r: float, c: Color, delay := 0.0) -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 2.0
	var mat := glow_mat(tex("wave")).duplicate() as StandardMaterial3D
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = false
	mat.proximity_fade_enabled = true # 碰到地面淡掉，不切平
	mat.proximity_fade_distance = 0.7
	mat.albedo_color = Color(c.r * 1.6, c.g * 1.6, c.b * 1.6)
	var n := MeshInstance3D.new()
	n.mesh = q
	n.material_override = mat
	n.layers = 4
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	var dir := ((at - u.position) * Vector3(1, 0, 1)).normalized()
	n.position = at - dir * 0.3
	if dir != Vector3.ZERO:
		n.look_at(at + dir)
	n.scale = Vector3.ONE * 0.1
	var tw := create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector3.ONE * r, 0.28).set_delay(delay).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(n, "position", at + dir * r * 0.9, 0.28).set_delay(delay)
	tw.tween_property(mat, "albedo_color", Color.BLACK, 0.18).set_delay(delay + 0.12)
	tw.chain().tween_callback(n.queue_free)


func _slash(u: Unit, p: Vector3, color: Color, big := 1.0, tilt := INF, high := 0.95) -> void:
	if _arc == null:
		_arc = Shader.new()
		_arc.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled;
uniform vec3 color;
uniform float t = 0.0; // 0 起手 / 1 散掉
""" + Arena.NOISE_CODE + """
void fragment() {
	float along = clamp(UV.x, 0.0, 1.0);
	float deep = clamp(UV.y, 0.0, 1.0); // 0 刀尖那側 / 1 靠身體
	float head = t * 2.6; // 前緣先掃過去，後面拖著慢慢散
	float swept = smoothstep(head, head - 0.12, along) * smoothstep(head - 1.7, head - 0.1, along);
	float wide = pow(sin(along * PI), 0.6) * 0.95;
	float body = smoothstep(wide, 0.0, deep);
	float streak = fbm(vec2(along * 5.0 - t * 3.0, deep * 26.0));
	float edge = smoothstep(0.10, 0.02, deep) * smoothstep(0.0, 0.02, deep) * wide;
	float torn = smoothstep(t * 0.9 - 0.2, t * 0.9 + 0.25, streak + 0.25);
	vec3 c = color * body * body * (0.55 + 1.9 * smoothstep(0.35, 0.75, streak)) + mix(color, vec3(1.0), 0.7) * edge * 2.4;
	ALBEDO = c * swept * torn * (1.0 - t * t);
}
"""
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in 33:
		var k := i / 32.0
		var a := lerpf(-1.75, 1.75, k)
		for deep in [0.0, 1.0]:
			im.surface_set_uv(Vector2(k, deep))
			im.surface_add_vertex(Vector3(sin(a), 0, -cos(a)) * (1.0 - 0.5 * deep) + Vector3.UP * 0.12 * deep)
	im.surface_end()
	if tilt == INF: # 直劈的刀光是立著的，橫掃的是平的
		tilt = randf_range(-0.3, 0.3) if u.body._alt else randf_range(1.0, 1.35)
	for k in 2: # 後面跟一道較小的殘影
		var mat := ShaderMaterial.new()
		mat.shader = _arc
		mat.set_shader_parameter("color", Vector3(color.r, color.g, color.b) * (1.5 if k == 0 else 0.6))
		var n := MeshInstance3D.new()
		n.mesh = im
		n.material_override = mat
		n.layers = 4
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(n)
		n.position = u.position + Vector3.UP * high * u.size
		n.rotation = Vector3(0.15, atan2(u.position.x - p.x, u.position.z - p.z), tilt + 0.16 * k)
		n.scale = Vector3.ONE * (1.15 - 0.25 * k) * u.size * big
		var tw := create_tween().set_parallel()
		tw.tween_property(n, "scale", n.scale * 1.35, 0.3).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float): mat.set_shader_parameter("t", v), 0.12, 1.0, 0.3 + 0.06 * k)
		tw.chain().tween_callback(n.queue_free)


func cast(u: Unit, s: Dictionary, t: Unit, p: Vector3, hits: Array) -> void:
	var c: Color = Data.ELEMS[s.elem].color
	if s.has("tp"): # 傳送本身已經演過，剩落地衝擊
		if s.r > 0:
			ring(u.position, s.r, c)
			_erupt(_scatter(u.position, s.r, 12), "rock", 0.7, u.position)
			burst(u.position + Vector3.UP * 0.2, Color("cbb08a"), {"n": 40, "speed": 6.0, "spread": 80.0, "size": 0.5, "tex": "smoke", "mix": true, "hot": 1.0, "gravity": -2.0})
			shake(0.6)
			Sound.play("quake")
		return
	if s.has("weapon"):
		if Battle.is_ranged(s):
			await u.body.shoot().finished if u.weapon == "bow" else await u.body.chant().finished
			await _projectile(u, p + Vector3.UP * (0.95 * t.size if t else 0.5), s)
		else:
			await swing(u, p, s)
		if s.elem == "holy" and t:
			_pillar(t.position, 0.75 * t.size, 7.0, Color("c9973a"))
		return
	if s.has("item") and s.tgt == "ground":
		await u.body.strike().finished
		await _lob(u, p, c)
	elif s.has("dash") or s.has("surge"):
		Sound.play("buff")
		burst(u.position + Vector3.UP * 0.2, Color("ffe6a8"), {"n": 30, "speed": 5.0, "dir": Vector3.UP, "spread": 25.0, "gravity": -3.0, "size": 0.16, "tex": "star"})
		ring(u.position, 1.4, Color("ffe6a8"))
		sigil(u, s.icon, Color("ffc45a") if s.has("surge") else Color("8fe0d0"))
		return
	else:
		if s.tgt == "self" and s.r > 0 and s.elem == "phys":
			await u.body.strike(true).finished
		elif chain == 0:
			var rune := decal(u.position, 1.3, "rune", c, 2.5)
			var spin := create_tween().set_parallel()
			spin.tween_property(rune, "rotation:y", 2.0, 0.8)
			spin.tween_property(rune, "modulate:a", 0.0, 0.8).set_ease(Tween.EASE_IN)
			spin.tween_property(rune, "emission_energy", 0.0, 0.8)
			spin.chain().tween_callback(rune.queue_free)
			burst(u.position + Vector3.UP * 0.3, c, {"n": 22, "speed": 2.6, "dir": Vector3.UP, "spread": 35.0, "gravity": 1.0, "size": 0.18, "life": 0.7})
			Sound.play("cast")
			await u.body.chant().finished
	if s.has("line"):
		await _beam(u, battle.line_end(s, s.get("from", u.position), p), s, c)
	elif s.r > 0:
		await _area(u, s.get("from", u.position) if s.tgt == "self" else p, s, c)
	elif s.tgt == "foe":
		await _projectile(u, p + Vector3.UP * (0.95 * t.size if t else 0.5), s)
		if s.has("drain"):
			_siphon(p + Vector3.UP, u, Color("ff3a5a"))
	elif s.tgt == "self" and s.has("fx"):
		_aura(u, c if s.elem != "phys" else Color("ffc37a"))
		if s.id == "hide":
			burst(u.position + Vector3.UP * 0.8, Color(0.16, 0.14, 0.2, 0.9), {"n": 46, "speed": 2.6, "size": 1.3, "tex": "smoke", "mix": true, "hot": 1.0, "gravity": 0.3, "life": 1.3})
		if s.id in ["rage", "undying"]:
			shake(0.35)
			Sound.play("roar")
		else:
			Sound.play("buff")
	elif s.hp_cost > 0 and s.tgt == "self": # 獻血：血從身上抽出來，再收回掌心
		sigil(u, s.icon, Color("ff2f4a"))
		ring(u.position, 1.7, Color("d01f3a"), 0.7)
		burst(u.position + Vector3.UP * 1.1 * u.size, Color(0.6, 0.03, 0.06, 0.95), {"n": 34, "speed": 3.4, "size": 0.17, "life": 0.7, "gravity": -9.0, "mix": true, "hot": 1.0})
		for k in 3:
			_siphon(u.position + Vector3(cos(TAU * k / 3) * 1.7, 0.3, sin(TAU * k / 3) * 1.7), u, Color("ff3a5a"))
		Sound.play("dark")
	elif not s.has("heal"):
		for x in hits:
			_aura(x, c)
		Sound.play("buff")


func _aura(u: Unit, c: Color) -> void:
	ring(u.position, 1.5, c)
	burst(u.position + Vector3.UP * 0.1, c, {"n": 34, "speed": 3.2, "dir": Vector3.UP, "spread": 12.0, "gravity": 0.6, "size": 0.2, "life": 0.9, "box": true, "disc": 0.7})
	flash(u.position + Vector3.UP, c, 3.0, 5.0, 0.5)


func _projectile(u: Unit, to: Vector3, s: Dictionary) -> void:
	var c: Color = Data.ELEMS[s.elem].color
	var base: Vector3 = s.get("from", u.position)
	var from := base + Vector3.UP * 1.05 * u.size + (to - base).normalized() * 0.5
	var arrow := u.weapon == "bow" and s.has("weapon")
	var n: Node3D
	if arrow:
		n = _missile("arrow", c)
		Sound.play("arrow")
	else:
		n = _missile("ice", c) if s.elem == "cold" else _orb(c)
		var l := OmniLight3D.new()
		l.light_color = c
		l.light_energy = 2.0
		l.omni_range = 4.0
		n.add_child(l)
		Sound.play({"fire": "fire", "cold": "ice", "bolt": "zap", "dark": "dark", "holy": "holy"}.get(s.elem, "arrow"))
	var look := {"n": 60, "life": 0.35, "speed": 0.5, "gravity": 0.0, "size": 0.34 if not arrow else 0.08, "hot": 1.4 if arrow else 0.7, "loop": true}
	if not arrow: # 每種元素拖不同的尾巴
		look.merge({
			"fire": {"n": 70, "tex": "flame", "size": 0.75, "life": 0.4, "hot": 0.7},
			"dark": {"n": 46, "tex": "smoke", "size": 0.8, "life": 0.6, "hot": 0.35},
			"poison": {"n": 60, "size": 0.24, "life": 0.55, "speed": 1.6, "gravity": -7.0},
			"holy": {"n": 46, "tex": "star", "size": 0.5, "life": 0.5, "speed": 0.8},
			"bolt": {"n": 50, "tex": "star", "size": 0.42, "life": 0.28, "speed": 2.4},
			"cold": {"n": 50, "tex": "star", "size": 0.3, "life": 0.5, "speed": 0.9, "gravity": -1.5},
		}.get(s.elem, {}), true)
	var trail := particles(c if s.elem != "phys" else Color("fff0d0"), look)
	n.add_child(trail)
	n.position = from
	if from.distance_to(to) > 0.1:
		n.look_at(to)
	var tw := create_tween()
	var time := maxf(0.1, from.distance_to(to) / (34.0 if arrow else 24.0))
	if s.hits > 1 and not arrow: # 連發的飛彈左右繞出去再收攏
		var side: Vector3 = (to - from).normalized().cross(Vector3.UP) * [-1.6, 1.6, 0.0][chain % 3] + Vector3.UP * (0.5 + 0.5 * (chain % 3))
		tw.tween_method(func(k: float): n.position = from.lerp(to, k) + side * sin(k * PI), 0.0, 1.0, time * 1.3)
	else:
		tw.tween_property(n, "position", to, time)
	await tw.finished
	_let_go(trail)
	n.queue_free()
	if s.id == "rupture": # 體內的毒整個炸開
		ring(to, 1.9, c)
		burst(to, c, {"n": 60, "speed": 7.0, "size": 0.2, "gravity": -9.0})
		burst(to, Color(c, 0.75), {"n": 26, "speed": 3.0, "size": 1.3, "tex": "smoke", "mix": true, "hot": 0.8, "gravity": 0.6, "life": 0.9})
		shake(0.45)


## 飛行的法術彈：翻騰的能量球，外面一圈柔光
func _orb(c: Color) -> Node3D:
	if _ball == null:
		_ball = Shader.new()
		_ball.code = """
shader_type spatial;
render_mode unshaded, blend_mix, shadows_disabled; // 不用加亮混合：沙漠那種亮地面會把顏色洗掉
uniform vec3 color;
varying vec3 at;
""" + Arena.NOISE_CODE + """
void vertex() {
	at = VERTEX;
	VERTEX *= 1.0 + 0.22 * sin(TIME * 21.0 + VERTEX.y * 19.0 + VERTEX.x * 23.0);
}
void fragment() {
	float core = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float n = fbm(at.xy * 11.0 + vec2(TIME * 5.0, 9.0)) * 0.5 + fbm(at.zy * 11.0 + vec2(31.0, TIME * 6.0)) * 0.5;
	ALBEDO = color * color * (0.5 + 1.3 * smoothstep(0.4, 0.65, n)) + color * pow(core, 6.0) * 0.6;
	ALPHA = smoothstep(0.1, 0.55, core);
}
"""
	var mesh := SphereMesh.new()
	mesh.radius = 0.24
	mesh.height = 0.48
	var mat := ShaderMaterial.new()
	mat.shader = _ball
	mat.set_shader_parameter("color", Vector3(c.r, c.g, c.b))
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.layers = 4
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	var halo := Sprite3D.new()
	halo.texture = tex("dot")
	halo.pixel_size = 0.012
	halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	halo.modulate = Color(c, 0.3)
	halo.layers = 4
	n.add_child(halo)
	return n


## 投射物消失時，尾跡留在原地慢慢散掉
func _let_go(trail: GPUParticles3D) -> void:
	var at := trail.global_position
	trail.get_parent().remove_child(trail)
	add_child(trail)
	trail.position = at
	trail.emitting = false
	get_tree().create_timer(trail.lifetime + 0.1).timeout.connect(trail.queue_free)


func _lob(u: Unit, p: Vector3, c: Color) -> void:
	var ball := SphereMesh.new()
	ball.radius = 0.14
	ball.height = 0.28
	var n := _glow_mesh(ball, c, 2.0)
	var trail := particles(c, {"n": 30, "life": 0.35, "speed": 0.5, "gravity": 0.0, "size": 0.18, "loop": true})
	n.add_child(trail)
	var a := u.position + Vector3.UP * 1.4
	var h := 2.0 + a.distance_to(p) * 0.16
	var tw := create_tween()
	tw.tween_method(func(k): n.position = a.lerp(p, k) + Vector3.UP * sin(k * PI) * h, 0.0, 1.0, 0.45)
	await tw.finished
	_let_go(trail)
	n.queue_free()
	Sound.play("glass")
	burst(p + Vector3.UP * 0.2, c, {"n": 40, "speed": 5.0, "size": 0.25})


func _beam(u: Unit, end: Vector3, s: Dictionary, c: Color) -> void:
	var a: Vector3 = s.get("from", u.position) + Vector3.UP * 1.0
	var b := Vector3(end.x, a.y, end.z)
	if u.weapon == "bow":
		Sound.play("arrow")
	else:
		Sound.play({"cold": "ice", "holy": "holy", "dark": "dark"}.get(s.elem, "zap"))
	var len := a.distance_to(b)
	if s.elem == "cold": # 冰錐從地面一路刺出去
		var spots := []
		for i in int(len * 2.2):
			var k := (i + 0.5) / int(len * 2.2)
			spots.append([a.lerp(b, k) + Vector3(randf_range(-0.45, 0.45), 0, randf_range(-0.45, 0.45)) * s.line, k * 0.16])
		_erupt(spots, "ice", 1.25, a)
	var n := _column(len, s.line * (0.5 if s.elem != "cold" else 0.28), c, false)
	n.position = a.lerp(b, 0.5)
	n.look_at(b)
	n.rotate_object_local(Vector3.RIGHT, PI / 2)
	n.scale = Vector3(0.15, 1, 0.15)
	var tw := create_tween()
	tw.tween_property(n, "scale", Vector3.ONE, 0.07)
	tw.tween_interval(0.12)
	tw.tween_property(n, "scale", Vector3(0.02, 1, 0.02), 0.3).set_ease(Tween.EASE_IN)
	tw.tween_callback(n.queue_free)
	for i in int(len / 1.5):
		var at := a.lerp(b, (i + 0.5) / (len / 1.5))
		burst(at, c, {"n": 12, "speed": 2.6, "size": 0.2, "gravity": -1.0, "tex": "star" if s.elem in ["cold", "holy"] else "dot"})
	flash(a.lerp(b, 0.3), c, 5.0, 9.0)
	shake(0.35)
	await battle.pause(0.12)


func _area(u: Unit, at: Vector3, s: Dictionary, c: Color) -> void:
	var up := at + Vector3.UP * 0.3
	match s.id:
		"meteor", "starfall":
			var warn := decal(at, s.r, "rune", c, 3.0)
			var ball := SphereMesh.new()
			ball.radius = 1.1
			ball.height = 2.2
			var n := _glow_mesh(ball, Color(1.0, 0.4, 0.1, 0.22), 1.0)
			var lump := MeshInstance3D.new()
			lump.mesh = battle.arena._prop_mesh("rock1")
			lump.material_override = _stuff("magma")
			lump.scale = Vector3.ONE * 2.2
			n.add_child(lump)
			var trail := particles(c, {"n": 160, "life": 0.6, "speed": 2.0, "gravity": 0.0, "size": 2.2, "hot": 1.2, "tex": "flame", "loop": true})
			n.add_child(trail)
			n.position = at + Vector3(-11, 9, -3).rotated(Vector3.UP, battle.cam_yaw) # 從畫面側上方進來，看得到它逼近
			var glow := OmniLight3D.new() # 越近地面越亮
			glow.light_color = Color("ff7a2a")
			glow.omni_range = s.r * 2.2
			glow.light_energy = 0.0
			glow.position = at + Vector3.UP * 1.5
			add_child(glow)
			Sound.play("meteor")
			var tw := create_tween().set_parallel()
			tw.tween_property(n, "position", at, 0.75).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
			tw.tween_property(lump, "rotation", Vector3(5, 3, 2), 0.75)
			tw.tween_property(glow, "light_energy", 6.0, 0.75).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
			tw.tween_property(warn, "rotation:y", 1.2, 0.75)
			tw.tween_callback(shake.bind(0.3)).set_delay(0.45)
			await tw.finished
			_let_go(trail)
			n.queue_free()
			glow.queue_free()
			warn.queue_free()
			explosion(at, s.r, 1.5)
		"volley", "blizzard":
			var ice: bool = s.id == "blizzard"
			Sound.play("ice" if ice else "arrow")
			for i in 26:
				_falling(at + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).limit_length(1) * s.r, i * 0.018, c, ice)
			if ice:
				burst(at + Vector3.UP * 2.5, Color("dff4ff"), {"n": 220, "speed": 5.0, "size": 0.13, "gravity": -6.0, "life": 1.0, "burst": 0.2, "box": Vector3(s.r, 1.5, s.r), "tex": "star"})
			await battle.pause(0.5)
			if ice:
				_erupt(_scatter(at, s.r, 16), "ice", 1.0, at)
			ring(at, s.r, c)
			shake(0.4)
		"fireball", "blastarrow", "bomb", "hellfire", "torch":
			if s.id != "bomb":
				await _projectile(u, up, s)
			explosion(at, s.r)
		"firewall":
			ring(at, s.r, c)
			Sound.play("fire")
			burst(at, c, {"n": 70, "speed": 3.4, "dir": Vector3.UP, "spread": 8.0, "gravity": 1.0, "size": 1.7, "life": 0.7, "burst": 0.6, "hot": 0.5, "tex": "flame", "up": true, "box": true, "disc": s.r * 0.85})
			await battle.pause(0.15)
		"grasp":
			Sound.play("dark")
			_erupt(_scatter(at, s.r * 0.95, 13), "tentacle", 2.1, at)
			burst(at, c, {"n": 50, "speed": 1.6, "dir": Vector3.UP, "spread": 30.0, "gravity": 1.0, "size": 0.7, "life": 1.0, "hot": 0.7, "tex": "smoke", "box": true, "disc": s.r})
			var hole := decal(at, s.r, "rune", c, 3.0)
			var tw := create_tween().set_parallel()
			tw.tween_property(hole, "rotation:y", 5.0, 0.6)
			tw.tween_property(hole, "size", Vector3(0.4, 3, 0.4), 0.6).set_ease(Tween.EASE_IN)
			tw.chain().tween_callback(hole.queue_free)
			await battle.pause(0.3)
		"quake":
			Sound.play("quake")
			for k in 3:
				ring(at, s.r * (0.5 + 0.25 * k), Color("e0b070"), 0.4 + 0.12 * k)
			var spots := []
			for k in 26:
				var far := randf_range(0.25, 1.0)
				spots.append([at + Vector3(s.r * far, 0, 0).rotated(Vector3.UP, k * 2.4), far * 0.16])
			_erupt(spots, "rock", 0.9, at)
			burst(up, Color("b8996a"), {"n": 80, "speed": 7.0, "spread": 75.0, "size": 0.8, "tex": "smoke", "mix": true, "hot": 0.9, "gravity": -4.0})
			shake(0.9)
			await battle.pause(0.12)
		"whirl", "cyclone", "slam":
			Sound.play("swing")
			_sweep(at + Vector3.UP * 0.9 * u.size, s.r, c)
			create_tween().tween_property(u.body, "rotation:y", u.body.rotation.y + TAU, 0.32).set_ease(Tween.EASE_OUT)
			burst(up, Color("b8a78a"), {"n": 34, "speed": 5.0, "spread": 88.0, "size": 0.6, "tex": "smoke", "mix": true, "hot": 0.8, "gravity": 0.0})
			if s.id == "slam":
				_erupt(_scatter(at, s.r, 12), "rock", 0.7, at)
			shake(0.45)
		"wave", "roar", "taunt", "warcry", "packhunt":
			Sound.play("zap" if s.id == "wave" else "roar")
			ring(at, s.r, c)
			ring(at, s.r * 0.7, c, 0.6)
			burst(up, c, {"n": 50, "speed": 8.0, "spread": 90.0, "gravity": 0.0, "size": 0.22, "damp": 6.0})
			shake(0.45)
			await battle.pause(0.08)
		"fan": # 從手上呈扇形飛出去
			Sound.play("arrow")
			for i in 11:
				var goal: Vector3 = at + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).limit_length(1) * s.r + Vector3.UP * randf_range(0.2, 1.1)
				var n := _missile("knife", c)
				n.position = u.position + Vector3.UP * 1.1
				n.look_at(goal)
				n.hide()
				var tw := create_tween()
				tw.tween_interval(i * 0.015)
				tw.tween_callback(n.show)
				tw.tween_property(n, "position", goal, 0.17)
				tw.tween_callback(burst.bind(goal, Color("ffe6b0"), {"n": 5, "speed": 3.0, "size": 0.1}))
				tw.tween_callback(n.queue_free)
			await battle.pause(0.2)
		_:
			if s.tgt == "ground" and s.rng > 3:
				await _projectile(u, up, s)
			ring(at, s.r, c)
			flash(up, c, 4.0, s.r * 2.5)
			match s.elem:
				"poison": # 毒煙翻滾著往外湧
					burst(up, Color(c.darkened(0.15), 0.7), {"n": 60, "speed": s.r * 2.2, "spread": 88.0, "size": 1.7, "tex": "smoke", "mix": true, "hot": 0.8, "gravity": 0.4, "life": 1.1, "damp": 3.0})
				"dark": # 魂火從地面衝起來
					_pillar(at, s.r * 0.6, 4.0, c.darkened(0.6), 0.55)
					burst(at, c, {"n": 34, "speed": 6.0, "dir": Vector3.UP, "spread": 14.0, "gravity": 1.0, "size": 1.0, "life": 0.8, "tex": "ghost", "up": true, "hot": 0.35, "box": true, "disc": s.r * 0.85})
				"holy":
					_pillar(at, s.r * 0.7, 6.0, c.darkened(0.6), 0.8)
			burst(up, c, {"n": 70, "speed": s.r * 2.4, "spread": 85.0, "gravity": 0.5 if s.has("allies") else -2.0, "size": 0.3, "life": 0.8, "tex": "star" if s.elem == "holy" else "dot"})
			Sound.play({"poison": "gas", "dark": "dark", "holy": "holy"}.get(s.elem, "buff"))
			if s.n > 0 and not s.has("heal"):
				shake(0.45)


## 從天上落下、插在地上停一下的箭或冰錐
func _falling(at: Vector3, delay: float, c: Color, ice: bool) -> void:
	var goal: Vector3 = battle.arena.grounded(at) + Vector3.UP * 0.35
	var n := _missile("ice" if ice else "arrow", c)
	n.position = at + Vector3(-1.5, 8, 0)
	n.look_at(goal, Vector3.RIGHT)
	n.visible = false
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(n.show)
	tw.tween_property(n, "position", goal, 0.22)
	tw.tween_callback(func():
		n.get_node("streak").queue_free()
		burst(goal, c if ice else Color("cbb08a"), {"n": 7, "speed": 2.6, "size": 0.14 if ice else 0.35, "tex": "star" if ice else "smoke", "mix": not ice} if ice else {"n": 4, "speed": 1.4, "size": 0.4, "tex": "smoke", "mix": true, "hot": 0.9}))
	tw.tween_interval(randf_range(0.7, 1.2))
	tw.tween_property(n, "scale", Vector3.ONE * 0.01, 0.2)
	tw.tween_callback(n.queue_free)


## 飛行物：箭、飛刀、冰錐。尖端朝 -Z，後面拖一條光
func _missile(kind: String, c: Color) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var part := func(mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.material_override = mat
		m.position = at
		n.add_child(m)
		return m
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	if kind == "arrow":
		var shaft := BoxMesh.new()
		shaft.size = Vector3(0.035, 0.035, 0.85)
		part.call(shaft, _stuff("wood"), Vector3.ZERO)
		var fin := BoxMesh.new()
		fin.size = Vector3(0.15, 0.012, 0.2)
		part.call(fin, _stuff("feather"), Vector3(0, 0, 0.36))
		part.call(fin, _stuff("feather"), Vector3(0, 0, 0.36)).rotation.z = PI / 2
		cone.bottom_radius = 0.06
		cone.height = 0.18
		part.call(cone, _stuff("steel"), Vector3(0, 0, -0.5)).rotation.x = -PI / 2
	elif kind == "knife":
		var blade := PrismMesh.new()
		blade.size = Vector3(0.11, 0.42, 0.025)
		part.call(blade, _stuff("steel"), Vector3(0, 0, -0.12)).rotation.x = -PI / 2
		var grip := BoxMesh.new()
		grip.size = Vector3(0.045, 0.045, 0.16)
		part.call(grip, _stuff("wood"), Vector3(0, 0, 0.16))
	else:
		cone.bottom_radius = 0.17
		cone.height = 0.95
		cone.radial_segments = 6
		part.call(cone, _stuff("ice"), Vector3.ZERO).rotation.x = -PI / 2
	var tail := BoxMesh.new()
	tail.size = Vector3(0.05, 0.05, 1.9 if kind != "knife" else 0.6)
	var streak := _glow_mesh(tail, Color(c.r, c.g, c.b, 0.35), 1.3)
	streak.name = "streak"
	streak.reparent(n, false)
	streak.position = Vector3(0, 0, 1.3 if kind != "knife" else 0.55)
	return n


static func _stuff(kind: String) -> Material:
	if not _mat.has(kind):
		if kind == "magma":
			var lava := Shader.new()
			lava.code = """
shader_type spatial;
varying vec3 at;
""" + Arena.NOISE_CODE + """
void vertex() { at = VERTEX; }
void fragment() {
	float n = fbm(at.xy * 5.0 + 9.0) * 0.5 + fbm(at.zy * 5.0 + 31.0) * 0.5;
	float crack = smoothstep(0.07, 0.0, abs(n - 0.48));
	ALBEDO = vec3(0.09, 0.06, 0.05);
	ROUGHNESS = 1.0;
	EMISSION = vec3(3.5, 0.9, 0.12) * crack + vec3(0.9, 0.18, 0.02) * smoothstep(0.55, 0.75, n);
}
"""
			var hot := ShaderMaterial.new()
			hot.shader = lava
			_mat[kind] = hot
		elif kind == "tentacle":
			var sh := Shader.new()
			sh.code = """
shader_type spatial;
render_mode cull_disabled;
varying float up;
void vertex() {
	up = VERTEX.y + 0.5; // 網格高 1 公尺，根部在 0
	float id = dot(NODE_POSITION_WORLD.xz, vec2(3.1, 5.7));
	float bend = up * up;
	VERTEX.x += (sin(TIME * 5.0 + up * 4.0 + id) * 0.32 + 0.25) * bend;
	VERTEX.z += cos(TIME * 4.2 + up * 3.5 + id) * 0.32 * bend;
}
void fragment() {
	float rim = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	ALBEDO = vec3(0.07, 0.02, 0.11);
	ROUGHNESS = 0.25;
	EMISSION = vec3(0.62, 0.16, 0.95) * (rim * 1.5 + smoothstep(0.75, 1.0, fract(up * 6.0 - TIME * 1.2)) * 0.5);
}
"""
			var t := ShaderMaterial.new()
			t.shader = sh
			_mat[kind] = t
		else:
			var m := StandardMaterial3D.new()
			m.albedo_color = {"wood": Color("7a5a38"), "feather": Color("c8412f"), "steel": Color("c9d0dc"), "ice": Color(0.62, 0.88, 1.0), "rock": Color("6d5e4e")}[kind]
			m.metallic = 0.85 if kind == "steel" else 0.0
			m.roughness = {"steel": 0.3, "ice": 0.08}.get(kind, 0.95)
			if kind == "ice":
				m.emission_enabled = true
				m.emission = Color("3fa8e0")
				m.emission_energy_multiplier = 0.45
				m.rim_enabled = true
				m.rim = 1.0
			_mat[kind] = m
	return _mat[kind]


## 範圍內平均散開的點，附上由內往外的延遲
func _scatter(at: Vector3, r: float, count: int) -> Array:
	var out := []
	for i in count:
		var far := sqrt((i + 0.6) / count)
		out.append([at + Vector3(r * far, 0, 0).rotated(Vector3.UP, i * 2.4 + randf() * 0.5), far * 0.12])
	return out


## 從地面竄出來的東西：冰柱、岩塊、觸手。spots 每項是 [位置, 延遲]
func _erupt(spots: Array, kind: String, high: float, from: Vector3) -> void:
	for o in spots:
		var m := CylinderMesh.new()
		m.height = 1.0
		m.top_radius = 0.0 if kind != "rock" else 0.12
		m.bottom_radius = {"ice": 0.19, "rock": 0.34, "tentacle": 0.15}[kind]
		m.radial_segments = 12 if kind == "tentacle" else 5
		m.rings = 14 if kind == "tentacle" else 1
		var n := MeshInstance3D.new()
		n.mesh = m
		n.material_override = _stuff(kind)
		var root := Node3D.new()
		add_child(root)
		root.add_child(n)
		n.position.y = 0.5
		root.position = battle.arena.grounded(o[0]) - Vector3.UP * 0.05
		var out: Vector3 = (o[0] - from) * Vector3(1, 0, 1)
		if out.length() > 0.1 and kind != "tentacle": # 往外斜
			root.rotate(out.normalized().cross(Vector3.DOWN).normalized(), randf_range(0.15, 0.55))
		root.rotate_object_local(Vector3.UP, randf() * TAU)
		var size := randf_range(0.6, 1.2)
		var full := Vector3(size, high * size, size)
		root.scale = Vector3(size, 0.02, size)
		var tw := create_tween()
		tw.tween_interval(o[1])
		tw.tween_property(root, "scale", full, 0.12 if kind != "tentacle" else 0.25).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tw.tween_interval(randf_range(0.5, 0.8))
		tw.tween_property(root, "scale", Vector3(size, 0.02, size), 0.35).set_ease(Tween.EASE_IN)
		tw.tween_callback(root.queue_free)


## 流動的能量柱。fade 為真時往上淡出，用在從天而降的光
func _column(len: float, r: float, c: Color, fade: bool) -> MeshInstance3D:
	if _flow == null:
		_flow = Shader.new()
		_flow.code = """
shader_type spatial;
render_mode unshaded, blend_add, shadows_disabled, cull_back;
uniform vec3 color;
uniform float len = 4.0;
uniform float r = 0.5;
uniform float fade = 0.0;
uniform float life = 1.0;
varying vec3 at;
""" + Arena.NOISE_CODE + """
void vertex() { at = VERTEX; }
void fragment() {
	float along = at.y / len + 0.5;
	float n = (fbm(vec2(at.x / r * 1.6, at.y * 1.3 - TIME * 9.0) + 20.0) + fbm(vec2(at.z / r * 1.6, at.y * 1.3 - TIME * 11.0) + 47.0)) * 0.5;
	float core = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float body = smoothstep(0.38, 0.72, n + core * 0.22) * core;
	vec3 c = color * body * 1.7 + color * 0.28 * core + mix(color, vec3(1.0), 0.6) * pow(core, 9.0) * 1.5 * (1.0 - fade * 0.7);
	float ends = fade > 0.5 ? smoothstep(1.0, 0.15, along) : smoothstep(0.0, 0.06, along) * smoothstep(1.0, 0.9, along);
	ALBEDO = c * ends * life;
}
"""
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = len
	m.cap_top = false
	m.cap_bottom = false
	m.radial_segments = 32
	var mat := ShaderMaterial.new()
	mat.shader = _flow
	for k in [["color", Vector3(c.r, c.g, c.b)], ["len", len], ["r", r], ["fade", float(fade)]]:
		mat.set_shader_parameter(k[0], k[1])
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.layers = 4
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


## 罩住一個人的光柱：治療、神聖懲擊、召喚
func _pillar(at: Vector3, r: float, high: float, c: Color, time := 0.7) -> void:
	var n := _column(high, r, c, true)
	n.position = at + Vector3.UP * high / 2
	n.scale = Vector3(0.1, 1, 0.1)
	var tw := create_tween()
	tw.tween_property(n, "scale", Vector3.ONE, 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): n.material_override.set_shader_parameter("life", v), 1.0, 0.0, time)
	tw.tween_callback(n.queue_free)


## 繞身一圈的刀光
func _sweep(at: Vector3, r: float, c: Color) -> void:
	if _spin == null:
		_spin = Shader.new()
		_spin.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled;
uniform vec3 color;
uniform float turn = 0.0;
uniform float life = 1.0;
""" + Arena.NOISE_CODE + """
void fragment() {
	vec2 v = UV * 2.0 - 1.0;
	float d = length(v);
	float back = fract(turn - atan(v.y, v.x) / TAU); // 離刀尖多遠：0 就在刀尖
	back = fract(back + (1.0 - d) * 0.16); // 前緣是彎的刀形，不是一條直切線
	float edge = pow(1.0 - back, 2.2) * step(back, turn) * smoothstep(0.0, 0.035, back);
	float lines = 0.45 + 0.75 * noise(vec2(d * 34.0, back * 5.0));
	float band = smoothstep(0.38, 0.9, d) * smoothstep(1.0, 0.95, d);
	ALBEDO = (color * 1.3 * lines + vec3(1.2) * smoothstep(0.88, 0.95, d)) * band * edge * life;
}
"""
	var m := PlaneMesh.new()
	m.size = Vector2.ONE * r * 2.1
	var mat := ShaderMaterial.new()
	mat.shader = _spin
	mat.set_shader_parameter("color", Vector3(c.r, c.g, c.b))
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.layers = 4
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.position = at
	n.rotation.y = randf() * TAU
	add_child(n)
	var tw := create_tween().set_parallel()
	tw.tween_method(func(v: float): mat.set_shader_parameter("turn", v), 0.1, 1.6, 0.42).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): mat.set_shader_parameter("life", v), 1.0, 0.0, 0.18).set_delay(0.28)
	tw.chain().tween_callback(n.queue_free)


## 生命被抽回施法者身上
func _siphon(from: Vector3, u: Unit, c: Color) -> void:
	for i in 7:
		var p := particles(c, {"n": 26, "life": 0.3, "speed": 0.3, "gravity": 0.0, "size": 0.24, "loop": true})
		add_child(p)
		p.position = from
		var side := Vector3(randf_range(-1.6, 1.6), randf_range(0.4, 1.8), randf_range(-1.0, 1.0))
		var tw := create_tween()
		tw.tween_interval(i * 0.05)
		tw.tween_method(func(k: float): p.position = from.lerp(u.position + Vector3.UP * 1.1, k) + side * sin(k * PI), 0.0, 1.0, 0.5).set_ease(Tween.EASE_IN)
		tw.tween_callback(func(): p.emitting = false)
		tw.tween_interval(0.35)
		tw.tween_callback(p.queue_free)


func explosion(at: Vector3, r: float, power := 1.0) -> void:
	var up := at + Vector3.UP * 0.5
	Sound.play("explosion", 0.0, up)
	flash(up, Color("ff9a4a"), 7.0 * power, r * 3.5, 0.5)
	ring(at, r * 1.15, Color("ffb468"), 0.4)
	burst(up, Color("ff7a2a"), {"n": int(70 * power), "speed": r * 2.6, "size": r * 0.3, "life": 0.55, "gravity": 2.0, "damp": 5.0})
	burst(up, Color("ffd890"), {"n": int(60 * power), "speed": r * 5.0, "size": 0.12, "life": 0.9, "gravity": -9.0})
	burst(up, Color(0.16, 0.13, 0.12, 0.75), {"n": 26, "speed": r * 1.5, "size": r * 0.7, "life": 1.5, "gravity": 1.6, "tex": "smoke", "mix": true, "hot": 1.0, "damp": 2.5})
	var core := SphereMesh.new()
	core.radius = 1.0
	core.height = 2.0
	core.radial_segments = 48
	core.rings = 24
	if _blast == null:
		_blast = Shader.new()
		_blast.code = """
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_back;
uniform float age = 0.0;
varying vec3 at;
""" + Arena.NOISE_CODE + """
float churn(vec3 p) { return (fbm(p.xy + vec2(p.z, -age * 2.0) + 30.0) + fbm(p.zy + vec2(-p.x, -age * 2.0) + 45.0)) * 0.5; }
void vertex() {
	at = VERTEX;
	VERTEX *= 0.72 + churn(VERTEX * 1.7) * 0.75;
}
void fragment() {
	float n = churn(at * 2.6);
	float h = (n - 0.18) * 1.9 - age * 1.15; // 先冷的地方變成煙，再破洞消失
	if (h < 0.0) { discard; }
	vec3 c = mix(vec3(0.05, 0.03, 0.025), vec3(0.85, 0.12, 0.015), smoothstep(0.05, 0.3, h));
	c = mix(c, vec3(1.7, 0.55, 0.08), smoothstep(0.3, 0.55, h));
	c = mix(c, vec3(2.6, 1.6, 0.6), smoothstep(0.58, 0.85, h));
	ALBEDO = c * mix(0.55, 1.15, clamp(dot(NORMAL, VIEW), 0.0, 1.0));
}
"""
	var skin := ShaderMaterial.new()
	skin.shader = _blast
	var n := MeshInstance3D.new()
	n.mesh = core
	n.material_override = skin
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.position = up
	n.rotation.y = randf() * TAU
	n.scale = Vector3.ONE * 0.2
	add_child(n)
	var tw := create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector3(r, r * 0.8, r) * 0.82, 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(n, "position:y", up.y + r * 0.35, 0.75)
	tw.tween_method(func(v: float): skin.set_shader_parameter("age", v), 0.0, 1.0, 0.75)
	tw.chain().tween_callback(n.queue_free)
	var scorch := decal(at, r * 0.72, "blob", Color(0.05, 0.04, 0.04, 0.6), 0.0)
	scorch.rotation.y = randf() * TAU
	var fade := create_tween()
	fade.tween_interval(6.0)
	fade.tween_property(scorch, "modulate:a", 0.0, 4.0)
	fade.tween_callback(scorch.queue_free)
	shake(0.75 * power)


# ---------- 命中與狀態 ----------

func impact(x: Unit, elem: String, crit: bool) -> void:
	var c: Color = Data.ELEMS[elem].color
	var at := x.position + Vector3.UP * 0.95 * x.size
	if elem == "phys":
		burst(at, Color("ffdf9a"), {"n": 16, "speed": 7.0, "size": 0.12, "life": 0.35})
		var made: String = STUFF.get(x.cls, "flesh")
		match made:
			"metal":
				burst(at, Color("fff0b0"), {"n": 26, "speed": 9.0, "size": 0.08, "life": 0.4, "gravity": -14.0})
				flash(at, Color("ffe0a0"), 2.0, 2.5, 0.12)
			"bone": burst(at, Color("e8dcc0"), {"n": 14, "speed": 4.5, "size": 0.13, "life": 0.6, "gravity": -13.0, "mix": true, "hot": 1.0})
			"wood": burst(at, Color("8a5a30"), {"n": 16, "speed": 4.5, "size": 0.14, "life": 0.6, "gravity": -13.0, "mix": true, "hot": 1.0})
			"ghost": burst(at, Color("9fdcff"), {"n": 16, "speed": 2.0, "size": 0.4, "life": 0.7, "gravity": 0.8, "tex": "smoke"})
		if made in ["flesh", "metal"]:
			var blood: Color = BLOOD.get(x.cls, Color("7a0d0a"))
			burst(at, Color(blood, 0.95), {"n": 24 if crit else 14, "speed": 5.5 if crit else 4.0, "size": 0.16, "life": 0.55, "gravity": -12.0, "mix": true, "hot": 1.0})
			_stain(x, blood, 0.95 if crit else randf_range(0.4, 0.65))
		Sound.play("hit" if made == "flesh" else "hit_" + made, 0.0, at)
		if crit:
			Sound.play("crit", 0.0, at)
	else:
		burst(at, c, {"n": 26, "speed": 5.0, "size": 0.24, "tex": "star" if elem in ["holy", "cold", "bolt"] else "dot"})
		flash(at, c, 3.0, 4.0, 0.25)
		Sound.play({"fire": "fire", "cold": "ice", "bolt": "zap", "poison": "gas", "holy": "holy", "dark": "dark"}[elem], -4.0, at)
		if crit:
			Sound.play("crit", 0.0, at)
	if crit:
		var n := _glow_mesh(QuadMesh.new(), Color(1, 0.86, 0.5), 2.2)
		n.material_override.albedo_texture = tex("star")
		n.material_override.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		n.material_override.billboard_keep_scale = true
		n.position = at
		var tw := create_tween().set_parallel()
		tw.tween_property(n, "scale", Vector3.ONE * 5.0, 0.18).set_ease(Tween.EASE_OUT)
		tw.tween_property(n.material_override, "albedo_color:a", 0.0, 0.3)
		tw.chain().tween_callback(n.queue_free)
		shake(0.6)
		_hitstop(0.09)
	else:
		shake(0.2)


## 打在地上的血跡：往受力的方向噴出去，太多時最舊的先淡掉
func _stain(x: Unit, blood: Color, r: float) -> void:
	var from: Vector3 = battle.active.position if battle.active and battle.active != x else x.position
	var push := Vector3(x.position.x - from.x, 0, x.position.z - from.z).normalized() * (0.35 + r * 0.9)
	var d := decal(battle.arena.grounded(x.position + push), 0.05, "splat", Color(blood.darkened(0.35), 0.8), 0.0)
	d.rotation.y = randf() * TAU
	d.sorting_offset = -5.0 # 壓在範圍圈和腳下圓圈底下
	d.create_tween().tween_property(d, "size", Vector3(r * 2, 3.0, r * 2), 0.18).set_ease(Tween.EASE_OUT)
	_stains.append(d)
	if _stains.size() > (28 if Settings.quality > 0 else 10):
		var old: Decal = _stains.pop_front()
		var tw := old.create_tween()
		tw.tween_property(old, "modulate:a", 0.0, 1.5)
		tw.tween_callback(old.queue_free)


func miss(x: Unit) -> void:
	if STUFF.get(x.cls) == "metal": # 盔甲把攻擊彈開
		var at := x.position + Vector3.UP * 1.1 * x.size
		Sound.play("parry", 0.0, at)
		burst(at, Color("fff0b0"), {"n": 14, "speed": 7.0, "size": 0.07, "life": 0.3, "gravity": -10.0})
	else:
		Sound.play("miss", 0.0, x.position)
	var side := create_tween()
	side.tween_property(x.body, "position:x", 0.35, 0.08)
	side.tween_property(x.body, "position:x", 0.0, 0.16)


func status(x: Unit, id: String) -> void:
	x.body.refresh(x)
	var c: Color = {"poison": Color("9be04a"), "burn": Color("ff7a2a"), "slow": Color("7fd4ff"), "rooted": Color("7fd4ff"), "stun": Color("ffe27a"),
		"hex": Color("c063e8"), "fear": Color("a57ad8"), "rout": Color("ffd27a"), "hidden": Color("5a4a80"),
		"rage": Color("ff4a2e"), "taunt": Color("ff7a3a"), "guard": Color("7ab8ff"), "haste": Color("ffb03a"), "undying": Color("ff5a7a"), "regen": Color("7fe08a"), "mark": Color("ff5a4a"), "sunder": Color("c79a6a"), "open": Color("ff7a5a"),
		"endure": Color("9fd0ff"), "zest": Color("ffd24a"), "quick": Color("8fe0d0"), "barbs": Color("9bd05a"), "fervor": Color("ff4a2e"), "disengage": Color("8fe0d0")}.get(id, Color("ffe6a8"))
	burst(x.position + Vector3.UP * 1.1 * x.size, c, {"n": 18, "speed": 2.2, "size": 0.2, "gravity": 0.8, "life": 0.8, "tex": "smoke" if id == "hidden" else "star"})
	if not Look.STATUS_ICON.has(id):
		return
	var bad: bool = Data.STATUS[id].has("bad")
	sigil(x, Look.STATUS_ICON[id], c if id != "hidden" else Color("9a86d8"), bad)
	if bad: # 詛咒往腳下收緊
		var seal := decal(x.position, 2.0, "rune", c, 2.0)
		var tw := create_tween().set_parallel()
		tw.tween_property(seal, "size", Vector3(1.7 * x.size, 3, 1.7 * x.size), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(seal, "rotation:y", -1.6, 0.9).set_ease(Tween.EASE_OUT)
		tw.tween_property(seal, "modulate:a", 0.0, 0.5).set_delay(0.45)
		tw.tween_property(seal, "emission_energy", 0.0, 0.5).set_delay(0.45)
		tw.chain().tween_callback(seal.queue_free)


## 身上浮出的發光圖騰：增益往上升，詛咒由大到小蓋下來
func sigil(x: Unit, icon: String, c: Color, stamp := false) -> void:
	if _sigil == null:
		_sigil = Shader.new()
		_sigil.code = """
shader_type spatial;
render_mode unshaded, depth_test_disabled, shadows_disabled, blend_mix, cull_disabled;
uniform sampler2D icon : filter_linear;
uniform vec3 tint : source_color;
uniform float show = 0.0; // 0→1 由下往上顯現
uniform float fade = 1.0;
void vertex() { // 永遠面向鏡頭，保留縮放
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0]), INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1]), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
float shape(vec2 p) {
	p = (p - 0.5) * 1.7 + 0.5; // 四周留空間給光暈
	return p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0 ? 0.0 : texture(icon, p).a;
}
void fragment() {
	float a = shape(UV);
	float halo = 0.0;
	float inner = 1.0;
	for (int i = 0; i < 12; i++) {
		vec2 d = vec2(cos(float(i) * 0.5236), sin(float(i) * 0.5236));
		halo += shape(UV + d * 0.035) * 0.55 + shape(UV + d * 0.075) * 0.3 + shape(UV + d * 0.12) * 0.15;
		inner = min(inner, shape(UV + d * 0.014));
	}
	halo /= 12.0;
	float rim = a * (1.0 - inner); // 邊緣較亮，中間較透
	float top = 1.0 - UV.y;
	float cut = smoothstep(show * 1.3 - 0.25, show * 1.3 - 0.3, top);
	float line = smoothstep(0.06, 0.0, abs(top - (show * 1.3 - 0.28))) * a;
	ALBEDO = mix(tint * 0.35, tint * mix(0.75, 1.5, top), a) + tint * (rim * 1.1 + line * 2.0);
	ALPHA = clamp((a * mix(0.5, 0.75, top) + rim * 0.5 + halo * 0.5 * (1.0 - a) + line) * cut * fade, 0.0, 1.0);
}
"""
	var m := ShaderMaterial.new()
	m.shader = _sigil
	m.render_priority = 2
	m.set_shader_parameter("icon", Look.icon(icon))
	m.set_shader_parameter("tint", c)
	var n := MeshInstance3D.new()
	n.mesh = QuadMesh.new()
	n.mesh.size = Vector2.ONE * 1.55 * x.size
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.layers = 4
	n.position = x.position + Vector3.UP * (1.9 if stamp else 1.0) * x.size
	n.scale = Vector3.ONE * (1.7 if stamp else 0.7)
	add_child(n)
	var tw := create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_CUBIC if stamp else Tween.TRANS_BACK).set_ease(Tween.EASE_IN if stamp else Tween.EASE_OUT)
	tw.tween_method(func(k): m.set_shader_parameter("show", k), 0.7 if stamp else 0.0, 1.0, 0.3)
	tw.tween_property(n, "position:y", x.position.y + (1.3 if stamp else 2.0) * x.size, 0.9 if not stamp else 0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_method(func(k): m.set_shader_parameter("fade", k), 1.0, 0.0, 0.4).set_delay(0.65)
	tw.chain().tween_callback(n.queue_free)


func heal(x: Unit) -> void:
	x.body.refresh(x)
	Sound.play("heal")
	ring(x.position, 1.2, Color("8df0a0"), 0.6)
	_pillar(x.position, 0.75 * x.size, 3.6, Color("5fe08a"), 0.8)
	burst(x.position + Vector3.UP * 0.1, Color("8df0a0"), {"n": 26, "speed": 2.4, "dir": Vector3.UP, "spread": 10.0, "gravity": 0.5, "size": 0.22, "life": 1.0, "tex": "star", "box": true, "disc": 0.6})


func slide(x: Unit, from: Vector3) -> void:
	var back := x.to_local(from)
	x.body.position = back
	var tw := create_tween()
	tw.tween_property(x.body, "position", Vector3.ZERO, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	burst(from + Vector3.UP * 0.1, Color("c9ae86"), {"n": 14, "speed": 2.5, "size": 0.5, "tex": "smoke", "mix": true, "hot": 0.9, "gravity": 0.3})


func enrage(x: Unit) -> void:
	x.body.refresh(x)
	Sound.play("roar")
	shake(1.0)
	for k in 3:
		ring(x.position, 2.5 + k * 1.5, Color("ff4a2a"), 0.5 + k * 0.15)
	burst(x.position + Vector3.UP, Color("ff4a2a"), {"n": 90, "speed": 8.0, "size": 0.35, "gravity": 1.0, "life": 0.9})
	flash(x.position + Vector3.UP * 1.5, Color("ff3a1a"), 8.0, 12.0, 0.8)


## 首領第二階段：先聚氣，再爆發
func phase(x: Unit) -> void:
	var c: Color = {"ogre": Color("ffb060"), "demon": Color("ff5a1a"), "lich": Color("a85af0"), "minotaur": Color("e0a070"), "drake": Color("8fe0ff"),
		"matron": Color("a8d84a"), "warlord": Color("ff6a3a"), "archmage": Color("7fa8ff"), "reaper": Color("9a7ae0"), "champion": Color("ffd24a")}[x.cls]
	var at := x.position + Vector3.UP * 1.2 * x.size
	Sound.play("cast")
	ring(x.position, 3.2, c, 0.9, "rune")
	burst(at, c, {"n": 70, "speed": 3.0, "size": 0.3, "gravity": 2.0, "life": 0.8, "burst": 0.2, "box": true, "disc": 1.6})
	await x.body.chant().finished
	Sound.play("roar")
	Sound.play({"demon": "explosion", "lich": "dark", "drake": "ice", "matron": "gas", "archmage": "zap", "reaper": "dark", "champion": "holy"}.get(x.cls, "quake"))
	for k in 3:
		ring(x.position, 3.0 + k * 2.0, c, 0.5 + k * 0.18)
	flash(at, c, 9.0, 14.0, 0.8)
	burst(at, c, {"n": 120, "speed": 10.0, "size": 0.34, "gravity": -3.0, "life": 0.9, "tex": "star" if x.cls == "drake" else "dot"})
	burst(x.position + Vector3.UP * 0.2, Color("a08a70"), {"n": 60, "speed": 8.0, "spread": 85.0, "size": 0.9, "tex": "smoke", "mix": true, "hot": 0.9, "gravity": 0.2, "life": 1.1})
	if x.cls == "drake":
		burst(battle.arena.grounded(Vector3.ZERO) + Vector3.UP * 6.0, Color("e8f6ff"), {"n": 500, "speed": 5.0, "size": 0.16, "gravity": -5.0, "life": 1.8, "burst": 0.1, "box": Vector3(12, 1, 12)})
	shake(1.2)


## 兩點之間的鋸齒閃電
func arc(a: Vector3, b: Vector3, c: Color) -> void:
	Sound.play("zap")
	var side := (b - a).cross(Vector3.UP).normalized()
	for k in 3:
		var im := ImmediateMesh.new()
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for i in 13:
			var f := i / 12.0
			var wild := sin(f * PI) * 0.45
			var p := a.lerp(b, f) + side * randf_range(-wild, wild) + Vector3.UP * randf_range(-wild, wild)
			var w := Vector3.UP * (0.07 if k == 0 else 0.03)
			im.surface_add_vertex(p + w)
			im.surface_add_vertex(p - w)
		im.surface_end()
		var n := _glow_mesh(im, c, 4.0)
		var tw := create_tween()
		tw.tween_interval(0.05 * k)
		tw.tween_property(n.material_override, "albedo_color:a", 0.0, 0.28)
		tw.tween_callback(n.queue_free)
	flash(a.lerp(b, 0.5), c, 5.0, 8.0)


func death(x: Unit) -> void:
	Sound.play("death" if x.team != 2 else "hit_wood", 0.0, x.position)
	if STUFF.get(x.cls, "flesh") == "flesh":
		_stain(x, BLOOD.get(x.cls, Color("7a0d0a")), 1.0 * x.size)
	x.find_children("*", "CollisionShape3D", true, false)[0].set_deferred("disabled", true)
	var tw := create_tween()
	tw.tween_interval(0.35 if x.team != 2 else 0.0)
	tw.tween_callback(func(): # 人是往後倒的，灰燼要從躺著的身體上飄起來
		var at := x.position + Vector3.UP * 0.35 + (x.basis.z * 0.8 * x.size if x.body.arm_r else Vector3.ZERO)
		burst(at, Color("ff8a3c"), {"n": 60, "speed": 0.9, "dir": Vector3.UP, "spread": 35.0, "size": 0.09, "gravity": 1.8, "life": 1.3, "burst": 0.75, "box": true, "disc": 0.75 * x.size, "hot": 1.6})
		burst(at, Color(0.16, 0.13, 0.13, 0.55), {"n": 12, "speed": 0.7, "dir": Vector3.UP, "spread": 30.0, "size": 0.8, "gravity": 0.6, "life": 1.3, "burst": 0.6, "box": true, "disc": 0.6 * x.size, "mix": true, "tex": "smoke"}))
	tw.tween_callback(func(): x.body.dissolve(0.9 if x.team != 2 else 0.2))
	tw.tween_interval(1.0)
	tw.tween_callback(x.hide)


func dash(u: Unit, to: Vector3, s: Dictionary) -> void:
	Sound.play("whoosh")
	var c: Color = Data.ELEMS[s.elem].color
	var trail := particles(c, {"n": 70, "life": 0.45, "speed": 0.8, "gravity": 0.0, "size": 0.5, "loop": true})
	u.add_child(trail)
	trail.position.y = 0.9
	var from := u.position
	var tw := create_tween()
	tw.tween_method(func(k): u.position = battle.arena.grounded(from.lerp(to, k)) + Vector3.UP * sin(k * PI) * 0.8, 0.0, 1.0, 0.22)
	await tw.finished
	_let_go(trail)


func teleport(u: Unit, to: Vector3, s: Dictionary) -> void:
	var c: Color = Data.ELEMS[s.elem].color
	if s.n > 0: # 躍擊
		Sound.play("whoosh")
		var from := u.position
		var tw := create_tween()
		tw.tween_method(func(k): u.position = from.lerp(to, k) + Vector3.UP * sin(k * PI) * 3.5, 0.0, 1.0, 0.45)
		await tw.finished
		return
	Sound.play("blink")
	for at in [u.position, to]:
		burst(at + Vector3.UP * 0.8, c, {"n": 50, "speed": 3.5, "size": 0.35, "gravity": 0.0, "life": 0.6})
		ring(at, 1.2, c)
	var tw := create_tween()
	tw.tween_property(u.body, "scale", Vector3(0.05, 1.8, 0.05), 0.12)
	await tw.finished
	u.position = to
	create_tween().tween_property(u.body, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func summon(at: Vector3, x: Unit) -> void:
	var c: Color = Color("c063e8") if x.cls != "packwolf" else Color("9be08a")
	Sound.play("dark")
	ring(at, 1.6, c, 0.7, "rune")
	_pillar(at, 0.8, 4.5, c, 0.7)
	burst(at, c, {"n": 60, "speed": 4.5, "dir": Vector3.UP, "spread": 15.0, "gravity": 0.0, "size": 0.35, "life": 0.8, "box": true, "disc": 0.6})
	x.body.scale = Vector3.ONE * 0.05
	create_tween().tween_property(x.body, "scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 火圈賽的火圈：縮小時換一圈新的
var _ring: Node3D

func fire_ring(r: float) -> void:
	if _ring:
		fade_surface(_ring)
	_ring = Node3D.new()
	add_child(_ring)
	var hoop := TorusMesh.new()
	hoop.inner_radius = r - 0.12
	hoop.outer_radius = r + 0.12
	hoop.rings = 96
	var line := _glow_mesh(hoop, Color("ff6a1f"), 2.2)
	line.reparent(_ring, false)
	line.position.y = 0.05
	line.scale.y = 0.3
	var fire := particles(Color("ff5a18"), {"hot": 1.0, "tex": "flame", "up": true, "n": int(r * 20), "life": 0.75, "speed": 1.3, "dir": Vector3.UP, "spread": 8.0, "gravity": 1.2, "size": 1.1, "loop": true, "box": true, "disc": r + 0.2, "damp": 0.1})
	fire.process_material.emission_ring_inner_radius = r - 0.2
	fire.visibility_aabb = AABB(Vector3(-r, -1, -r) * 1.2, Vector3(r * 2, 4, r * 2) * 1.2)
	_ring.add_child(fire)


## 下回合會落雷的記號
func strike_mark(at: Vector3) -> Node3D:
	var x := decal(at, Battle.STRIKE_R, "rune", Color(0.75, 0.8, 1.0, 0.95), 2.0)
	var tw := x.create_tween().set_loops()
	tw.tween_property(x, "emission_energy", 0.5, 0.5)
	tw.tween_property(x, "emission_energy", 2.6, 0.5)
	return x


func strike(at: Vector3) -> void:
	arc(at + Vector3(randf_range(-2, 2), 14, -2), at, Color("bcd0ff"))
	ring(at, 2.6, Color("bcd0ff"))
	flash(at + Vector3.UP, Color("cfe0ff"), 10.0, 14.0, 0.4)
	burst(at + Vector3.UP * 0.2, Color("bcd0ff"), {"n": 40, "speed": 6.0, "size": 0.24, "tex": "star"})
	shake(0.5)


# ---------- 地面效果 ----------

func surface(sf: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.position = sf.pos
	add_child(root)
	var look: Array = {"fire": ["blob", Color(0.16, 0.05, 0.02, 0.95), 0.0], "oil": ["blob", Color(0.05, 0.035, 0.02, 0.93), 0.0], "poison": ["blob", Color(0.35, 0.6, 0.12, 0.6), 0.5],
		"ice": ["cracks", Color(0.72, 0.92, 1.0, 0.9), 0.35], "mire": ["mire", Color(0.42, 0.23, 0.08, 0.95), 0.0], "holy": ["rune", Color(1.0, 0.86, 0.45, 0.95), 2.0]}[sf.id]
	var x := decal(Vector3.ZERO, sf.r, look[0], look[1], look[2])
	x.reparent(root, false)
	x.rotation.y = randf() * TAU
	x.size.y = 1.6
	if sf.id == "oil":
		x.texture_orm = _gloss()
	var area: float = sf.r * sf.r
	match sf.id:
		"fire":
			root.add_child(particles(Color("ff5a18"), {"hot": 1.0, "tex": "flame", "up": true, "n": int(area * 9), "life": 0.75, "speed": 1.3, "dir": Vector3.UP, "spread": 8.0, "gravity": 1.2, "size": 1.15, "loop": true, "box": true, "disc": sf.r * 0.85, "damp": 0.1}))
			root.add_child(particles(Color("ffc36a"), {"n": int(area * 2), "life": 1.4, "speed": 2.6, "dir": Vector3.UP, "spread": 25.0, "gravity": 0.8, "size": 0.08, "loop": true, "box": true, "disc": sf.r * 0.8, "damp": 0.1}))
			var l := OmniLight3D.new()
			l.light_color = Color("ff8a3a")
			l.light_energy = 2.6
			l.omni_range = sf.r * 2.6
			l.position.y = 0.9
			root.add_child(l)
			var tw := l.create_tween().set_loops()
			tw.tween_property(l, "light_energy", 1.7, 0.13)
			tw.tween_property(l, "light_energy", 2.8, 0.17)
		"poison":
			root.add_child(particles(Color(0.45, 0.72, 0.18, 0.32), {"n": int(area * 4), "life": 2.6, "speed": 0.5, "dir": Vector3.UP, "spread": 60.0, "gravity": 0.12, "size": 1.7, "tex": "smoke", "mix": true, "hot": 1.0, "loop": true, "box": true, "disc": sf.r * 0.8, "damp": 0.1}))
		"ice":
			root.add_child(particles(Color("dff6ff"), {"n": int(area * 2), "life": 2.0, "speed": 0.4, "dir": Vector3.UP, "gravity": 0.05, "size": 0.12, "tex": "star", "loop": true, "box": true, "disc": sf.r * 0.9, "damp": 0.1}))
		"holy":
			root.add_child(particles(Color("ffe89a"), {"n": int(area * 3), "life": 1.8, "speed": 1.1, "dir": Vector3.UP, "spread": 5.0, "gravity": 0.2, "size": 0.16, "tex": "star", "loop": true, "box": true, "disc": sf.r * 0.9, "damp": 0.1}))
			x.create_tween().set_loops().tween_property(x, "rotation:y", TAU, 14.0).as_relative()
	return root


static func _gloss() -> Texture2D:
	if not _tex.has("gloss"):
		var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(1, 0.12, 0.1))
		_tex["gloss"] = ImageTexture.create_from_image(img)
	return _tex["gloss"]


func fade_surface(n: Node3D) -> void:
	for c in n.get_children():
		if c is GPUParticles3D:
			c.emitting = false
	var tw := create_tween().set_parallel()
	for c in n.get_children():
		if c is MeshInstance3D:
			c.hide()
		elif c is Decal:
			tw.tween_property(c, "modulate:a", 0.0, 0.8)
			tw.tween_property(c, "emission_energy", 0.0, 0.8)
		elif c is OmniLight3D:
			c.queue_free()
	tw.tween_interval(2.0)
	tw.chain().tween_callback(n.queue_free)
