class_name Figure
extends Node3D
## 單位的外觀與動作。模型是 models/<代號>.glb（tools/make_models.py 產生），每個關節一個節點；
## 走路與待機在 _process 裡算，攻擊與受擊用 tween。顏色在頂點色（alpha 是發光），金屬度與粗糙度在 UV。

var walking := false
var hip := Node3D.new() # 全身的根，做起伏與倒地用
var torso: Node3D
var arm_l: Node3D
var arm_r: Node3D
var fore_l: Node3D
var fore_r: Node3D
var legs: Array[Node3D] = []
var shins: Array[Node3D] = []
var wings: Array[Node3D] = []
var cape: Node3D # 披風
var tail: Node3D
var weapon: Node3D
var _upright := false # 法杖、弓、書不管手臂怎麼動都保持直立
var _guard := false # 左手持盾
var _crawl := false # 腳往側面伸的，用轉的不用擺的
var _soft := false # 軟泥：走路靠縮放身體
var _robe := false # 長袍步伐小，腿才不會穿出來
var _lean := 0.0 # 駝背的角度
var _phase := randf() * TAU
var _down := false
var _team := 0
var _busy := false # 攻擊動作中，不套走路擺動
var _mats: Array[ShaderMaterial] = []
var _hover := 0.0 # 飄浮高度
var _flash: Tween
var _move: Tween # 進行中的攻擊或收招，下一招開始時要先停掉
var head: Node3D
var _fists := false # 空手，雙拳護在胸前
var _lunge := 0.0 # 1 = 弓步跨出去
var _alt := false # 上一下是不是反手橫掃
var hurt := false # 重傷，彎腰喘氣
var _cheer := false # 打贏了，舉武器歡呼
static var focus: Node3D # 大家看著誰（正在行動的單位）

## 布料飄動：離掛點越低飄得越多。本體與剪影要用同一段，不然邊緣會露出來
const WAVE := """
instance uniform float wind = 0.0;
varying vec3 local;
void vertex() {
	local = VERTEX;
	float low = max(0.0, -VERTEX.y) * wind;
	VERTEX.z += low * (sin(TIME * 3.1 + VERTEX.y * 5.0 + VERTEX.x * 3.0) * 0.05 + sin(TIME * 5.3 + VERTEX.x * 9.0) * 0.02);
	VERTEX.x += low * sin(TIME * 2.3 + VERTEX.y * 4.0) * 0.03;
}
"""

static var _shaders := {} # 要不要畫背面 -> 著色器
static var _ghosts := {} # 陣營 -> 被遮住時的剪影材質


static func shader(two_sided: bool) -> Shader:
	if not _shaders.has(two_sided):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, CULL;
