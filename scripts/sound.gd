class_name Sound
extends Node
## 音效與音樂。沒有放進場景時（自動測試）所有呼叫都不做事。

const VARY := ["hit", "hit_metal", "hit_bone", "hit_wood", "hit_ghost", "parry", "swing", "arrow", "fire", "miss", "zap", "ice", "step", "click"]

static var host: Sound
var _pool: Array[AudioStreamPlayer] = []
var _placed: Array[AudioStreamPlayer3D] = [] # 有方位的聲音，只分左右、不隨距離變小
var _music := AudioStreamPlayer.new()
var _crowd := AudioStreamPlayer.new() # 場邊觀眾的嘈雜聲
var _next := 0
var _cache := {}
var _tune := ""
var _last := {}


func _ready() -> void:
	host = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	for i in 10:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p.attenuation_filter_cutoff_hz = 20500
		p.panning_strength = 0.7
		add_child(p)
		_placed.append(p)
	add_child(_music)
	add_child(_crowd)
	_crowd.stream = _load("crowd")
	if AudioServer.get_bus_effect_count(0) == 0: # 好幾個爆炸疊在一起時不破音
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())


func _exit_tree() -> void:
	if host == self:
		host = null


func _load(id: String) -> AudioStream:
	if not _cache.has(id):
		var path := "res://audio/%s.wav" % id
		_cache[id] = load(path) if ResourceLoader.exists(path) else null
		if (id == "crowd" or id.begins_with("music")) and _cache[id]:
			_cache[id].loop_mode = AudioStreamWAV.LOOP_FORWARD
			_cache[id].loop_end = int(_cache[id].get_length() * _cache[id].mix_rate)
	return _cache[id]


static func play(id: String, db := 0.0, at := Vector3.INF) -> void:
	if host == null or Settings.sfx <= 0:
		return
	var s := host._load(id)
	var now := Time.get_ticks_msec()
	if s == null or now - host._last.get(id, -999) < 45: # 同一瞬間打中多人只響一次
		return
	host._last[id] = now
	var pool: Array = host._placed if at.is_finite() else host._pool
	var p: Node = pool[host._next % pool.size()]
	host._next = (host._next + 1) % 80
	if at.is_finite():
		p.position = at
	p.stream = s
	p.volume_db = db + linear_to_db(Settings.sfx)
	p.pitch_scale = randf_range(0.92, 1.09) if id in VARY else 1.0
	p.play()


static func tune(id: String) -> void:
	if host == null or host._tune == id:
		return
	host._tune = id
	var fresh := host._load(id)
	var tw := host.create_tween()
	tw.tween_property(host._music, "volume_db", -50.0, 0.6)
	tw.tween_callback(func():
		host._music.stream = fresh
		if fresh:
			host._music.play()
		volumes())


static func crowd(on: bool) -> void:
	if host:
		host._crowd.playing = on
		volumes()


static func volumes() -> void:
	if host:
		host._crowd.volume_db = linear_to_db(maxf(0.0001, Settings.sfx)) - 17.0
		host._music.volume_db = linear_to_db(maxf(0.0001, Settings.music)) - 6.0
