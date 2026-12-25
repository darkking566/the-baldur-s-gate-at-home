class_name Arena
extends Node3D
## 隨機競技場：地形高度、尋路、視線與掩體都用同一份格子資料算，畫面只是照著擺。
## 格子只供內部計算（半公尺一格），單位實際上是自由移動。

const HALF := 17.0
const CELL := 0.5
const N := 68 # HALF * 2 / CELL
const RADIUS := HALF - 0.7
const HOME := 11.5 # 雙方出生線離場中央多遠
const PLATFORM_H := 1.6
const PAD := 0.4 # 單位半徑
const APART := 0.8 # 兩個單位中心的最小距離

var grid := AStarGrid2D.new()
var top := PackedFloat32Array() # 每格最高點（含障礙物），算視線用
var platforms: Array[Rect2] = []
var gates := []
var _crowd_mat := ShaderMaterial.new()
var _tints := {} # 顏色 -> 物件材質
var ramps: Array = [] # {rect, dir}：dir 是從高台往外的方向
var blocks: Array = [] # {rect, h}
var risky := {} # 有害地面蓋到的格子，由 Battle 更新；繞路用


var theme: Dictionary = Data.THEMES.sand


func build(rng: RandomNumberGenerator, visible_too := true) -> void:
	while true:
		_layout(rng)
		_bake()
		if _connected():
			break
	if visible_too:
		_visuals()


func _layout(rng: RandomNumberGenerator) -> void:
	platforms.clear()
	ramps.clear()
	blocks.clear()
	var taken: Array[Rect2] = [Rect2(-6, HOME - 1.5, 12, 7), Rect2(-6, -HOME - 5.5, 12, 7)] # 雙方出生區
	var land: Dictionary = theme.land
	if land.has("hill"): # 場中央的大高台，兩側都有坡道
		var size: Vector2 = land.hill
		_raise(Rect2(Vector2(rng.randf_range(-2, 2), rng.randf_range(-1, 1)).snapped(Vector2.ONE * CELL) - size / 2, size),
			[[Vector2.LEFT, Vector2.RIGHT], [Vector2.UP, Vector2.DOWN]][rng.randi() % 2], taken)
	for i in rng.randi_range(land.platforms[0], land.platforms[1]):
		for attempt in 30:
			var size := Vector2(rng.randi_range(4, 6), rng.randi_range(4, 6))
			var r := Rect2(Vector2(rng.randf_range(-12.5, 12.5 - size.x), rng.randf_range(-8, 8 - size.y)).snapped(Vector2.ONE * CELL), size)
			if _raise(r, [[Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][rng.randi() % 4]], taken):
				break
	for kind in ["halls", "pillars", "walls"]: # 先放大的
		for i in land.get(kind, 0):
			for attempt in 20:
				var size: Vector2 = {"halls": Vector2(4.5, 0.8), "pillars": Vector2(1.2, 1.2), "walls": Vector2(3, 0.6)}[kind]
				if rng.randi() % 2:
					size = Vector2(size.y, size.x)
				var r := Rect2(Vector2(rng.randf_range(-13, 13 - size.x), rng.randf_range(-9, 9 - size.y)), size)
				if taken.any(func(t): return t.intersects(r.grow(1.4))) or r.get_center().length() > RADIUS - 2.5: # 縫隙要走得過去
					continue
				taken.append(r)
				blocks.append({"rect": r, "h": {"halls": 2.6, "pillars": 3.4, "walls": 1.1}[kind], "kind": kind})
				break


## 放一座高台和它的坡道；位置不夠就不放
func _raise(r: Rect2, dirs: Array, taken: Array[Rect2]) -> bool:
	var whole := r
	var mine := []
	for dir: Vector2 in dirs:
		var c := r.get_center() + dir * (absf(dir.dot(r.size)) / 2.0 + 1.5)
		var rs := Vector2(3, 2.5) if dir.x != 0 else Vector2(2.5, 3)
		if c.length() > RADIUS - 3.3:
			return false
		mine.append({"rect": Rect2(c - rs / 2, rs), "dir": dir})
		whole = whole.merge(mine[-1].rect)
	whole = whole.grow(1.2)
	if taken.any(func(t): return t.intersects(whole)):
		return false
	taken.append(whole)
	platforms.append(r)
	ramps.append_array(mine)
	return true


func _bake() -> void:
	grid = AStarGrid2D.new()
	grid.region = Rect2i(0, 0, N, N)
	grid.cell_size = Vector2.ONE * CELL
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	top.resize(N * N)
	for y in N:
		for x in N:
			var p := center(Vector2i(x, y))
			var f := Vector2(p.x, p.z)
			var h := height(p)
			for b in blocks:
				if b.rect.has_point(f):
					h = b.h
			top[y * N + x] = h
			grid.set_point_solid(Vector2i(x, y), _is_solid(f))


func _is_solid(f: Vector2) -> bool:
	if f.length() > RADIUS:
		return true
	for b in blocks:
		if b.rect.grow(PAD).has_point(f):
			return true
	for rp in ramps: # 坡道中間可走，兩端要接到高台和地面
		var lane := _lane(rp)
		if lane.has_point(f):
			return false
		if rp.rect.grow(PAD).has_point(f) and not platforms.any(func(q): return q.has_point(f)):
			return true
	for q in platforms:
		if q.grow(PAD).has_point(f) and not q.grow(-PAD).has_point(f):
			return true
	return false


func _lane(rp: Dictionary) -> Rect2:
	var a: Vector2 = rp.dir.abs()
	var gx := a.x * 0.9 - a.y * PAD
	var gy := a.y * 0.9 - a.x * PAD
	return rp.rect.grow_individual(gx, gy, gx, gy)


