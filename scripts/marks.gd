class_name Marks
extends Node3D
## 地面上的操作指示：可走範圍、路徑、技能範圍、腳下的陣營圈。全部貼著地形投影。

const TEAM := [Color("4aa3ff"), Color("ff4f3d"), Color("d8b25c")]

var battle: Battle
var _rings := {} # Unit -> Decal
var _reach := Decal.new()
var _area := Decal.new()
var _sign := Decal.new() # 範圍圈裡慢慢轉的符文
var _lane := Decal.new()
var _lines := MeshInstance3D.new()
var _mesh := ImmediateMesh.new()
var _reach_key := []
var _t := 0.0


func _ready() -> void:
	_reach.size = Vector3(Arena.HALF * 2, 6, Arena.HALF * 2)
	_reach.cull_mask = 1
	_reach.normal_fade = 0.6
	_reach.upper_fade = 0.001
	_reach.lower_fade = 0.001
	_reach.modulate = Color("58b8ff")
	_reach.emission_energy = 0.55
	add_child(_reach)
	for o in [[_area, "disc", 1.6], [_sign, "rune", 0.9], [_lane, "lane", 1.3]]:
		var d: Decal = o[0]
		d.texture_albedo = Fx.tex(o[1])
		d.texture_emission = Fx.glow_tex(o[1])
		d.cull_mask = 1
		d.normal_fade = 0.6
		d.emission_energy = o[2]
		d.upper_fade = 0.01
		d.lower_fade = 0.01
		add_child(d)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lines.mesh = _mesh
	_lines.material_override = m
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lines)


func _process(dt: float) -> void:
	_t += dt
	_update_rings()
	_update_reach()
	_update_aim()


func _update_rings() -> void:
	var hits: Array = battle.aim.get("hits", [])
	for u in _rings.keys():
		if not is_instance_valid(u) or not battle.units.has(u):
			_rings[u].queue_free()
			_rings.erase(u)
	for u in battle.units:
		if u.team == 2 and not hits.has(u):
			if _rings.has(u):
				_rings[u].visible = false
			continue
		if not _rings.has(u):
			var x := Decal.new()
			x.texture_albedo = Fx.tex("ring")
			x.texture_emission = Fx.glow_tex("ring")
			x.cull_mask = 1
			x.normal_fade = 0.6
			x.upper_fade = 0.01
			x.lower_fade = 0.01
			add_child(x)
			_rings[u] = x
		var ring: Decal = _rings[u]
		ring.visible = u.alive()
		var main: bool = u == battle.active
		var r := 0.62 * u.size
		var c: Color = TEAM[u.team]
		ring.emission_energy = 0.8
		if hits.has(u):
			r *= 1.25 + sin(_t * 9) * 0.07
			c = Color("ff7a3a") if u.team != battle.active.team else Color("6fd0ff")
			if battle.aim.get("friends", []).has(u): # 會誤傷的隊友：急促閃紅
				c = Color("ff2a1e").lerp(Color("ffd0c0"), 0.5 + 0.5 * sin(_t * 14))
			ring.emission_energy = 3.0
		elif main:
			r *= 1.2 + sin(_t * 4) * 0.05
			c = Color("ffd873")
			ring.emission_energy = 2.4
		ring.modulate = c
		ring.size = Vector3(r * 2, 1.4, r * 2)
		ring.position = u.position
	return


func _update_reach() -> void:
	var u := battle.active
	_reach.visible = u != null and not battle.busy and battle.selected.is_empty() and u.move > 0.3
	if not _reach.visible:
		return
	var key := [u, u.position, u.move]
	if key != _reach_key:
		_reach_key = key
		var img := battle.arena.reach_image(u.position, u.move, battle.others(u))
		_reach.texture_albedo = ImageTexture.create_from_image(img)
		_reach.texture_emission = Fx.blacken(img)


