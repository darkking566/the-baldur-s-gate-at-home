class_name Settings
## 玩家設定與歷來紀錄，存在 user:// 底下，和進度存檔分開。

const PATH := "user://settings.cfg"
const SPEEDS := [1.0, 1.5, 2.2]

static var music := 0.6
static var sfx := 0.8
static var shake := 1.0
static var pace := 0 # SPEEDS 的索引
static var fullscreen := false
static var quality := 1 # 0 省效能 / 1 高
static var seen_help := false
static var best := {} # 難度 -> 最多場數
static var unlocked := [] # 已達成的 Data.UNLOCKS
static var crowns := {} # 難度 -> 拿過幾次冠軍
static var kills := {} # 圖鑑：敵人代號 -> 遇過幾名
static var found := [] # 圖鑑：拿過的傳奇裝與寶石代號
static var file := PATH


static func speed() -> float:
	return SPEEDS[pace]


static func fetch() -> void:
	var c := ConfigFile.new()
	if c.load(file) != OK:
		return
	music = clampf(c.get_value("s", "music", music), 0, 1)
	sfx = clampf(c.get_value("s", "sfx", sfx), 0, 1)
	shake = clampf(c.get_value("s", "shake", shake), 0, 1)
	pace = clampi(c.get_value("s", "pace", pace), 0, SPEEDS.size() - 1)
	fullscreen = c.get_value("s", "fullscreen", fullscreen)
	quality = clampi(c.get_value("s", "quality", quality), 0, 1)
	seen_help = c.get_value("s", "seen_help", seen_help)
	best = c.get_value("s", "best", best)
	unlocked = c.get_value("s", "unlocked", unlocked)
	crowns = c.get_value("s", "crowns", crowns)
	kills = c.get_value("s", "kills", kills)
	found = c.get_value("s", "found", found)


static func keep() -> void:
	var c := ConfigFile.new()
	for k in ["music", "sfx", "shake", "pace", "fullscreen", "quality", "seen_help", "best", "unlocked", "crowns", "kills", "found"]:
		c.set_value("s", k, {"music": music, "sfx": sfx, "shake": shake, "pace": pace, "fullscreen": fullscreen, "quality": quality, "seen_help": seen_help, "best": best, "unlocked": unlocked, "crowns": crowns, "kills": kills, "found": found}[k])
	c.save(file)


static func apply() -> void:
	Engine.time_scale = speed()
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	var now := DisplayServer.window_get_mode()
	if fullscreen != (now == DisplayServer.WINDOW_MODE_FULLSCREEN):
		DisplayServer.window_set_mode(mode)
	var view := (Engine.get_main_loop() as SceneTree).root
	view.scaling_3d_scale = 1.0 if quality else 0.55
	view.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if quality else Viewport.SCALING_3D_MODE_FSR # 低解析度放大時補回邊緣
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if quality else Viewport.SCREEN_SPACE_AA_FXAA
	view.mesh_lod_threshold = 1.0 if quality else 5.0
	RenderingServer.directional_shadow_atlas_set_size(8192 if quality else 2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM if quality else RenderingServer.SHADOW_QUALITY_HARD)
	view.positional_shadow_atlas_size = 4096 if quality else 1024
	view.msaa_3d = Viewport.MSAA_4X if quality else Viewport.MSAA_DISABLED
	Sound.volumes()


## 有 need 的詞條與祝福要先解鎖才會出現
static func open(entry: Dictionary) -> bool:
	return not entry.has("need") or unlocked.has(entry.need)


static func unlock(ids: Array) -> void:
	unlocked.append_array(ids)
	keep()


## 回傳是否打破紀錄
static func record(difficulty: String, rounds: int) -> bool:
	if rounds <= best.get(difficulty, 0):
		return false
	best[difficulty] = rounds
	keep()
	return true