func _connected() -> bool:
	var goals: Array[Vector3] = []
	for x in range(-5, 6, 2):
		goals.append(Vector3(x, 0, -HOME))
		goals.append(Vector3(x, 0, HOME))
	for q in platforms:
		goals.append(Vector3(q.get_center().x, 0, q.get_center().y))
	var from := cell(Vector3(0, 0, HOME))
	return goals.all(func(g): return not grid.is_point_solid(cell(g)) and not grid.get_id_path(from, cell(g)).is_empty())


# ---------- 查詢 ----------

func cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(floori((p.x + HALF) / CELL), 0, N - 1), clampi(floori((p.z + HALF) / CELL), 0, N - 1))


func center(c: Vector2i) -> Vector3:
	return Vector3(-HALF + (c.x + 0.5) * CELL, 0, -HALF + (c.y + 0.5) * CELL)


## 腳下地面高度（不含障礙物）
func height(p: Vector3) -> float:
	var f := Vector2(p.x, p.z)
	for q in platforms:
		if q.has_point(f):
			return PLATFORM_H
	for rp in ramps:
		if rp.rect.has_point(f):
			var length: float = absf(rp.dir.dot(rp.rect.size))
			return PLATFORM_H * clampf(0.5 - (f - rp.rect.get_center()).dot(rp.dir) / length, 0, 1)
	return 0.0


func grounded(p: Vector3) -> Vector3:
	return Vector3(p.x, height(p), p.z)


func _top_at(p: Vector3) -> float:
	var c := cell(p)
	return top[c.y * N + c.x]


## 回傳 {los: 看得到嗎, cover: 目標是否躲在掩體後}
func sight(a: Vector3, b: Vector3) -> Dictionary:
	var from := a + Vector3.UP * 1.5
	var to := b + Vector3.UP * 1.1
	var steps := maxi(1, ceili(from.distance_to(to) / 0.2))
	var cover := false
	for i in range(1, steps):
		var p := from.lerp(to, float(i) / steps)
		var h := _top_at(p)
		if h > p.y + 0.01:
			return {"los": false, "cover": true}
		if h - height(p) > 0.3 and h > p.y - 0.7 and p.distance_to(to) < 2.2:
			cover = true
	return {"los": true, "cover": cover}


## 路徑避開 others；到不了就走到最接近的地方。wary：盡量繞開有害地面
func path(from: Vector3, to: Vector3, others: Array[Vector3], wary := false) -> PackedVector3Array:
	var added := _block(others)
	if wary:
		for c in risky:
			grid.set_point_weight_scale(c, 4.0)
	var ids := grid.get_id_path(cell(from), cell(to), true)
	var out := PackedVector3Array([from])
	if ids.size() > 1:
		var pts := PackedVector3Array([from])
		for i in range(1, ids.size()):
			pts.append(center(ids[i]))
		if ids[-1] == cell(to):
			pts[-1] = Vector3(to.x, 0, to.z)
		var anchor := 0
		for i in range(1, pts.size()): # 把鋸齒狀的格子路徑拉直
			if i + 1 == pts.size() or not _clear(pts[anchor], pts[i + 1]):
				_append_line(out, pts[anchor], pts[i])
				anchor = i
	if wary:
		for c in risky:
			grid.set_point_weight_scale(c, 1.0)
	for c in added:
		grid.set_point_solid(c, false)
	return out


func _append_line(out: PackedVector3Array, a: Vector3, b: Vector3) -> void:
	var steps := maxi(1, ceili(flat(a, b) / 0.25))
	for i in range(1, steps + 1):
		out.append(grounded(a.lerp(b, float(i) / steps)))


func _clear(a: Vector3, b: Vector3) -> bool:
	var start := cell(a)
	var steps := maxi(1, ceili(flat(a, b) / 0.15))
	for i in range(1, steps + 1):
		var c := cell(a.lerp(b, float(i) / steps))
		if c != start and (grid.is_point_solid(c) or grid.get_point_weight_scale(c) > 1.0):
			return false
	return true


func _block(others: Array[Vector3]) -> Array[Vector2i]:
	var added: Array[Vector2i] = []
	for o in others:
		var c := cell(o)
		for y in range(c.y - 2, c.y + 3):
			for x in range(c.x - 2, c.x + 3):
				var i := Vector2i(x, y)
				if grid.is_in_boundsv(i) and not grid.is_point_solid(i) and flat(center(i), o) < APART:
					grid.set_point_solid(i, true)
					added.append(i)
	return added


## 離 p 最近、可以站人的位置；優先同樣高度。
func nearest_free(p: Vector3, others: Array[Vector3]) -> Vector3:
	var added := _block(others)
	var best := grounded(p)
	if grid.is_point_solid(cell(p)) or p.length() > RADIUS:
		var score := INF
		for y in N:
			for x in N:
				var i := Vector2i(x, y)
				if not grid.is_point_solid(i):
					var c := grounded(center(i))
					var s := flat(c, p) + absf(c.y - p.y) * 3.0
					if s < score:
						score = s
						best = c
	for c in added:
		grid.set_point_solid(c, false)
	return best


