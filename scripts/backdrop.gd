class_name Backdrop
extends Node3D
## 選單後面的 3D 場景。標題用競技場環繞鏡頭，營地用營火與隊伍。

var cam := Camera3D.new()
var _t := 0.0
var _camp := false
var _still := false


static func title() -> Backdrop:
	var b := Backdrop.new()
	var a := Arena.new()
	a.theme = Data.THEMES.values().pick_random()
	b.add_child(a)
	a._visuals() # 不蓋障礙物，留空場給主角
	var boss: String = Data.BOSS_ORDER.pick_random().pick_random()
	b._actor(Data.ENEMIES[boss], boss, 1, Vector3(2.6, 0, -3.4), PI + 0.35)
	var cast := Data.CLASSES.keys()
	cast.shuffle()
	for i in 4:
		b._actor(Data.CLASSES[cast[i]], cast[i], 0, Vector3(0.3 + i * 1.35, 0, 0.9 - absf(i - 1.5) * 0.5), PI + 0.45 - i * 0.12)
	# 主角的主光與背光，跟場景主題無關，臉永遠看得清
	for o in [[Vector3(-3.2, 4.2, 6.5), Color("ffdcb4"), 5.0, 0.0], [Vector3(6.0, 4.0, -5.0), Color("8fb8ff"), 7.0, 1.0]]:
		var l := SpotLight3D.new()
		l.light_color = o[1]
		l.light_energy = o[2]
		l.spot_range = 16.0
		l.spot_angle = 32.0
		l.shadow_enabled = Settings.quality > 0 and o[3] == 0.0
		l.look_at_from_position(o[0], Vector3(2.2, 1.0, 0))
		b.add_child(l)
	return b


## 戰敗：隊伍倒在場上，打贏的敵人站在後面
static func fallen(party: Array[Unit], foes: Array) -> Backdrop:
	var b := Backdrop.new()
	b._still = true
	var a := Arena.new()
	a.theme = Data.THEMES.ember.duplicate()
	a.theme.energy = 0.55
	b.add_child(a)
	a._visuals()
	for i in party.size():
		var u := b._actor(Data.CLASSES[party[i].cls], party[i].cls, 0, Vector3(-2.9 + i * 1.95, 0, 1.3 - absf(i - 1.5) * 0.5), PI + [0.5, -0.35, 0.25, -0.5][i])
		u.body.set_down(true)
	var row := foes.slice(0, 5)
	for i in row.size():
		b._actor(Data.ENEMIES[row[i]], row[i], 1, Vector3((i - (row.size() - 1) / 2.0) * 2.8, 0, -3.6 + absf(i - (row.size() - 1) / 2.0) * 0.5), PI)
	var l := SpotLight3D.new()
	l.light_color = Color("ffd0a0")
	l.light_energy = 9.0
	l.spot_range = 18.0
	l.spot_angle = 34.0
	l.shadow_enabled = Settings.quality > 0
	l.look_at_from_position(Vector3(-3.0, 8.5, 5.0), Vector3(0, 0, -0.8))
	b.add_child(l)
	return b


static func camp(party: Array[Unit]) -> Backdrop:
	var b := Backdrop.new()
	b._camp = true
	b._make_camp(party)
	return b


func _ready() -> void:
	add_child(cam)
	cam.fov = 40 if not _still else 36
	cam.h_offset = 0.45 if _camp else 0.0
	if Settings.quality: # 背景稍微失焦，主角才跳得出來
		var lens := CameraAttributesPractical.new()
		lens.dof_blur_far_enabled = true
		lens.dof_blur_far_distance = 14.0 if _camp else (17.0 if _still else 10.0)
		lens.dof_blur_far_transition = 8.0
		lens.dof_blur_amount = 0.07
		cam.attributes = lens
	_process(0)


func _process(dt: float) -> void:
	_t += dt
	if _camp:
		cam.look_at_from_position(Vector3(sin(_t * 0.12) * 1.4, 2.7, 10.0), Vector3(0, 1.0, 0))
	elif _still:
		cam.look_at_from_position(Vector3(sin(_t * 0.1) * 0.9, 3.9, 10.6), Vector3(0, 0.15, 0))
	else:
		var a := sin(_t * 0.13) * 0.28 + 0.1
		cam.look_at_from_position(Vector3(sin(a) * 6.9, 1.9 + sin(_t * 0.17) * 0.35, cos(a) * 6.9), Vector3(0.6, 1.35, 0))


