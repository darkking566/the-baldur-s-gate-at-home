class_name Trail
extends MeshInstance3D
## 兵器揮過留下的光帶：每幀記下兵器尖端與中段的位置，連成一條漸淡的面。

const KEEP := 0.16 # 每一段光帶停留多久

var _blade: Node3D
var _tip := Vector3.ZERO
var _color: Color
var _path: Array = [] # [時間, 尖端, 中段]
var _t := 0.0


func follow(blade: Node3D, color: Color) -> void:
	_blade = blade
	_color = color
	var box: AABB = blade.get_aabb() if blade is MeshInstance3D else AABB(Vector3.ZERO, Vector3.UP)
	for i in 8: # 離握把最遠的一角就是尖端
		if box.get_endpoint(i).length() > _tip.length():
			_tip = box.get_endpoint(i)
	mesh = ImmediateMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	material_override = m


func _process(dt: float) -> void:
	_t += dt
	if _t < 0.55 and is_instance_valid(_blade) and _blade.is_inside_tree():
		_path.append([_t, _blade.global_transform * _tip, _blade.global_transform * (_tip * 0.45)])
	while _path and _t - _path[0][0] > KEEP:
		_path.pop_front()
	if _t > 0.55 + KEEP:
		queue_free()
		return
	mesh.clear_surfaces()
	if _path.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s in _path:
		var a: float = 1.0 - (_t - s[0]) / KEEP
		mesh.surface_set_color(Color(_color.r * 1.2, _color.g * 1.2, _color.b * 1.2, a * a * 0.45))
		mesh.surface_add_vertex(s[1])
		mesh.surface_set_color(Color(_color.r, _color.g, _color.b, 0.0))
		mesh.surface_add_vertex(s[2])
	mesh.surface_end()