## 這回合走得到的範圍，畫成一張和場地一樣大的圖；邊緣比較亮
func reach_image(from: Vector3, limit: float, others: Array[Vector3]) -> Image:
	var added := _block(others)
	var cost := {cell(from): 0.0}
	var buckets: Array = [[cell(from)]] # 以 0.1 公尺分桶的最短路徑
	var top_bucket := int(limit * 10)
	buckets.resize(top_bucket + 1)
	for i in top_bucket + 1:
		for c: Vector2i in (buckets[i] if buckets[i] else []):
			if cost[c] * 10 < i - 1:
				continue
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					var to := c + Vector2i(dx, dy)
					if to == c or not grid.is_in_boundsv(to) or grid.is_point_solid(to):
						continue
					if dx and dy and (grid.is_point_solid(c + Vector2i(dx, 0)) or grid.is_point_solid(c + Vector2i(0, dy))):
						continue
					var sum: float = cost[c] + CELL * (1.4142 if dx and dy else 1.0)
					if sum <= limit and sum < cost.get(to, INF):
						cost[to] = sum
						var b := int(sum * 10)
						if buckets[b] == null:
							buckets[b] = []
						buckets[b].append(to)
	for c in added:
		grid.set_point_solid(c, false)
	var img := Image.create(N, N, false, Image.FORMAT_L8)
	# 先把格子柔化再放大取等高線，斜邊才不會變階梯；1-2-1 的權重讓單格寬的通道不會消失
	var soft := {}
	for c: Vector2i in cost:
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var to := c + Vector2i(dx, dy)
				soft[to] = soft.get(to, 0.0) + (2 - absi(dx)) * (2 - absi(dy)) / 16.0
	for c: Vector2i in soft:
		if c.x >= 0 and c.y >= 0 and c.x < N and c.y < N:
			img.set_pixelv(c, Color.WHITE * soft[c])
	img.resize(N * 6, N * 6, Image.INTERPOLATE_CUBIC)
	var alpha := PackedByteArray() # 亮度 -> 透明度：中間一條線，裡面淡淡填滿
	for v in 256:
		alpha.append(int(maxf(230.0 * smoothstep(38.0, 20.0, absf(v - 100.0)), 13.0 * smoothstep(80.0, 120.0, v))))
	var from_px := img.get_data()
	var px := PackedByteArray()
	px.resize(from_px.size() * 4)
	px.fill(255)
	for i in from_px.size():
		px[i * 4 + 3] = alpha[from_px[i]]
	img = Image.create_from_data(N * 6, N * 6, false, Image.FORMAT_RGBA8, px)
	return img


## 場中央一帶可站人的隨機位置，避開兩邊出生區
func random_spot(rng: RandomNumberGenerator, taken: Array[Vector3]) -> Vector3:
	for i in 60:
		var p := grounded(Vector3(rng.randf_range(-12.5, 12.5), 0, rng.randf_range(-8, 8)))
		if not grid.is_point_solid(cell(p)) and not ramps.any(func(rp): return rp.rect.grow(1.2).has_point(Vector2(p.x, p.z))) \
				and not taken.any(func(o): return flat(o, p) < 2.0):
			return p
	return nearest_free(Vector3.ZERO, taken)


## 直線推開：撞到牆、障礙或別人就停；可以被推下高台。
func shove(p: Vector3, dir: Vector3, dist: float, others: Array[Vector3]) -> Vector3:
	var at := p
	for i in int(dist / 0.25):
		var next := grounded(at + dir * 0.25)
		if Vector2(next.x, next.z).length() > RADIUS or next.y > at.y + 0.4 or _top_at(next) > next.y + 0.3 \
				or others.any(func(o): return flat(o, next) < APART and flat(o, next) < flat(o, at)):
			break
		at = next
	return nearest_free(at, others)


static func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func length(p: PackedVector3Array) -> float:
	var l := 0.0
	for i in range(1, p.size()):
		l += flat(p[i - 1], p[i])
	return l


static func cut(p: PackedVector3Array, limit: float) -> PackedVector3Array:
	var out := PackedVector3Array([p[0]])
	var l := 0.0
	for i in range(1, p.size()):
		l += flat(p[i - 1], p[i])
		if l > limit + 0.001:
			break
		out.append(p[i])
	return out


# ---------- 畫面 ----------

static var _ground: Shader
static var _stone: Shader
static var _crowd: Shader
static var _carved: Shader # 雕刻物件：頂點色加細紋
static var _props := {}
static var _flag: Shader

const NOISE_CODE := """
float hash(vec2 p) { // 只收整數格點；用整數運算，相鄰格子才會算出完全相同的值
	uvec2 q = uvec2(ivec2(p));
	uint h = q.x * 1597334677u ^ q.y * 3812015801u;
	h = (h ^ (h >> 15u)) * 2246822519u;
	h = (h ^ (h >> 13u)) * 3266489917u;
	return float((h ^ (h >> 16u)) & 0xffffffu) / 16777215.0;
}
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
vec3 bump(vec3 n, vec3 pos, float h) { // 用高度的螢幕差分推法線，不需要切線
	vec3 dx = dFdx(pos); vec3 dy = dFdy(pos);
	vec3 r1 = cross(dy, n); vec3 r2 = cross(n, dx);
	float det = dot(dx, r1);
	vec3 g = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2) * smoothstep(26.0, 7.0, length(pos)) * smoothstep(0.1, 0.45, abs(dot(n, normalize(pos))));
	g *= min(1.0, 0.7 * abs(det) / max(length(g), 1e-9)); // 斜著看時差分會暴衝，限制傾斜程度
	return normalize(abs(det) * n - g);
}
float fbm(vec2 p) { return noise(p) * 0.5 + noise(p * 2.1 + 3.7) * 0.27 + noise(p * 4.3 + 9.1) * 0.15 + noise(p * 9.0) * 0.08; }
"""

const COVER_CODE := """
uniform int style = 0; // 0 沙場 1 月下 2 熔岩 3 霜雪 4 墓窖 5 遺跡 6 崖頂
// 朝上的面積雪、長苔或蒙灰
vec3 cover(vec3 c, float up, float n) {
	float k = smoothstep(0.55, 0.85, up * (0.35 + n * 1.1));
	if (style == 3) return mix(c, vec3(0.47, 0.55, 0.66) * (0.85 + n * 0.3), k * 0.9);
	if (style == 5) return mix(c, vec3(0.10, 0.165, 0.045) * (0.6 + n * 0.8), smoothstep(0.5, 0.78, up * 0.3 + n * 0.78) * 0.85);
	if (style == 6) return c * mix(1.0, 0.7, k);
	if (style == 4) return mix(c, vec3(0.13, 0.22, 0.09) * (0.7 + n * 0.6), smoothstep(0.55, 0.82, up * 0.35 + n * 0.7) * 0.75);
	if (style == 2) return mix(c, c * 0.45, k * 0.6);
	return c;
}
"""