func _actor(from: Dictionary, id: String, side: int, at: Vector3, yaw: float) -> Unit:
	var u := Unit.make(id, from, side)
	add_child(u)
	u.position = at
	u.rotation.y = yaw
	return u


func _make_camp(party: Array[Unit]) -> void:
	var a := Arena.new() # 只借用它的材質與天空
	a.theme = Data.THEMES.night.duplicate()
	a.theme.energy = 0.45
	a.theme.mote = Color("ffb35c")
	add_child(a)
	Arena._shaders()
	var grass := a._surface_mat(Arena._ground, Color("4a5238"))
	grass.set_shader_parameter("half_size", 60.0)
	a._deco(a._cyl(40, 40, 0.2), grass, Vector3(0, -0.1, 0))
	a._sky()
	var wood := a._flat(Color("4a2f1c"))
	for i in 5:
		var log_mesh := a._deco(a._cyl(0.09, 0.11, 1.3), wood, Vector3(0, 0.16, 0))
		log_mesh.rotation = Vector3(PI / 2 - 0.25, TAU * i / 5, 0)
	for i in 11:
		a._prop("rock%d" % (i % 3 + 1), Vector3(cos(TAU * i / 11), 0, sin(TAU * i / 11)) * 0.85, i * 1.7, Color("6a6a70"), 0.42)
	for o in [{"n": 30, "life": 0.75, "hot": 0.9, "speed": 1.2, "dir": Vector3.UP, "spread": 9.0, "gravity": 1.4, "size": 1.25, "tex": "flame", "up": true, "loop": true, "box": Vector3(0.28, 0.02, 0.28), "damp": 0.1},
			{"n": 26, "life": 2.6, "speed": 2.2, "dir": Vector3.UP, "spread": 22.0, "gravity": 0.3, "size": 0.06, "loop": true, "box": Vector3(0.3, 0.02, 0.3), "damp": 0.1}]:
		var p := Fx.particles(Color("ff7022"), o)
		p.position.y = 0.2
		add_child(p)
	var l := OmniLight3D.new()
	l.light_color = Color("ff9a4a")
	l.light_energy = 6.0
	l.omni_range = 15.0
	l.shadow_enabled = true
	l.position.y = 1.3
	add_child(l)
	var tw := create_tween().set_loops()
	tw.tween_property(l, "light_energy", 4.6, 0.17)
	tw.tween_property(l, "light_energy", 6.4, 0.23)
	for i in party.size():
		var ang := lerpf(-1.05, 1.05, i / maxf(1, party.size() - 1.0))
		var at := Vector3(sin(ang) * 2.35, 0, -cos(ang) * 1.9)
		var fig := Figure.new()
		fig.build(party[i])
		add_child(fig)
		fig.position = at
		fig.rotation.y = atan2(at.x, at.z) # 面向營火
	for x in [-5.2, 5.4]:
		a._prop("tent", Vector3(x, 0, -3.4), PI + x * 0.09, Color("8a5a40") if x < 0 else Color("5c5f7e"))
	for o in [["relic1", Vector3(-2.9, 0, -1.6)], ["relic3", Vector3(3.3, 0, -1.9)], ["relic2", Vector3(-3.4, 0, 0.6)], ["rock1", Vector3(3.6, 0, 1.4)], ["rock2", Vector3(-4.2, 0, 2.2)]]:
		a._prop(o[0], o[1], o[1].x * 2.0)
	for i in 34:
		var ang := lerpf(PI * 1.06, TAU * 0.97, i / 33.0)
		var rad := 11.0 + fmod(i * 5.3, 7.0)
		var at := Vector3(cos(ang) * rad, 0, sin(ang) * rad)
		var h := 4.0 + fmod(i * 2.9, 3.0)
		a._prop("tree%d" % (i % 2 + 1), at, i * 2.1, Color("4c6a56"), h / 4.6)