stencil_mode write, compare_always, 1;
uniform vec3 rim_color : source_color = vec3(1.0, 0.85, 0.65);
uniform float rim_power = 0.2;
uniform float flash = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float tint_amount = 0.0;
uniform float dissolve = 0.0;
float hash(vec3 p) { // 整數運算，相鄰格子才接得起來（見 Arena.NOISE_CODE）
	uvec3 q = uvec3(ivec3(p));
	uint h = q.x * 1597334677u ^ q.y * 3812015801u ^ q.z * 2798796415u;
	h = (h ^ (h >> 15u)) * 2246822519u;
	h = (h ^ (h >> 13u)) * 3266489917u;
	return float((h ^ (h >> 16u)) & 0xffffffu) / 16777215.0;
}
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
WAVE
vec3 bump(vec3 n, vec3 pos, float h, float amount) { // 同 Arena.NOISE_CODE：用高度的螢幕差分推法線
	vec3 dx = dFdx(pos); vec3 dy = dFdy(pos);
	vec3 r1 = cross(dy, n); vec3 r2 = cross(n, dx);
	float det = dot(dx, r1);
	vec3 g = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2) * amount * smoothstep(0.1, 0.45, abs(dot(n, normalize(pos))));
	g *= min(1.0, 0.6 * abs(det) / max(length(g), 1e-9));
	return normalize(abs(det) * n - g);
}
void fragment() {
	// MSAA 會把細長三角面邊緣的頂點色外推成負數，光暈再把它抹成黑塊，所以先夾住
	vec4 paint = clamp(COLOR, 0.0, 1.0);
	float n = noise(local * 9.0) * 0.6 + noise(local * 22.0) * 0.4;
	if (dissolve > 0.0 && n < dissolve) { discard; }
	float edge = dissolve > 0.0 ? smoothstep(0.12, 0.0, n - dissolve) : 0.0;
	float grain = noise(local * 90.0);
	vec3 base = paint.rgb * mix(0.8, 1.12, n) * mix(0.9, 1.08, grain);
	// 材質靠頂點存的金屬度與粗糙度分辨：金屬、布、皮革、皮膚
	float close = smoothstep(16.0, 5.0, length(VERTEX)); // 遠看時細紋只會閃，淡掉
	float metal = smoothstep(0.35, 0.6, UV.x);
	float cloth = smoothstep(0.78, 0.83, UV.y) * (1.0 - metal);
	float skin = smoothstep(0.64, 0.61, UV.y) * smoothstep(0.55, 0.58, UV.y) * (1.0 - metal);
	float hide = (1.0 - metal) * (1.0 - cloth) * smoothstep(0.66, 0.69, UV.y);
	float h = 0.0;
	float shine = 0.0;
	if (close > 0.0) {
		float fold = noise(local * vec3(17.0, 6.0, 17.0) + 7.0); // 布的皺摺，順著垂下的方向拉長
		float weave = sin(local.y * 760.0) * sin((local.x + local.z) * 760.0) * smoothstep(7.0, 4.0, length(VERTEX));
		float pores = noise(local * 46.0);
		float scratch = smoothstep(0.72, 0.8, noise(local * vec3(30.0, 150.0, 30.0) + 3.0)) + smoothstep(0.74, 0.8, noise(vec3(local.x + local.y, local.y - local.x, local.z) * vec3(190.0, 22.0, 60.0)));
		h = cloth * (fold * 0.014 + weave * 0.00012) + hide * (pores * 0.004 + n * 0.004) + metal * (n * 0.004 - scratch * 0.0008);
		base *= 1.0 + close * (cloth * ((fold - 0.5) * 0.45 + weave * 0.035) + hide * ((pores - 0.5) * 0.45) - metal * (scratch * 0.10));
		base = mix(base, base * vec3(1.12, 0.86, 0.80), skin * smoothstep(0.45, 0.75, noise(local * 16.0 + 11.0)) * 0.6); // 皮膚的血色不均
		shine = close * (metal * scratch * 0.12 - hide * smoothstep(0.55, 0.8, pores) * 0.18);
		NORMAL = bump(NORMAL, VERTEX, h, close);
	}
	ALBEDO = mix(mix(base, tint, tint_amount), vec3(1.0), flash);
	METALLIC = clamp(UV.x, 0.0, 1.0);
	ROUGHNESS = clamp(UV.y + (n - 0.5) * 0.25 + (grain - 0.5) * 0.15 + shine, 0.08, 1.0);
	float rim = pow(1.0 - min(abs(dot(NORMAL, VIEW)), 1.0), 3.0);
	EMISSION = rim_color * rim * rim_power * (1.0 - paint.a) + paint.rgb * paint.a * 1.7 + vec3(1.0) * flash * 0.7 + vec3(1.0, 0.45, 0.12) * edge * 5.0;
}
""".replace("CULL", "cull_disabled" if two_sided else "cull_back").replace("WAVE", WAVE)
		_shaders[two_sided] = sh
	return _shaders[two_sided]


## 被柱子或高台擋住的部分畫成陣營色剪影；看得見的部分已寫過模板，不會重複上色
static func silhouette(team: int, cloth := false) -> ShaderMaterial:
	var key := team * 2 + int(cloth)
	if not _ghosts.has(key):
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, depth_test_disabled, shadows_disabled, blend_mix, CULL;
stencil_mode read, write, compare_not_equal, 1;
uniform vec3 color : source_color;
WAVE
void fragment() { // 留一點明暗和亮邊，看得出是什麼，不是一塊色塊
	float rim = pow(1.0 - min(abs(dot(NORMAL, VIEW)), 1.0), 2.0);
	ALBEDO = color * (0.45 + 0.4 * clamp(NORMAL.y + 0.3 * NORMAL.x, 0.0, 1.0)) + color * rim * 0.9;
	ALPHA = mix(0.42, 0.95, rim);
}
""".replace("CULL", "cull_disabled" if cloth else "cull_back").replace("WAVE", WAVE)
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("color", Marks.TEAM[team] if team < 2 else Color("a3521c")) # 中立的桶子用暗橘，亮黃看起來像破圖
		_ghosts[key] = m
	return _ghosts[key]