static func _shaders() -> void:
	if _ground:
		return
	_ground = Shader.new()
	_ground.code = """
shader_type spatial;
uniform vec3 base : source_color;
uniform float half_size = """ + str(HALF) + """;
uniform int style = 0;
varying vec3 w;
""" + NOISE_CODE + """
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = fbm(w.xz * 0.55);
	float fine = fbm(w.xz * 3.5);
	float r = length(w.xz);
	vec3 c = base * mix(0.62, 1.18, n) * mix(0.86, 1.1, fine);
	float scuff = smoothstep(0.62, 0.72, fbm(w.xz * vec2(0.9, 1.6) + 20.0));
	c = mix(c, base * 0.55, scuff * 0.4);
	float inlay = smoothstep(0.10, 0.04, abs(r - 4.2)) + smoothstep(0.07, 0.03, abs(r - 4.65)) + smoothstep(0.1, 0.04, abs(r - half_size + 1.0));
	inlay *= smoothstep(0.3, 0.55, fine + 0.12);
	c = mix(c, base * 0.42, clamp(inlay, 0.0, 1.0) * 0.6);
	float rough = 0.95;
	float relief = 0.0;
	vec3 glow = vec3(0.0);
	if (style == 1 || style == 4 || style == 6) { // 石板地
		vec2 q = w.xz / 1.5; q.x += mod(floor(q.y), 2.0) * 0.5;
		vec2 f = fract(q); vec2 e = min(f, 1.0 - f);
		float tone = hash(floor(q) + 40.0);
		float gap = smoothstep(0.012, 0.045, min(e.x, e.y) + (fine - 0.5) * 0.03);
		float worn = smoothstep(0.35, 0.6, n + tone * 0.25); // 部分石板被沙土蓋住
		c *= mix(1.0, mix(0.5, 1.0, gap) * mix(0.8, 1.15, tone), worn);
		relief = gap * 0.02 * worn;
		rough = mix(0.95, 0.62, worn * gap);
		if (style == 4) {
			c = mix(c, vec3(0.10, 0.17, 0.07) * (0.6 + fine), smoothstep(0.5, 0.75, n * 0.7 + (1.0 - gap) * 0.35 + smoothstep(half_size - 5.0, half_size, r) * 0.25) * 0.7);
			glow = vec3(0.10, 0.75, 0.42) * clamp(inlay, 0.0, 1.0) * 0.35 * (0.75 + 0.25 * sin(TIME * 0.9 + w.x));
		}
		if (style == 6) { // 崖頂：積著雨水的石板，圖騰紋透出微光
			float wet = smoothstep(0.5, 0.36, n + (fine - 0.5) * 0.15);
			c = mix(c, c * 0.45, wet);
			rough = mix(rough, 0.12, wet);
			glow = vec3(0.32, 0.42, 1.0) * clamp(inlay, 0.0, 1.0) * 0.4 * (0.6 + 0.4 * sin(TIME * 2.3 + r * 2.0));
		}
	} else if (style == 5) { // 遺跡：碎石徑之間長滿青苔與落葉
		float moss = smoothstep(0.38, 0.62, n + (fine - 0.5) * 0.25);
		c = mix(c, vec3(0.095, 0.15, 0.045) * (0.55 + fine * 0.9), moss * 0.85);
		float leaf = step(0.86, hash(floor(w.xz * 5.0))) * smoothstep(0.5, 0.62, fine);
		c = mix(c, vec3(0.38, 0.25, 0.07), leaf * 0.7);
		relief = moss * 0.03;
	} else if (style == 2) { // 焦岩：裂縫只在外圈透出火光，免得被當成會燙傷的地面
		float ridge = 1.0 - abs(fbm(w.xz * 0.75 + 5.0) * 2.0 - 1.0);
		float crack = smoothstep(0.93, 0.99, ridge + (fine - 0.5) * 0.05);
		c = mix(c, vec3(0.03, 0.02, 0.02), crack * 0.8);
		relief = -crack * 0.05;
		glow = vec3(1.0, 0.24, 0.04) * crack * smoothstep(half_size - 1.4, half_size - 0.5, r) * (1.5 + 0.6 * sin(TIME * 1.3 + n * 20.0));
	} else if (style == 3) { // 雪地：吹薄的地方露出凍土
		float drift = smoothstep(0.30, 0.56, n + smoothstep(half_size - 4.5, half_size, r) * 0.35 + (fine - 0.5) * 0.16);
		c = mix(c * 0.72, vec3(0.42, 0.50, 0.61) * mix(0.9, 1.06, fine), drift * 0.85);
		relief = drift * 0.05;
		rough = mix(0.45, 0.9, drift);
	}
	c *= mix(1.0, 0.55, smoothstep(half_size - 2.5, half_size, r));
	ALBEDO = c;
	ROUGHNESS = rough;
	EMISSION = glow;
	float ripple = sin(w.x * 5.0 + w.z * 9.0 + n * 14.0) * 0.5 + 0.5;
	NORMAL = bump(NORMAL, VERTEX, fine * 0.02 + relief + ripple * (style == 0 ? 1.0 : 0.0) * 0.006 * smoothstep(0.4, 0.7, n) - clamp(inlay, 0.0, 1.0) * 0.02);
}
"""
	_stone = Shader.new()
	_stone.code = """
shader_type spatial;
uniform vec3 base : source_color;
uniform float block = 0.55;
varying vec3 w; varying vec3 wn;
""" + NOISE_CODE + COVER_CODE + """
void vertex() { w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	vec3 a = abs(wn);
	vec2 uv = a.y > 0.6 ? w.xz : (a.x > a.z ? w.zy : w.xy);
	float n = fbm(uv * 1.7);
	float fine = fbm(uv * 8.0);
	vec2 cells = uv / vec2(block * 1.8, block);
	cells.x += mod(floor(cells.y), 2.0) * 0.5;
	vec2 f = fract(cells);
	float tone = hash(floor(cells));
	vec2 edge = min(f, 1.0 - f) * vec2(1.8, 1.0) * block;
	float gap = smoothstep(0.0, 0.045, min(edge.x, edge.y) + (fine - 0.5) * 0.02);
	vec3 c = base * mix(0.72, 1.15, n) * mix(0.85, 1.12, tone) * mix(0.88, 1.08, fine);
	c *= mix(0.32, 1.0, gap);
	c *= mix(0.6, 1.0, smoothstep(-0.1, 0.7, w.y));
	c = cover(c, wn.y, n);
	ALBEDO = c;
	ROUGHNESS = 0.9;
	if (style == 2) EMISSION = vec3(1.0, 0.25, 0.05) * smoothstep(0.45, 0.0, w.y) * step(""" + str(HALF - 0.4) + """, length(w.xz)) * n * 0.5; // 牆腳映著岩漿的光
	NORMAL = bump(NORMAL, VERTEX, gap * 0.022 + fine * 0.014 + tone * 0.004);
}
"""
	_crowd = Shader.new()
	_crowd.code = """
shader_type spatial;
varying vec3 tone;
uniform float hype = 0.25;
instance uniform float group = 0.0;
void vertex() {
	float seed = fract(sin((float(INSTANCE_ID) + group * 97.0) * 12.9898) * 43758.5453);
	float beat = TIME * (3.0 + seed * 4.0) + seed * 30.0;
	VERTEX.y += abs(sin(beat)) * hype * step(0.45, seed);
	VERTEX.x += sin(beat * 0.6) * 0.09 * VERTEX.y * (0.4 + hype);
	float pick = fract(seed * 7.0) * 6.0; // 六種衣服顏色
	tone = pick < 1.0 ? vec3(0.30, 0.09, 0.07) : pick < 2.0 ? vec3(0.34, 0.25, 0.14) : pick < 3.0 ? vec3(0.12, 0.17, 0.25)
		: pick < 4.0 ? vec3(0.16, 0.2, 0.11) : pick < 5.0 ? vec3(0.4, 0.34, 0.26) : vec3(0.2, 0.13, 0.1);
	tone *= 0.7 + fract(seed * 31.0) * 0.6;
	tone = mix(tone, vec3(0.62 + fract(seed * 17.0) * 0.38), COLOR.a);
}
void fragment() {
	// MSAA 會把細長三角面邊緣的頂點色外推成負數，光暈再把它抹成黑塊，所以先夾住
	vec4 paint = clamp(COLOR, 0.0, 1.0);
	ALBEDO = paint.rgb * max(tone, vec3(0.0));
	ROUGHNESS = 1.0;
}
"""
	_carve()