func _update_aim() -> void:
	_mesh.clear_surfaces()
	var a := battle.aim
	var u := battle.active
	_area.visible = false
	_sign.visible = false
	_lane.visible = false
	if u == null or battle.busy:
		return
	var s: Dictionary = battle.selected
	if not s.is_empty() and s.rng > 2.5:
		_circle(u.position, s.rng, Color(1, 1, 1, 0.4), 0.05)
	if a.is_empty():
		return
	var good: bool = a.get("ok", false)
	if a.has("full"):
		_ribbon(a.full, Color(0.9, 0.25, 0.2, 0.75), 0.05)
	if a.has("path") and a.path.size() > 1:
		var warn: bool = not a.get("threat", []).is_empty() or not a.get("hazard", []).is_empty()
		_ribbon(a.path, Color(1.0, 0.72, 0.25, 0.95) if warn else Color(0.55, 1.0, 0.65, 0.95), 0.11)
		_circle(a.path[-1], 0.45, Color(0.8, 1.0, 0.85, 0.95), 0.07)
	if a.has("s"):
		var c: Color = Data.ELEMS[a.s.elem].color if good else Color("d9483b")
		if good and (a.s.has("allies") or a.s.has("heal")):
			c = Color("7fe6a0")
		var from: Vector3 = a.path[-1] if a.path.size() > 0 else u.position
		if a.s.has("cone"): # 扇形：畫外框
			var dir: Vector3 = ((battle.line_end(a.s, from, a.p) - from) * Vector3(1, 0, 1)).normalized() * a.s.rng
			var pts := PackedVector3Array([battle.arena.grounded(from)])
			for i in 17:
				pts.append(battle.arena.grounded(from + dir.rotated(Vector3.UP, lerpf(-a.s.cone, a.s.cone, i / 16.0))))
			pts.append(pts[0])
			_ribbon(pts, c, 0.09)
		elif a.s.has("line"):
			var end := battle.line_end(a.s, from, a.p)
			_lane.visible = true
			_lane.modulate = c
			_lane.size = Vector3(a.s.line * 2, 5, from.distance_to(end))
			_lane.position = (from + end) / 2
			_lane.rotation.y = atan2(from.x - end.x, from.z - end.z)
		elif a.s.r > 0:
			_area.visible = true
			_area.modulate = c
			_area.position = from if a.s.tgt == "self" else a.p
			_area.size = Vector3(a.s.r * 2, 5, a.s.r * 2)
			if a.s.g.has("ring"): # 內圈打不到
				_circle(_area.position, a.s.r / 2, Color(1, 1, 1, 0.9), 0.06)
			_sign.visible = true
			_sign.modulate = c
			_sign.position = _area.position
			_sign.size = _area.size * Vector3(0.72, 1, 0.72)
			_sign.rotation.y = _t * 0.5
		if good and a.s.tgt != "self" and not a.s.has("line") and from.distance_to(a.p) > 2.5:
			_flight(from + Vector3.UP * 1.3, a.t.position + Vector3.UP * a.t.size if a.t else a.p, a.s.has("item"), c)


## 出手路線：往目標流動的虛線。丟出去的東西走拋物線，和實際演出同高
func _flight(from: Vector3, to: Vector3, lob: bool, c: Color) -> void:
	var far := from.distance_to(to)
	var high := 2.0 + far * 0.16 if lob else 0.0
	var spot := func(k: float) -> Vector3: return from.lerp(to, k) + Vector3.UP * sin(k * PI) * high
	var n := int(far / 0.6)
	for i in n:
		var k := (i + fposmod(_t * 2.0, 1.0)) / n
		var fade := smoothstep(0.0, 0.12, k) * smoothstep(1.0, 0.9, k)
		_ribbon(PackedVector3Array([spot.call(k), spot.call(minf(1.0, k + 0.5 / n))]), Color(c.lightened(0.4), 0.85 * fade), 0.045)


func _circle(mid: Vector3, r: float, color: Color, width: float) -> void:
	var pts := PackedVector3Array()
	for i in 65:
		pts.append(battle.arena.grounded(mid + Vector3(cos(TAU * i / 64), 0, sin(TAU * i / 64)) * r))
	_ribbon(pts, color, width)


func _ribbon(pts: PackedVector3Array, color: Color, half: float) -> void:
	if pts.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in pts.size():
		var dir := pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]
		dir.y = 0
		var side := dir.normalized().cross(Vector3.UP) * half
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(pts[i] + side + Vector3.UP * 0.07)
		_mesh.surface_set_color(color)
		_mesh.surface_add_vertex(pts[i] - side + Vector3.UP * 0.07)
	_mesh.surface_end()