# ---------- 組裝 ----------

func build(u: Unit) -> void:
	_team = u.team
	add_child(hip)
	var model: Node3D = load("res://models/%s.glb" % (u.model if u.model else u.cls)).instantiate()
	hip.add_child(model)
	var solid := _mat(false, u.team)
	var cloth := _mat(true, u.team)
	for n: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		n.material_override = cloth if n.name in ["cape", "wing_l", "wing_r"] else solid
		n.layers = 2 # 地面貼花只投影在第 1 層，不會畫到角色身上
	var part := func(id: String) -> Node3D: return model.find_child(id, true, false)
	torso = part.call("torso")
	head = part.call("head")
	if torso == null: # 擺設（圖騰）沒有身體部位，整個當軀幹
		torso = model
		head = Node3D.new()
		model.add_child(head)
	arm_l = part.call("arm_l")
	arm_r = part.call("arm_r")
	fore_l = part.call("fore_l")
	fore_r = part.call("fore_r")
	cape = part.call("cape")
	tail = part.call("tail")
	weapon = part.call("weapon")
	for id in ["leg_r", "leg_l", "leg_a", "leg_b", "leg_c", "leg_d", "leg_e", "leg_f", "leg_g", "leg_h"]:
		if part.call(id):
			legs.append(part.call(id))
	for id in ["shin_r", "shin_l"]:
		if part.call(id):
			shins.append(part.call(id))
	for id in ["wing_l", "wing_r"]:
		if part.call(id):
			wings.append(part.call(id))
	if cape:
		cape.set_instance_shader_parameter("wind", 1.0)
	if part.call("head"): # 俯視鏡頭下頭大一點比較好認
		part.call("head").scale = Vector3.ONE * (1.14 if arm_r else 1.0)
	_soft = u.look == "slime"
	_robe = u.look in ["wizard", "cleric", "warlock", "robe", "lich"]
	_upright = u.weapon in ["staff", "bow", "tome"]
	_guard = part.call("shield") != null
	_fists = u.weapon == "" and u.look == "monk"
	_crawl = u.look in ["spider", "lizard", "drake"]
	_hover = {"ghost": 0.3, "lich": 0.15}.get(u.look, 0.0)
	_lean = {"goblin": -0.2, "orc": -0.12, "brute": -0.14, "bull": -0.14, "skeleton": -0.08, "demon": -0.06}.get(u.look, 0.0)
	torso.rotation.x = _lean
	_pose(1.0)