static func _carve() -> void:
	_carved = Shader.new()
	_carved.code = """
shader_type spatial;
uniform vec3 base : source_color;
varying vec3 w; varying vec3 wn;
""" + NOISE_CODE + COVER_CODE + """
void vertex() { w = VERTEX; wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	// MSAA 會把細長三角面邊緣的頂點色外推成負數，光暈再把它抹成黑塊，所以先夾住
	vec4 paint = clamp(COLOR, 0.0, 1.0);
	float n = fbm(w.xy * 3.0 + w.z * 2.0);
	float fine = fbm(w.xy * 14.0 + w.zx * 11.0);
	ALBEDO = cover(paint.rgb * base * 1.7 * mix(0.7, 1.15, n) * mix(0.85, 1.1, fine), wn.y, n);
	METALLIC = clamp(UV.x, 0.0, 1.0);
	ROUGHNESS = clamp(UV.y, 0.05, 1.0);
	EMISSION = paint.rgb * paint.a * 2.0;
	NORMAL = bump(NORMAL, VERTEX, fine * 0.012);
}
"""


func _surface_mat(shader: Shader, c: Color, block := 0.55) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("base", c)
	m.set_shader_parameter("style", theme.get("style", 0))
	if shader == _stone:
		m.set_shader_parameter("block", block)
	return m


func _visuals() -> void:
	_shaders()
	var stone := _surface_mat(_stone, theme.stone)
	var dark := _surface_mat(_stone, theme.dark, 0.7)
	var ground := CylinderMesh.new()
	ground.top_radius = HALF
	ground.bottom_radius = HALF
	ground.height = 0.4
	ground.radial_segments = 96
	_solid(ground, _surface_mat(_ground, theme.floor), Vector3(0, -0.2, 0))
	for q in platforms:
		var mid := Vector3(q.get_center().x, PLATFORM_H / 2, q.get_center().y)
		_box(Vector3(q.size.x, PLATFORM_H, q.size.y), stone, mid)
		for sx in [-1, 1]: # 四角小燈柱，讓高台邊緣好辨認
			for sz in [-1, 1]:
				var at: Vector3 = mid + Vector3(sx * (q.size.x / 2 - 0.12), PLATFORM_H / 2 + 0.09, sz * (q.size.y / 2 - 0.12))
				_deco(_boxmesh(Vector3(0.24, 0.18, 0.24)), dark, at)
	for rp in ramps:
		var m := PrismMesh.new()
		m.left_to_right = 1.0
		m.size = Vector3(3, PLATFORM_H, 2.5)
		var n := _solid(m, stone, Vector3(rp.rect.get_center().x, PLATFORM_H / 2, rp.rect.get_center().y))
		n.rotation.y = atan2(rp.dir.y, -rp.dir.x)
	for b in blocks:
		var c: Vector2 = b.rect.get_center()
		var tall: bool = b.h > 2
		var box := _box(Vector3(b.rect.size.x, b.h, b.rect.size.y), stone, Vector3(c.x, b.h / 2, c.y))
		if b.kind == "halls":
			_deco(_boxmesh(Vector3(b.rect.size.x + 0.2, 0.22, b.rect.size.y + 0.2)), dark, Vector3(c.x, b.h, c.y))
			continue
		box.hide() # 只留碰撞給滑鼠點
		var turn := randi() % 4 * PI / 2 if tall else (0.0 if b.rect.size.x > b.rect.size.y else PI / 2)
		_prop(("pillar%d" if tall else "wall%d") % randi_range(1, 2), Vector3(c.x, 0, c.y), turn, theme.stone)
	_litter()
	_dressing()
	_stands(stone, dark)
	_torches(dark)
	_gates(stone, dark)
	_sky()


func _stands(stone: Material, dark: Material) -> void:
	var spots: Array[Transform3D] = []
	for tier in 5:
		var rad := HALF + 0.55 + tier * 1.5
		var h := 1.5 + tier * 0.95
		var tube := _tube(rad, rad + 1.52, h)
		var n := MeshInstance3D.new() # 階梯：一圈比一圈高的環
		n.mesh = tube
		n.material_override = dark if tier == 0 else stone
		n.position.y = -0.3
		add_child(n)
		if tier == 0:
			continue
		var count := int(rad * 8)
		for i in count:
			var a := TAU * i / count
			if absf(sin(a)) > 0.985 or fmod(i * 7.13 + tier * 3.7, 10.0) > 7.6:
				continue
			var at := Vector3(cos(a), 0, sin(a)) * (rad + 0.75) + Vector3.UP * (h - 0.3)
			spots.append(Transform3D(Basis(Vector3.UP, PI / 2 - a).scaled(Vector3.ONE * (0.85 + fmod(i * 3.7, 1.0) * 0.3)), at))
	_crowd_mat.shader = _crowd
	for kind in 6:
		var mine := range(kind, spots.size(), 6)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _prop_mesh("crowd%d" % kind)
		mm.instance_count = mine.size()
		for i in mine.size():
			mm.set_instance_transform(i, spots[mine[i]])
		var crowd := MultiMeshInstance3D.new()
		crowd.multimesh = mm
		crowd.layers = 2
		crowd.material_override = _crowd_mat
		crowd.set_instance_shader_parameter("group", float(kind))
		crowd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(crowd)
	var cap := MeshInstance3D.new() # 圍牆頂的石簷
	cap.mesh = _tube(HALF + 0.4, HALF + 1.0, 0.2)
	cap.material_override = stone
	cap.position.y = 1.2
	add_child(cap)
	for i in 40: # 圍牆的壁柱
		var a := TAU * (i + 0.5) / 40
		if absf(sin(a)) < 0.975:
			_deco(_boxmesh(Vector3(0.24, 1.25, 0.42)), stone, Vector3(cos(a), 0, sin(a)) * (HALF + 0.5) + Vector3.UP * 0.6).rotation.y = -a