func _mat(two_sided: bool, team: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader(two_sided)
	m.next_pass = silhouette(team, two_sided)
	_mats.append(m)
	return m


# ---------- 動作 ----------

func _process(dt: float) -> void:
	var before := _phase
	_phase += dt * (10.0 if walking else 7.0 if _cheer else 4.2 if hurt else 2.2)
	if walking and _hover == 0 and floori(before / PI) != floori(_phase / PI):
		Sound.play("step", -7.0, global_position)
	hip.rotation.y = lerp_angle(hip.rotation.y, 0.0, minf(1, dt * 13)) # 單位已轉向，身體跟著轉過去
	if not _down:
		_pose(minf(1, dt * 14))


## 往走路或待機的姿勢靠過去，k = 這一步靠近多少
func _pose(k: float) -> void:
	var s := sin(_phase)
	var bob := absf(cos(_phase)) * 0.05 - 0.012 if walking else s * 0.006 + 0.008
	if _cheer:
		bob = absf(s) * 0.09
	for i in legs.size():
		var side := 1 if (i % 2 == 0) != (i / 2 % 2 == 1) else -1
		var step := s * side if walking else 0.0
		if _crawl:
			legs[i].rotation.y = lerpf(legs[i].rotation.y, step * 0.35, k)
			legs[i].rotation.z = lerpf(legs[i].rotation.z, maxf(0, cos(_phase) * side) * 0.22 * signf(legs[i].position.x) if walking else 0.0, k)
		elif shins.is_empty():
			legs[i].rotation.x = lerpf(legs[i].rotation.x, step * 0.6, k)
		else: # 站著時左腳在前、膝蓋微彎；走路時往前擺的那隻腳彎膝
			legs[i].rotation.x = lerpf(legs[i].rotation.x, (step * 0.62 + 0.1 if walking else lerpf(-0.02, -0.4, _lunge) if i == 0 else lerpf(0.32, 0.78, _lunge)) * (0.4 if _robe else 1.0), k)
			legs[i].rotation.z = lerpf(legs[i].rotation.z, 0.0 if walking else (0.1 if i == 0 else -0.1) * (0.3 if _robe else 1.0), k)
			shins[i].rotation.x = lerpf(shins[i].rotation.x, -0.15 - maxf(0, cos(_phase) * side) * (0.6 if _robe else 1.05) if walking else (lerpf(-0.22, -0.15, _lunge) if i == 0 else lerpf(-0.42, -0.75, _lunge)) * (0.5 if _robe else 1.0), k)
	if not walking and not shins.is_empty(): # 站得最低的那隻腳（含踮起的腳尖）剛好貼地
		var reach := 0.0
		for i in shins.size():
			var knee := legs[i].rotation.x
			var foot := knee + shins[i].rotation.x
			reach = maxf(reach, 0.37 * cos(knee) + 0.45 * cos(foot) + 0.13 * maxf(0.0, -sin(foot)))
		bob += reach - 0.82
	hip.position.y = lerpf(hip.position.y, bob + _hover + (sin(_phase * 0.7) * 0.06 if _hover > 0 else 0.0), k)
	for w in wings:
		w.rotation.y = signf(w.position.x) * (0.1 + sin(_phase * (1.0 if walking else 1.3)) * 0.28)
	if _soft: # 軟泥走路一縮一脹
		var fat := s * (0.16 if walking else 0.05)
		torso.scale = Vector3(1.0 + fat, 1.0 - fat, 1.0 + fat)
	if tail:
		tail.rotation.y = sin(_phase * 0.8) * 0.22
	if cape:
		cape.rotation.x = lerpf(cape.rotation.x, -0.5 if walking else -0.04 + sin(_phase * 0.8) * 0.03, k * 0.35)
	if arm_r and not _busy:
		var r := Vector3(-s * 0.35 + 0.1, 0, 0.12) if walking else Vector3(0.12 - s * 0.03, 0, 0.24)
		var l := Vector3(s * 0.6, 0, -0.12) if walking else Vector3(0.08 + s * 0.03, 0, -0.18)
		if _guard:
			l = Vector3(0.35, -0.75, -0.1)
		var er := 0.95 if _upright else 0.4
		var el := 1.15 if _guard else (0.7 if walking else 0.45)
		var yaw := s * 0.13 if walking else 0.0
		var bend := -0.13 if walking and not _robe else 0.0
		if not walking and _upright:
			l = Vector3(0.22 + s * 0.04, 0, -0.26)
			el = 0.75
		elif not walking and arm_r: # 備戰：側身，武器或拳頭舉在身前
			yaw = -0.24
			bend = -0.07
			r = Vector3(0.42 - s * 0.05, 0, 0.26)
			er = 0.85
			if _fists:
				r = Vector3(0.62 - s * 0.06, 0.45, 0.12)
				l = Vector3(0.95 + s * 0.06, -0.45, -0.1)
				er = 1.75
				el = 1.35
			elif not _guard:
				l = Vector3(0.30 + s * 0.04, 0, -0.32)
				el = 0.85
		if hurt and not walking:
			bend -= 0.24 + s * 0.03
			if not _guard: # 左手按著傷口
				l = Vector3(0.35, -0.75, -0.05)
				el = 1.45
		if _cheer:
			r = Vector3(2.6 + s * 0.2, 0, 0.3)
			er = 0.05
			bend = 0.08
			yaw = s * 0.12
		_arms(r, er, l, el, k)
		torso.rotation = torso.rotation.lerp(Vector3(_lean + bend, yaw, 0), k * 0.6)
	_gaze(k)
	if weapon and _upright:
		weapon.rotation.x = -arm_r.rotation.x - fore_r.rotation.x - torso.rotation.x
	elif weapon: # 手舉高時手腕往前轉，武器才會指向天空
		weapon.rotation.x = lerpf(weapon.rotation.x, -1.4 if _cheer else 0.0, k)


## 頭轉向正在行動的人，轉不過去就看前面；身體側著時脖子轉回來
func _gaze(k: float) -> void:
	if head == null or not is_inside_tree():
		return
	var turn := 0.0
	var nod := -0.12 if hurt else 0.0
	if not walking and not _busy and is_instance_valid(focus) and focus.is_inside_tree():
		var to := global_transform.affine_inverse() * focus.global_position
		if Vector2(to.x, to.z).length() > 0.6 and to.z < 0.4 * absf(to.x):
			turn = clampf(atan2(-to.x, -to.z), -0.95, 0.95)
	head.rotation = head.rotation.lerp(Vector3(nod - (torso.rotation.x - _lean) * 0.7, turn - torso.rotation.y, 0), k * 0.35)


func cheer() -> void:
	if not _down:
		_cheer = true


## 開始一個攻擊動作，上一招還沒收完就先停掉
func _begin() -> Tween:
	if _move:
		_move.kill()
	_busy = true
	_move = create_tween()
	return _move


func _arms(r: Vector3, elbow_r: float, l: Vector3, elbow_l: float, k: float) -> void:
	arm_r.rotation = arm_r.rotation.lerp(r, k)
	arm_l.rotation = arm_l.rotation.lerp(l, k)
	fore_r.rotation.x = lerpf(fore_r.rotation.x, elbow_r, k)
	fore_l.rotation.x = lerpf(fore_l.rotation.x, elbow_l, k)


func set_down(down: bool) -> void:
	if down == _down:
		return
	_down = down
	walking = false
	for m in _mats:
		# 躺下時披風和袍擺會插進地面，別把那段當成被遮住
		m.next_pass = null if down else silhouette(_team, m.shader == shader(true))
	var tw := create_tween().set_parallel()
	var axis := "rotation:x" if arm_r or legs.is_empty() else "rotation:z" # 人往後仰，野獸側躺
	tw.tween_property(hip, axis, PI / 2 * 0.96 if down else 0.0, 0.4).set_trans(Tween.TRANS_BOUNCE if down else Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(hip, "position:y", 0.2 if down else 0.0, 0.35)


## 擺手臂的一段動作；沒有手臂的野獸略過，只剩身體往前撲
func _swing(tw: Tween, time: float, r: Vector3, elbow_r: float, l = null, elbow_l := 0.6) -> void:
	tw.tween_property(torso, "rotation:z", 0.0, time) # 讓每段至少有一個動作，時間才對
	if arm_r == null:
		return
	tw.parallel().tween_property(arm_r, "rotation", r, time)
	tw.parallel().tween_property(fore_r, "rotation:x", elbow_r, time)
	if l != null:
		tw.parallel().tween_property(arm_l, "rotation", l, time)
		tw.parallel().tween_property(fore_l, "rotation:x", elbow_l, time)


## 揮擊：回傳的 tween 在打中的瞬間結束，收招會自己做完
## hold：重招在舉到最高時多停一下，先蓄力再砸下去
func strike(big := false, hold := 0.0) -> Tween:
	var hit := _begin().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_alt = not _alt and not big and hold == 0 # 普通攻擊直劈與橫掃輪流，重招一律直劈
	if _alt:
		_swing(hit, 0.15, Vector3(1.25, 0, 1.25), 0.9)
		hit.parallel().tween_property(torso, "rotation", Vector3(_lean, -0.85, 0), 0.15)
		_swing(hit, 0.08, Vector3(1.35, 0, -0.65), 0.1)
		hit.parallel().tween_property(torso, "rotation", Vector3(_lean - 0.18, 0.75, 0), 0.08)
		hit.parallel().tween_property(self, "position:z", -0.55, 0.08)
		hit.parallel().tween_property(self, "_lunge", 1.0, 0.04)
		hit.finished.connect(_recover)
		return hit
	_swing(hit, 0.18 if big else 0.13, Vector3(2.4 + hold, 0, 0.45), 1.3)
	hit.parallel().tween_property(torso, "rotation", Vector3(_lean + 0.18 + hold, -0.6 - hold, 0), 0.14)
	if hold > 0:
		hit.tween_interval(hold)
	_swing(hit, 0.08, Vector3(0.75, 0, -0.35), 0.1)
	hit.parallel().tween_property(torso, "rotation", Vector3(_lean - 0.3, 0.55, 0), 0.08)
	hit.parallel().tween_property(self, "_lunge", 1.0, 0.04)
	hit.parallel().tween_property(self, "position:z", -0.55, 0.08)
	hit.finished.connect(_recover)
	return hit


func thrust(hold := 0.0) -> Tween:
	var hit := _begin()
	_swing(hit, 0.11, Vector3(-0.7, 0, 0.2), 1.9, Vector3(1.0, 0, -0.3), 0.8)
	hit.parallel().tween_property(torso, "rotation:y", -0.5 - hold * 2.0, 0.11)
	if hold > 0:
		hit.tween_interval(hold)
	_swing(hit, 0.06, Vector3(1.45, 0, -0.1), 0.05, Vector3(-0.6, 0, -0.4), 0.8)
	hit.parallel().tween_property(torso, "rotation", Vector3(_lean - 0.22, 0.6, 0), 0.06)
	hit.parallel().tween_property(self, "_lunge", 1.0, 0.04)
	hit.parallel().tween_property(self, "position:z", -0.6, 0.07)
	hit.finished.connect(_recover)
	return hit


func shoot() -> Tween:
	var hit := _begin()
	_swing(hit, 0.12, Vector3(1.5, 0, 0), 0.05, Vector3(1.45, -0.7, 0), 0.3)
	_swing(hit, 0.16, Vector3(1.55, 0, 0), 0.05, Vector3(1.4, 0.5, 0), 2.3)
	hit.parallel().tween_property(torso, "rotation:y", 0.45, 0.16)
	hit.finished.connect(_recover)
	return hit


func chant() -> Tween:
	var hit := _begin().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_swing(hit, 0.2, Vector3(2.3, 0, 0.45), 0.5, Vector3(2.3, 0, -0.45), 0.5)
	hit.parallel().tween_property(torso, "rotation:x", _lean + 0.2, 0.2)
	hit.parallel().tween_property(self, "position:y", 0.12, 0.2)
	_swing(hit, 0.07, Vector3(1.4, 0, 0), 0.1, Vector3(1.4, 0, 0), 0.1)
	hit.parallel().tween_property(torso, "rotation:x", _lean - 0.2, 0.07)
	hit.finished.connect(_recover)
	return hit


func _recover() -> void:
	_move = create_tween()
	var tw := _move
	tw.tween_interval(0.09) # 打中後定一下，看得到收勢
	tw.tween_property(self, "position", Vector3.ZERO, 0.24).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(self, "_lunge", 0.0, 0.12)
	tw.parallel().tween_property(torso, "rotation", Vector3(_lean, 0, 0), 0.24)
	tw.tween_callback(func(): _busy = false)


## push：被打退的方向與距離（單位自己的座標）
func flinch(push := Vector3.ZERO) -> void:
	if _flash:
		_flash.kill()
	_shade("flash", 0.85)
	_flash = create_tween().set_ignore_time_scale() # 慢動作時別一直白著
	_flash.tween_method(func(v): _shade("flash", v), 0.85, 0.0, 0.22)
	if not _down and not walking:
		var tw := create_tween()
		tw.tween_property(hip, "position:x", push.x, 0.05)
		tw.parallel().tween_property(hip, "position:z", push.z, 0.05)
		if not _busy:
			tw.parallel().tween_property(torso, "rotation", Vector3(_lean + 0.42, randf_range(-0.45, 0.45), 0), 0.05)
			if arm_r: # 手被震開，_pose 會慢慢收回來
				arm_r.rotation += Vector3(-0.5, 0, 0.7)
				arm_l.rotation += Vector3(-0.5, 0, -0.7)
		tw.tween_interval(0.05)
		tw.tween_property(hip, "position:x", 0.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(hip, "position:z", 0.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if not _busy:
			tw.parallel().tween_property(torso, "rotation", Vector3(_lean, 0, 0), 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _shade(key: String, v) -> void:
	for m in _mats:
		m.set_shader_parameter(key, v)


## 狀態造成的染色：冰藍、毒綠、石化灰
func refresh(u: Unit) -> void:
	var tint := Color.WHITE
	var amount := 0.0
	if u.has("rooted") or u.has("slow"):
		tint = Color("8fd8ff")
		amount = 0.3
	if u.has("poison"):
		tint = Color("8fd14a")
		amount = 0.32
	if u.has("hidden"):
		tint = Color("2a2440")
		amount = 0.75
	if u.has("enrage"):
		tint = Color("ff3a1f")
		amount = 0.28
	_shade("tint", tint)
	_shade("tint_amount", amount)


func elite_glow() -> void:
	_shade("rim_color", Color("ffb02e"))
	_shade("rim_power", 0.9)


func dissolve(time := 0.9) -> Tween:
	for m in _mats:
		m.next_pass = null # 不然隔牆剪影會從溶掉的洞裡透出來
	var tw := create_tween()
	tw.tween_method(func(v): _shade("dissolve", v), 0.01, 1.0, time)
	return tw