static func _prop_mesh(id: String) -> Mesh:
	if not _props.has(id):
		var n: Node = load("res://models/props/%s.glb" % id).instantiate()
		_props[id] = (n.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		n.free()
	return _props[id]


## 擺一個 models/props 裡的物件；顏色是頂點色乘上 tint
func _prop(id: String, at: Vector3, yaw: float, tint := Color.WHITE, size := 1.0) -> MeshInstance3D:
	var n := _deco(_prop_mesh(id), _prop_mat(tint), at)
	n.rotation.y = yaw
	n.scale = Vector3.ONE * size
	return n


func _prop_mat(tint: Color) -> ShaderMaterial:
	if not _tints.has(tint):
		_tints[tint] = _surface_mat(_carved, tint)
	return _tints[tint]


## 場邊的碎石、舊兵器和骨頭。都很小或貼著圍牆，不影響走位
func _litter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in 34:
		var a := rng.randf() * TAU
		if absf(sin(a)) < 0.96:
			var big := i < 14
			_prop("rock%d" % rng.randi_range(1, 3), Vector3(cos(a), 0, sin(a)) * (rng.randf_range(HALF - 0.5, HALF - 0.2) if big else rng.randf_range(3, HALF - 1)), rng.randf() * TAU, theme.stone, rng.randf_range(0.4, 0.85) if big else rng.randf_range(0.08, 0.2))
	for id in ["relic1", "relic1", "relic2", "relic2", "relic3", "relic3", "skull", "skull", "skull"]:
		var a := rng.randf() * TAU
		if absf(sin(a)) < 0.96:
			_prop(id, Vector3(cos(a), 0, sin(a)) * rng.randf_range(HALF - 0.6, HALF - 0.3), rng.randf() * TAU)


## 各場地自己的景物：場邊一圈小的，看台後面一圈高的。都在走不到的地方
func _dressing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var set_: Array = [
		[["cactus1", "jar", "cactus2", "jar"], ["palm"], Color(0.62, 0.6, 0.58), 1.25],
		[["lamp"], ["tree1", "tree2"], Color("56627c"), 1.5],
		[["obsid1", "obsid2"], ["obsid1", "obsid2"], Color(0.6, 0.6, 0.6), 4.5],
		[["ice1", "ice2"], ["tree1", "tree2"], Color(0.6, 0.6, 0.6), 1.5],
		[["tomb1", "candle", "tomb2", "tomb3", "candle"], ["dead1", "dead2"], Color("64706a"), 1.3],
		[["jar", "tomb3", "fern1", "lamp", "fern2"], ["palm", "tree1", "palm"], Color(0.5, 0.62, 0.45), 1.35],
		[["spire1", "relic2", "spire2"], ["spire1", "spire2"], Color("6a7088"), 3.2],
	][theme.get("style", 0)]
	for i in 20:
		var a := TAU * (i + 1.0) / 20 + rng.randf_range(-0.06, 0.06)
		if absf(sin(a)) > 0.92 or i % 2 == 0 and set_[0].size() == 1:
			continue
		var id: String = set_[0][i % set_[0].size()]
		var size := rng.randf_range(0.75, 1.0) * (0.55 if sin(a) > 0.35 else 1.0) # 靠鏡頭那側放小的，不擋人
		_prop(id, Vector3(cos(a), 0, sin(a)) * (HALF - 0.25), -a - PI / 2, theme.stone if id.begins_with("tomb") or id == "lamp" else Color(0.6, 0.6, 0.6), size)
	for i in 22:
		var a := TAU * i / 22 + rng.randf_range(-0.1, 0.1)
		if sin(a) < 0.55: # 鏡頭後面看不到，不放
			_prop(set_[1][i % set_[1].size()], Vector3(cos(a), 0, sin(a)) * rng.randf_range(HALF + 9, HALF + 12) + Vector3.UP * 2.5, rng.randf() * TAU, set_[2], set_[3] * rng.randf_range(0.8, 1.25))
	if theme.get("style", 0) == 1:
		var moon := QuadMesh.new()
		moon.size = Vector2(22, 22)
		var m := Fx.glow_mat(Fx.tex("moon"))
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.disable_fog = true
		m.albedo_color = Color(0.85, 0.92, 1.0)
		_deco(moon, m, Vector3(-16, 19, -52)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _tube(inner: float, outer: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 72
	for i in n:
		var a := TAU * i / n
		var b := TAU * (i + 1) / n
		var pa := Vector3(cos(a), 0, sin(a))
		var pb := Vector3(cos(b), 0, sin(b))
		var up := Vector3.UP * h
		for q in [[pa * inner + up, pb * inner + up, pb * outer + up, pa * outer + up, Vector3.UP], [pa * inner, pb * inner, pb * inner + up, pa * inner + up, -(pa + pb).normalized()]]:
			st.set_normal(q[4])
			for k in [0, 2, 1, 0, 3, 2]:
				st.add_vertex(q[k])
	var mesh := st.commit()
	return mesh


func _torches(dark: Material) -> void:
	for i in 10:
		var a := TAU * (i + 0.5) / 10
		var at := Vector3(cos(a), 0, sin(a)) * (HALF - 0.05)
		_prop("brazier", at, -a)
		var fire := Fx.particles(theme.get("torch", Color("ff7a2e")), {"n": 16, "life": 0.7, "speed": 1.1, "dir": Vector3.UP, "spread": 9.0, "gravity": 1.4, "size": 1.05, "hot": 0.95, "tex": "ghost" if theme.has("torch") else "flame", "up": true, "loop": true, "damp": 0.1, "box": Vector3(0.2, 0.02, 0.2)})
		fire.position = at + Vector3.UP * 2.25
		add_child(fire)
		if Settings.quality == 0 and i % 2:
			continue
		var l := OmniLight3D.new()
		l.light_color = theme.get("torch", Color("ffb27a"))
		l.light_energy = 1.7
		l.omni_range = 9.0
		l.position = at * 0.96 + Vector3.UP * 2.8
		l.shadow_enabled = Settings.quality > 0 and i % 2 == 0
		l.shadow_blur = 2.0
		add_child(l)
	for i in 10:
		var a := TAU * i / 10
		if absf(sin(a)) > 0.9:
			continue
		var at := Vector3(cos(a), 0, sin(a)) * (HALF + 0.5)
		var cloth := ShaderMaterial.new()
		cloth.shader = _flag_shader()
		cloth.set_shader_parameter("base", Color(theme.get("flags", ["8a1f1b", "a87e2a"])[i % 2]))
		cloth.set_shader_parameter("mark", Look.icon(["sword", "crown", "skull", "shield", "axe"][i % 5]))
		_deco(_cyl(0.05, 0.07, 4.4), dark, at + Vector3.UP * 2.1)
		_deco(_boxmesh(Vector3(0.08, 0.09, 1.3)), dark, at + Vector3.UP * 4.1).rotation.y = -a
		var sheet := PlaneMesh.new()
		sheet.orientation = PlaneMesh.FACE_Z
		sheet.size = Vector2(1.1, 2.3)
		sheet.subdivide_depth = 14
		sheet.subdivide_width = 6
		_deco(sheet, cloth, at * 0.992 + Vector3.UP * 2.92).rotation.y = -PI / 2 - a


static func _flag_shader() -> Shader:
	if _flag == null:
		_flag = Shader.new()
		_flag.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base : source_color;
uniform sampler2D mark : source_color, filter_linear_mipmap;
void vertex() {
	float k = UV.y;
	VERTEX.z += sin(TIME * 2.2 + UV.y * 5.0 + UV.x * 2.0 + MODEL_MATRIX[3].x) * 0.13 * k;
	VERTEX.x += sin(TIME * 1.4 + UV.y * 3.0) * 0.03 * k;
}
void fragment() {
	if (UV.y > 0.9 + 0.1 * abs(UV.x - 0.5) * 2.0) { discard; } // 燕尾
	vec2 q = (UV - vec2(0.5, 0.42)) * vec2(1.0, 2.1) / 0.62 + 0.5;
	float ink = all(greaterThan(q, vec2(0.0))) && all(lessThan(q, vec2(1.0))) ? texture(mark, q).a : 0.0;
	float hem = step(0.42, abs(UV.x - 0.5)) * step(abs(UV.x - 0.5), 0.46);
	float weave = 0.92 + 0.08 * sin(UV.x * 220.0) * sin(UV.y * 420.0);
	ALBEDO = mix(base, vec3(0.75, 0.6, 0.3), max(ink * 0.85, hem)) * weave * (0.75 + 0.25 * sin(UV.x * 9.0 + UV.y * 3.0));
	ROUGHNESS = 0.95;
	BACKLIGHT = base * 0.35;
}
"""
	return _flag


func _gates(stone: Material, dark: Material) -> void:
	for sz in [-1, 1]:
		var at := Vector3(0, 0, sz * (HALF + 0.9))
		var keep := get_child_count()
		for sx in [-1, 1]:
			_deco(_boxmesh(Vector3(1.0, 5.2, 1.8)), stone, at + Vector3(sx * 2.2, 2.3, 0))
			_deco(_boxmesh(Vector3(1.25, 0.35, 2.0)), dark, at + Vector3(sx * 2.2, 4.9, 0))
		_deco(_boxmesh(Vector3(5.4, 0.9, 1.9)), stone, at + Vector3(0, 4.3, 0))
		_deco(_boxmesh(Vector3(3.6, 4.0, 0.2)), _flat(Color("0b090c")), at + Vector3(0, 1.9, sz * 0.5))
		for i in 7:
			_deco(_boxmesh(Vector3(0.09, 3.9, 0.09)), _flat(Color("3b3a40"), 0.7), at + Vector3(-1.5 + i * 0.5, 1.9, 0))
		for sx in [-1, 1]:
			var foot := Vector3(sx * 4.1, 1.2, sz * (HALF + 1.05))
			_deco(_boxmesh(Vector3(1.5, 0.7, 1.5)), dark, foot + Vector3.UP * 0.35)
			_statue("fighter" if sx < 0 else "barbarian", foot + Vector3.UP * 0.7, PI if sz < 0 else 0.0)
		gates.append({"side": sz, "parts": get_children().slice(keep)})


## 把英雄模型換成石頭材質，舉起武器當雕像
func _statue(id: String, at: Vector3, yaw: float) -> void:
	var n: Node3D = load("res://models/%s.glb" % id).instantiate()
	for m: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		m.material_override = _statue_mat()
	n.position = at
	n.rotation.y = yaw
	n.scale = Vector3.ONE * 1.9
	add_child(n)
	n.find_child("arm_r").rotation = Vector3(2.5, 0, 0.35)
	n.find_child("fore_r").rotation.x = 0.5
	n.find_child("arm_l").rotation = Vector3(0.4, 0, -0.35)
	n.find_child("fore_l").rotation.x = 0.7


func _statue_mat() -> ShaderMaterial:
	if not _tints.has("statue"):
		var m := ShaderMaterial.new()
		m.shader = _stone
		m.set_shader_parameter("base", theme.stone.lightened(0.15))
		m.set_shader_parameter("style", theme.get("style", 0))
		m.set_shader_parameter("block", 40.0) # 夠大就看不到磚縫
		_tints["statue"] = m
	return _tints["statue"]


## 倒下或重擊時全場歡呼一陣
func uproar() -> void:
	Sound.play("cheer", -7.0)
	create_tween().tween_method(cheer, 0.95, 0.25, 2.4)


## 觀眾跳動的幅度
func cheer(amount: float) -> void:
	_crowd_mat.set_shader_parameter("hype", amount)


## 鏡頭繞到大門後面時把它藏起來，不擋視線
func hide_near_gate(eye: Vector3) -> void:
	for g in gates:
		for n in g.parts:
			n.visible = eye.z * g.side < HALF - 4.0


func _sky() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 38, 0)
	sun.light_color = theme.sun
	sun.light_energy = theme.energy
	sun.shadow_enabled = true
	sun.shadow_blur = 1.4
	# 不要開 light_angular_distance：近看時臉上會出現黑色網點
	sun.directional_shadow_max_distance = 70 if Settings.quality else 45
	if Settings.quality == 0:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = theme.sky
	# 天空偏環境色、地面反彈暖光；金屬也才有東西可以反射
	var dome := ProceduralSkyMaterial.new()
	dome.sky_top_color = theme.ambient
	dome.sky_horizon_color = theme.ambient.lerp(theme.sun, 0.45)
	dome.ground_horizon_color = theme.floor.lerp(theme.sun, 0.3)
	dome.ground_bottom_color = theme.floor.darkened(0.45)
	dome.sun_angle_max = 12.0
	env.sky = Sky.new()
	env.sky.sky_material = dome
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 0.8
	if Settings.quality:
		env.ssil_enabled = true # 火光與地面顏色會染到旁邊的東西
		env.ssil_intensity = 1.2
		env.ssil_radius = 4.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = Settings.quality > 0
	env.glow_intensity = 0.75
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.05
	env.ssao_enabled = Settings.quality > 0
	env.ssao_intensity = 2.4
	env.ssao_radius = 0.9
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = theme.fog.darkened(0.35)
	env.fog_depth_begin = 30.0
	env.fog_depth_end = 68.0
	env.fog_density = 0.9
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.1
	if Settings.quality: # 火光與陽光在空氣裡的光暈
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.005
		env.volumetric_fog_albedo = theme.fog.lerp(Color(0.75, 0.75, 0.75), 0.8)
		env.volumetric_fog_anisotropy = 0.5
		env.volumetric_fog_length = 48.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var snow: bool = theme.mote == Color.WHITE
	var motes := Fx.particles(theme.mote, {"n": 260 if snow else 110, "life": 7.0, "speed": 0.6, "gravity": -0.25 if snow else 0.05, "size": 0.09, "loop": true, "box": Vector3(HALF + 1, 4, HALF + 1), "damp": 0.0, "hot": 1.2 if snow else 1.8})
	motes.position.y = 4.5
	motes.preprocess = 6.0
	motes.visibility_aabb = AABB(Vector3(-HALF - 3, -8, -HALF - 3), Vector3(HALF * 2 + 6, 16, HALF * 2 + 6))
	add_child(motes)


func _flat(c: Color, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metallic
	m.roughness = 0.6 if metallic > 0 else 1.0
	return m


func _boxmesh(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _cyl(top_r: float, bottom_r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = h
	return m


## 純裝飾，不擋滑鼠
func _deco(mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	add_child(n)
	return n


func _box(size: Vector3, mat: Material, at: Vector3) -> MeshInstance3D:
	return _solid(_boxmesh(size), mat, at)


func _solid(mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var n := _deco(mesh, mat, at)
	n.create_trimesh_collision()
	return n
