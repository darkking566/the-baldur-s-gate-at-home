extends Node
## 流程：標題 → 選隊伍 → 選挑戰 → 戰鬥 → 選挑戰……每三場進營地，直到全隊倒下。

const TABS := {"up": ["天賦", "star"], "gems": ["寶石", "crown"], "gear": ["裝備", "plate"], "shop": ["商店", "coin"], "items": ["道具", "potion"]}

var run: Run
var saved: Run # 標題讀到的存檔，按「繼續」才會接手
var battle: Battle
var picked: Array = []
var alts: Array = [] # 和 picked 一一對應：是否用另一套起手技能
var shown := "fighter" # 選隊伍時右側說明的職業
var difficulty := "normal"
var chosen: Unit # 營地裡目前選中的英雄
var tab := "up"
var node_at := "" # 天賦盤上選取的天賦
var skill_at := "" # 寶石頁選取的招式
var trade := [] # 三換一已經挑好的寶石

var layer := CanvasLayer.new()
var ui := Control.new()
var over := Control.new() # 暫停、設定、說明
var curtain := ColorRect.new()
var backdrop: Backdrop
var _scene := "" # 目前背景
var _shown_page := ""
var _shown_gold := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_juice)
	layer.layer = 5
	add_child(layer)
	for c in [ui, over]:
		c.theme = Look.theme()
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(c)
	curtain.color = Color.BLACK
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(curtain)
	add_child(Sound.new())
	Settings.fetch()
	Settings.apply()
	show_title()
	if not FileAccess.file_exists(Settings.file):
		_gauge()


## 第一次啟動時量兩秒幀數，跑不動就改用省效能
func _gauge() -> void:
	await get_tree().create_timer(2.0).timeout # 等著色程式編譯完
	for i in 2: # 連兩次都慢才算慢，免得把編譯著色程式的卡頓當成電腦不行
		var from := Engine.get_frames_drawn()
		await get_tree().create_timer(2.0).timeout
		if Settings.quality == 0 or _scene != "title" or Engine.get_frames_drawn() - from > 70 or not DisplayServer.window_is_focused():
			return
	Settings.quality = 0
	Settings.apply()
	Settings.keep()
	_scene = ""
	if _shown_page == "recruit": # 已經在選隊伍了，別把人踢回標題
		show_recruit()
		return
	show_title("這台電腦跑得有點慢，已改用「省效能」畫質，可以在設定裡改回來。")


## 英雄在營地時不在場景樹裡，關遊戲時要自己釋放
func _exit_tree() -> void:
	Engine.time_scale = 1.0
	for r in [run, saved]:
		if r:
			for u in r.party:
				if u.get_parent() == null:
					u.free()


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		if over.get_child_count() > 0:
			_close_over()
		elif battle:
			show_pause()


# ---------- 背景與轉場 ----------

func _fade(time := 0.5) -> void:
	curtain.modulate.a = 1.0
	create_tween().tween_property(curtain, "modulate:a", 0.0, time)


var _beaten_by := [] # 最後一場的敵人，戰敗畫面會站在後面

func _set_scene(id: String) -> void:
	if _scene == id:
		return
	_scene = id
	if backdrop:
		backdrop.queue_free()
		backdrop = null
	match id:
		"title": backdrop = Backdrop.title()
		"camp": backdrop = Backdrop.camp(run.party)
		"fallen": backdrop = Backdrop.fallen(run.party, _beaten_by)
	if backdrop:
		add_child(backdrop)
		move_child(backdrop, 0)
	_fade()


# ---------- 戰鬥 ----------

func _fight(contract: Dictionary) -> void:
	Sound.play("click")
	_clear()
	_set_scene("battle")
	var boss: bool = contract.mod == "boss"
	Sound.crowd(true)
	Sound.tune("music_boss" if boss else "music_battle")
	_shown_page = "battle"
	battle = Battle.new()
	battle.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(battle)
	battle.rng.randomize()
	battle.setup(run.party, run.round_no + 1, run.items, contract, run.difficulty)
	battle.hud.menu_button.pressed.connect(show_pause)
	battle.hud.write("[color=#d8b25c]第 %d 場．%s．%s[/color]" % [run.round_no + 1, Data.THEMES[contract.theme].name, Data.match_name(contract)])
	if not Settings.seen_help:
		_coach()
	battle.run()
	var win: bool = await battle.finished
	Sound.play("victory" if win else "defeat")
	Sound.tune("")
	var feats := battle.feats
	if win:
		_applause(contract, feats)
	await get_tree().create_timer(1.6 + (1.0 + 0.3 * feats.size() if win and feats else 0.0)).timeout
	if battle == null: # 這段空檔裡從暫停選單離開了
		return
	var battle_found := battle.found
	var battle_purse := battle.purse
	for u in run.party:
		battle.remove_child(u)
	battle.queue_free()
	battle = null
	Sound.crowd(false)
	_close_over()
	if not win:
		_beaten_by = contract.foes
		show_end()
		return
	var fresh := run.goals(contract, feats)
	if not fresh.is_empty():
		Settings.unlock(fresh) # 先解鎖，這次營地就可能抽到
	for f in contract.foes + contract.get("next", []):
		Settings.kills[f] = Settings.kills.get(f, 0) + 1
	if contract.get("title", false):
		Settings.crowns[run.difficulty] = Settings.crowns.get(run.difficulty, 0) + 1
	Settings.keep()
	var tips := run.tips(contract, feats)
	var camp := run.win(contract, feats, battle_found, battle_purse)
	if camp:
		chosen = run.party[0]
		tab = "up"
		show_camp()
	else:
		show_contracts(contract.merged({"tips": tips, "purse": battle_purse}))
	if not fresh.is_empty():
		Sound.play("level")
		show_unlocks(fresh)


## 第一次玩：左上角一張小清單，做過就打勾，全部做完就收起來
func _coach() -> void:
	var holder := MarginContainer.new()
	holder.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	holder.offset_left = 24
	holder.grow_vertical = Control.GROW_DIRECTION_BOTH
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	battle.hud.root.add_child(holder)
	var v := _panel(holder, 330)
	_label(v, "第一次上場", 20, Look.GOLD)
	var steps := {"move": "點地面走過去", "hit": "點敵人用武器攻擊", "skill": "按數字鍵或下方圖示放一招", "end": "按空白鍵結束回合"}
	var lines := {}
	for k in steps:
		var h := _hbox(v, 10)
		var mark := _pic(h, Look.icon("target"), 22, Look.DIM)
		lines[k] = [mark, _label(h, steps[k], 17)]
	_wrap(v, "游標停在敵人身上會看到命中率。完整說明在 Esc 選單。", 14, Look.DIM)
	var here := battle
	var tick := Timer.new()
	tick.wait_time = 0.2
	tick.autostart = true
	holder.add_child(tick)
	tick.timeout.connect(func():
		for k in lines:
			if here.taught.has(k) and lines[k][0].modulate != Look.GREEN:
				lines[k][0].texture = Look.icon("star")
				lines[k][0].modulate = Look.GREEN
				lines[k][1].modulate = Look.GREEN
				Sound.play("level")
		if here.taught.size() >= steps.size() or here.turn_no > 4:
			tick.stop()
			Settings.seen_help = true
			Settings.keep()
			var tw := holder.create_tween()
			tw.tween_interval(1.5)
			tw.tween_property(holder, "modulate:a", 0.0, 0.6)
			tw.tween_callback(holder.queue_free))


## 勝利橫幅下面依序蓋上這場的精彩表現與打賞
func _applause(contract: Dictionary, feats: Array) -> void:
	var row := _hbox(battle.hud.root, 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_top = battle.hud.root.size.y * 0.5
	row.offset_bottom = -170
	for i in feats.size():
		var f: Dictionary = Data.FEATS[feats[i]]
		var p := _panel(row, 200)
		var card: Control = p.get_parent()
		card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_medal(p, f.icon, Look.GOLD)
		_heading(p, f.name, 25, Look.GOLD).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label(p, "+%d 金幣" % run.tips(contract, [feats[i]]), 18).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.modulate.a = 0.0
		card.scale = Vector2.ONE * 1.5
		var tw := card.create_tween()
		tw.tween_interval(0.35 + 0.3 * i)
		tw.tween_callback(func():
			card.pivot_offset = card.size / 2
			Sound.play("coin"))
		tw.tween_property(card, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(card, "modulate:a", 1.0, 0.15)


# ---------- 畫面零件 ----------

func _clear() -> void:
	for c in ui.get_children():
		ui.remove_child(c)
		c.queue_free()


## 整頁容器；dark 是背景壓暗的程度
func _page(dark: float, id: String) -> Control:
	_clear()
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.02, 0.04, dark)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(bg)
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 32)
	ui.add_child(m)
	# 換行的字在第一次排版前寬度是零，會先把整頁撐高；撐大後不會自己縮回來，所以要重新貼齊
	m.minimum_size_changed.connect(func(): m.set_anchors_and_offsets_preset.call_deferred(Control.PRESET_FULL_RECT))
	if id != _shown_page: # 換頁才演進場；同一頁買東西重畫時不動
		_shown_page = id
		_enter.call_deferred(m)
	return m


## 各列依序浮現
func _enter(m: Control) -> void:
	if not is_instance_valid(m) or m.get_child_count() == 0:
		return
	var i := 0
	for c in m.get_child(0).get_children():
		if c is Control:
			c.modulate.a = 0.0
			c.create_tween().tween_property(c, "modulate:a", 1.0, 0.35).set_delay(0.06 * i)
			i += 1
	m.position.y = 26
	m.create_tween().tween_property(m, "position:y", 0.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## 所有按鈕共用：滑過去微微放大，按下去縮一下
func _juice(n: Node) -> void:
	if not n is Button:
		return
	var b: Button = n
	var to := func(k: float, time: float):
		if b.disabled and k > 1.0:
			return
		b.pivot_offset = b.size / 2
		b.z_index = 1 if k > 1.0 else 0
		b.create_tween().tween_property(b, "scale", Vector2.ONE * k, time).set_trans(Tween.TRANS_BACK if k > 1.0 else Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	b.mouse_entered.connect(func(): to.call(1.0 + minf(0.1, 7.0 / maxf(b.size.x, 40.0)), 0.16))
	b.mouse_exited.connect(func(): to.call(1.0, 0.12))
	b.button_down.connect(func(): to.call(0.96, 0.05))
	b.button_up.connect(func(): to.call(1.0, 0.1))


func _vbox(to: Node, gap := 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	to.add_child(v)
	return v


func _hbox(to: Node, gap := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	to.add_child(h)
	return h


func _panel(to: Node, wide := 0.0) -> VBoxContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size.x = wide
	to.add_child(p)
	return _vbox(p)


func _label(to: Node, text: String, size := 17, color := Look.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	to.add_child(l)
	return l


## 會自動換行的字。換行要在放進畫面之前設好，不然整頁會先被一長行撐寬，之後縮不回來
func _wrap(to: Node, text: String, size := 17, color := Look.TEXT) -> Label:
	var box := Node.new()
	var l := _label(box, text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 220
	box.remove_child(l)
	box.free()
	to.add_child(l)
	return l


func _heading(to: Node, text: String, size := 40, color := Look.GOLD) -> Label:
	var l := _label(to, text, size, color)
	l.add_theme_font_override("font", Look.title_font())
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_y", 3)
	return l


func _rich(to: Node, text: String, size := 16) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.text = text
	to.add_child(r)
	return r


func _button(to: Node, text: String, action: Callable, enabled := true, size := 19) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = not enabled
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(func():
		Sound.play("click")
		action.call())
	b.mouse_entered.connect(func():
		if not b.disabled:
			Sound.play("hover"))
	to.add_child(b)
	return b


func _pic(to: Node, texture: Texture2D, px: float, tint := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = texture
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(px, px)
	t.modulate = tint
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	to.add_child(t)
	return t


## 可以按的大格子，內容自己放；回傳按鈕與內容容器
func _card(to: Node, label: String, action: Callable, enabled := true, tint := Look.GOLD, on := false) -> Array:
	var b := _button(to, "", action, enabled)
	b.set_meta("label", label)
	b.add_theme_stylebox_override("normal", Look.box(Color(0.09, 0.075, 0.1, 0.92) if not on else tint.darkened(0.72), 0, tint.darkened(0.35) if not on else Look.GOLD, 7, 1 if not on else 2))
	b.add_theme_stylebox_override("hover", Look.box(tint.darkened(0.66), 0, tint.lightened(0.2), 7, 2))
	b.add_theme_stylebox_override("pressed", Look.box(tint.darkened(0.55), 0, Look.GOLD, 7, 2))
	b.add_theme_stylebox_override("disabled", Look.box(Color(0.07, 0.06, 0.08, 0.85), 0, Color("38313a"), 7))
	var m := MarginContainer.new()
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	b.add_child(m)
	if not enabled:
		m.modulate.a = 0.5
	m.minimum_size_changed.connect(func(): b.custom_minimum_size.y = maxf(b.custom_minimum_size.y, m.get_combined_minimum_size().y))
	return [b, m]


## 一列：圖示、名稱、說明、右側價格
func _row(to: Node, icon: String, tint: Color, title: String, desc: String, right: String, action: Callable, enabled := true) -> Button:
	var c := _card(to, title, action, enabled, tint)
	c[0].custom_minimum_size.y = 66
	c[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := _hbox(c[1], 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic(h, Look.icon(icon), 36, tint.lightened(0.35))
	var v := _vbox(h, 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_label(v, title, 18)
	var d := _label(v, desc, 14, Look.DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size.x = 200
	if right:
		var r := _hbox(h, 4)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_label(r, right, 19, Look.GOLD if enabled else Look.DIM)
		if right.is_valid_int():
			_pic(r, Look.icon("coin"), 18, Look.GOLD)
	return c[0]


func _bar(to: Node, part: float, color: Color, text: String, wide := 200.0) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(wide, 18)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		var w := c.size.x
		c.draw_style_box(Look.box(Color("0d0a0f"), 0, Color("4a3d2c"), 4), Rect2(0, 0, w, 18))
		if part > 0:
			c.draw_style_box(Look.box(color, 0, Color.TRANSPARENT, 3), Rect2(2, 2, maxf(4, (w - 4) * part), 14))
		var f := c.get_theme_default_font()
		c.draw_string_outline(f, Vector2(0, 14), text, HORIZONTAL_ALIGNMENT_CENTER, w, 13, 4, Color(0, 0, 0, 0.8))
		c.draw_string(f, Vector2(0, 14), text, HORIZONTAL_ALIGNMENT_CENTER, w, 13))
	to.add_child(c)


func _scroll(to: Node) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	to.add_child(s)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_right", 10)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(m)
	return _vbox(m, 8)


func _spring(to: Node) -> void:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	to.add_child(c)


# ---------- 標題 ----------

func show_title(note := "") -> void:
	if saved == null:
		saved = Run.restore()
	_set_scene("title")
	Sound.tune("music_title")
	var page := _page(0.18, "title")
	var g := GradientTexture2D.new() # 左側壓暗，背景是雪地時字也看得清
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(0.03, 0.02, 0.05, 0.82))
	g.gradient.set_color(1, Color(0.03, 0.02, 0.05, 0.0))
	var veil := TextureRect.new()
	veil.texture = g
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.anchor_right = 0.5
	ui.add_child(veil)
	ui.move_child(veil, page.get_parent().get_index() if page.get_parent().get_parent() == ui else 0)
	var v := _vbox(page, 12)
	v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.custom_minimum_size.x = 430
	_spring(v)
	_heading(v, "無盡競技場", 88)
	_label(v, "四名鬥士，沒有終點。第 %d 場打敗冠軍，再看能撐多遠。" % Run.TITLE_ROUND, 19)
	_label(v, "", 8)
	if saved:
		var c := _card(v, "繼續挑戰", _continue)
		c[0].custom_minimum_size.y = 92
		var h := _hbox(c[1], 6)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for u in saved.party:
			_pic(h, Look.face(u, self), 58)
		var t := _vbox(h, 0)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.alignment = BoxContainer.ALIGNMENT_CENTER
		_label(t, "繼續挑戰", 23, Look.GOLD)
		_label(t, "已完成 %d 場．%s" % [saved.round_no, Data.DIFFICULTY[saved.difficulty].name], 14, Look.DIM)
	elif FileAccess.file_exists(Run.save_path):
		_label(v, "找到存檔，但讀不出來。開始新挑戰會刪除它。", 16, Look.RED)
	for o in [["新的挑戰", show_recruit], ["解鎖目標　%d / %d" % [Settings.unlocked.size(), Data.UNLOCKS.size()], show_unlocks], ["圖鑑", show_codex], ["玩法說明", show_help], ["設定", show_settings], ["離開遊戲", get_tree().quit]]:
		_button(v, o[0], o[1], true, 21).custom_minimum_size.y = 48
	_spring(v)
	var best := []
	for k in Data.DIFFICULTY:
		if Settings.open(Data.DIFFICULTY[k]):
			best.append("%s %d 場%s" % [Data.DIFFICULTY[k].name, Settings.best.get(k, 0), "（冠軍 ×%d）" % Settings.crowns[k] if Settings.crowns.get(k, 0) else ""])
	if note:
		_label(v, note, 16, Look.GOLD)
	_label(v, "最佳紀錄　" + "　".join(best), 16, Look.DIM)
	_label(v, "版本 %s" % ProjectSettings.get_setting("application/config/version"), 14, Look.DIM)


func _continue() -> void:
	run = saved
	saved = null
	difficulty = run.difficulty
	chosen = run.party[0]
	tab = "up"
	if run.round_no > 0 and run.round_no % Run.CAMP_EVERY == 0:
		show_camp()
	else:
		show_contracts()


# ---------- 選隊伍 ----------

func show_recruit() -> void:
	_set_scene("title")
	var v := _vbox(_page(0.62, "recruit"), 14)
	_heading(v, "召集隊伍", 44)
	var kits := Settings.unlocked.has("start")
	_label(v, "選四名鬥士，職業可以重複。每打贏三場進一次營地。" + ("按頭像下方的按鈕可以換起手技能。" if kits else ""), 18, Look.DIM)
	var body := _hbox(v, 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in ["h", "v"]:
		grid.add_theme_constant_override(k + "_separation", 12)
	body.add_child(grid)
	var info := _panel(body, 470)
	for id in Data.CLASSES:
		var c: Dictionary = Data.CLASSES[id]
		var card := _card(grid, c.name, _pick.bind(id), picked.size() < 4, c.color.lightened(0.15))
		card[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card[0].size_flags_vertical = Control.SIZE_EXPAND_FILL
		card[0].mouse_entered.connect(func(): _show_class(info, id))
		var t := _vbox(card[1], 2)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pic := _pic(t, Look.face_of(id, self), 130)
		pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_heading(t, c.name, 25, Look.TEXT).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label(t, c.role, 14, Look.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_show_class(info, shown)
	var row := _hbox(v, 12)
	row.custom_minimum_size.y = 154 if kits else 92 # 先留好按鈕的高度，選人時版面才不會跳
	for i in 4:
		var has := i < picked.size()
		var slot := _vbox(row, 6)
		var card := _card(slot, "移除%d" % i, _unpick.bind(i), has, Look.GOLD if has else Color("6b5a3c"), has)
		card[0].custom_minimum_size = Vector2(92, 92)
		if has:
			_pic(card[1], Look.face_of(picked[i], self), 70)
			card[0].tooltip_text = "移除" + Data.CLASSES[picked[i]].name
			if kits:
				var c: Dictionary = Data.CLASSES[picked[i]]
				var kit: Array = c.alt if alts[i] else c.skills.slice(0, 2)
				var b := _button(slot, "\n".join(kit.map(func(k): return Data.SKILLS[k].name)), _swap.bind(i), true, 14)
				b.tooltip_text = "起手技能（按一下換另一套）\n" + "\n".join(kit.map(func(k): return "%s：%s" % [Data.SKILLS[k].name, Data.SKILLS[k].desc]))
		else:
			_heading(card[1], str(i + 1), 34, Look.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spring(row)
	var dv := _vbox(row, 6)
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	var dh := _hbox(dv, 6)
	for k in Data.DIFFICULTY.keys().filter(func(x): return Settings.open(Data.DIFFICULTY[x])):
		var b := _button(dh, Data.DIFFICULTY[k].name, _set_difficulty.bind(k))
		b.custom_minimum_size.x = 96
		if k == difficulty:
			b.add_theme_stylebox_override("normal", Look.picked())
	_label(dv, Data.DIFFICULTY[difficulty].desc, 14, Look.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(row, "返回", show_title).custom_minimum_size.x = 110
	var go := _button(row, "進入競技場", _start, picked.size() == 4, 25)
	go.custom_minimum_size.x = 300
	if FileAccess.file_exists(Run.save_path):
		go.text += "\n會放棄上次的存檔"
		go.add_theme_font_size_override("font_size", 19)


func _show_class(info: VBoxContainer, id: String) -> void:
	shown = id
	for c in info.get_children():
		info.remove_child(c)
		c.queue_free()
	var k: Dictionary = Data.CLASSES[id]
	var top := _hbox(info, 6)
	var side := _vbox(top, 4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heading(side, k.name, 34, k.color.lightened(0.45))
	_label(side, k.role, 15, Look.DIM)
	var stats := GridContainer.new()
	stats.columns = 4
	stats.add_theme_constant_override("h_separation", 12)
	stats.add_theme_constant_override("v_separation", 5)
	side.add_child(stats)
	for x in [["生命", str(k.hp)], ["防禦", str(k.ac)], ["命中", "%+d" % k.hit], ["傷害", "%+d" % k.dmg], ["移動", "%d" % k.speed], ["能量", str(k.sp)], ["先攻", "%+d" % k.init], ["豁免", "%+d" % k.save]]:
		_label(stats, x[0], 15, Look.DIM)
		_label(stats, x[1], 18)
	_model(top, id, k)
	var list := _scroll(info)
	_label(list, "起手技能", 17, Look.GOLD)
	for x in k.skills:
		_skill_line(list, x, "")
	_label(list, "天賦盤的四個流派，可以混著點", 17, Look.GOLD)
	for p in k.paths.values():
		var words := "[color=#ffd873]%s[/color]　%s、%s\n[color=#b3a994]%s\n大型天賦．%s[/color]" % [p.name, Data.SKILLS[p.skills[0]].name, Data.SKILLS[p.skills[1]].name, Data.perk_text(p.perk), Data.perk_text(p.big)]
		_rich(list, words, 14)


## 站在台座上的真人模型，出場時演一招
func _model(to: Node, id: String, k: Dictionary) -> void:
	var u := Unit.make(id, k, 0)
	var stage := Look.stage(u, Vector2i(440, 480), false)
	var fig: Figure = stage.get_node("Figure")
	fig.rotation.y = -0.35
	var pic := _pic(to, stage.get_texture(), 0)
	pic.custom_minimum_size = Vector2(220, 240)
	pic.add_child(stage)
	var glow := Fx.tex("dot")
	pic.show_behind_parent = false
	var back := Control.new()
	back.show_behind_parent = true
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.draw.connect(func():
		back.draw_texture_rect(glow, Rect2(-30, -20, 280, 280), false, Color(k.color.lightened(0.2), 0.45))
		back.draw_set_transform(Vector2(110, 222), 0, Vector2(1, 0.28))
		back.draw_circle(Vector2.ZERO, 78, Color(0, 0, 0, 0.55), true, -1, true)
		back.draw_circle(Vector2.ZERO, 78, Look.GOLD, false, 3.0, true)
		back.draw_circle(Vector2.ZERO, 66, Color(k.color.lightened(0.3), 0.6), false, 2.0, true))
	pic.add_child(back)
	var act := func():
		match u.weapon:
			"bow": fig.shoot()
			"staff", "tome": fig.chant()
			"dagger", "": fig.thrust()
			_: fig.strike()
	var tw := pic.create_tween().set_loops()
	tw.tween_interval(0.35)
	tw.tween_callback(act)
	tw.tween_interval(3.2)
	pic.tree_exited.connect(u.free)


func _skill_line(to: Node, id: String, note: String) -> void:
	var s: Dictionary = Data.SKILLS[id]
	var h := _hbox(to, 10)
	_pic(h, Look.icon(s.icon), 26, Data.ELEMS[s.get("elem", "phys")].color.lightened(0.3))
	var v := _vbox(h, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(v, s.name + note, 16)
	_label(v, s.desc, 13, Look.DIM).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _pick(id: String) -> void:
	picked.append(id)
	alts.append(false)
	shown = id
	show_recruit()


func _unpick(i: int) -> void:
	picked.remove_at(i)
	alts.remove_at(i)
	show_recruit()


func _swap(i: int) -> void:
	alts[i] = not alts[i]
	show_recruit()


func _set_difficulty(k: String) -> void:
	difficulty = k
	show_recruit()


func _start() -> void:
	if saved:
		saved.dispose()
		saved = null
	Run.erase()
	run = Run.new()
	run.rng.randomize()
	run.difficulty = difficulty
	run.recruit(picked, alts)
	run.make_contracts()
	run.store()
	_fight(run.contracts[0])


# ---------- 選挑戰 ----------

var _won := {}

## won 是剛打贏的那場；從營地或存檔過來就是空的
func show_contracts(won := {}) -> void:
	_won = won
	if run.event:
		show_event()
		return
	var kept := run.store()
	_note_finds()
	_set_scene("camp")
	Sound.tune("music_camp")
	var n := run.round_no + 1
	var v := _vbox(_page(0.5, "contracts"), 8)
	_heading(v, "第 %d 場" % n if won.is_empty() else "第 %d 場勝利" % run.round_no, 38)
	var left := Run.CAMP_EVERY - run.round_no % Run.CAMP_EVERY
	var note := "再打贏 %d 場就能進營地。" % left
	if not won.is_empty():
		note = "獲得 %d 金幣%s，%s%s" % [run.prize(won) + won.get("tips", 0) + won.get("purse", 0), "（含觀眾打賞 %d）" % won.tips if won.get("tips", 0) > 0 else "", "全隊恢復五成生命與 1 點能量。" if run.boons.has("vigor") else "全隊恢復三成生命，能量不會恢復。", note]
	var news := _hbox(v, 24) # 寶石和說明並排，省一列高度
	_label(news, note, 18, Look.DIM)
	if won and run.new_gems:
		_new_gems(news)
	if not kept:
		_label(v, "存檔失敗，關掉遊戲會失去進度！", 18, Look.RED)
	var party := _hbox(v, 14)
	for u in run.party:
		var p := _panel(party)
		p.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h := _hbox(p, 12)
		_pic(h, Look.face(u, self), 72)
		var t := _vbox(h, 5)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(t, "%s　%d 級" % [u.title, u.lvl], 18)
		_bar(t, float(u.hp) / u.max_hp, Color("b83a30"), "生命 %d / %d" % [u.hp, u.max_hp])
		_bar(t, float(u.sp) / maxi(1, u.max_sp), Color("3f7fc0"), "能量 %d / %d" % [u.sp, u.max_sp])
	var bag := _hbox(v, 12)
	var open := _button(bag, "裝備與背包%s" % ("（%d 件）" % run.stash.size() if run.stash else ""), func():
		_scrolled = 0
		show_gear(), true, 18)
	open.icon = Look.icon("plate")
	open.add_theme_constant_override("icon_max_width", 24)
	if not won.is_empty():
		_label(bag, "戰利品", 17, Look.DIM).size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for g in run.loot:
			var l := _label(bag, "%s【%s】" % [Data.gear_name(g), Data.RARES[g.rare].name], 18, Data.RARES[g.rare].color)
			l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			l.mouse_filter = Control.MOUSE_FILTER_PASS
			l.tooltip_text = _gear_tip(g)
	_spring(v)
	var line := _hbox(v, 20)
	_heading(line, "冠軍戰：打贏就是新的冠軍" if n == Run.TITLE_ROUND else "首領正在等你們" if Data.is_boss_round(n) else "選擇下一場挑戰", 28, Look.TEXT).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track(line)
	var row := _hbox(v, 18)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for c in run.contracts:
		_contract(row, c)
	_spring(v)
	var foot := _hbox(v, 14)
	_button(foot, "存檔並回標題", _to_title)
	_boon_line(foot)
	_spring(foot)
	_button(foot, "調整寶石（袋子裡 %d 顆）" % run.gems.size(), show_gems, true, 21).icon = Look.icon("crown")
	foot.get_child(-1).add_theme_constant_override("icon_max_width", 24)


# ---------- 奇遇 ----------

func show_event() -> void:
	run.store()
	_set_scene("camp")
	Sound.tune("music_camp")
	var e: Dictionary = Events.TABLE[run.event]
	var v := _vbox(_page(0.6, "event"), 12)
	_spring(v)
	_medal(v, e.icon, Look.BLUE)
	_heading(v, e.name, 50).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, e.text, 21).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, "金幣 %d" % run.gold, 18, Look.GOLD).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var h := _hbox(v, 14)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	for u in run.party:
		var p := _panel(h, 200)
		_label(p, u.title, 15)
		_bar(p, float(u.hp) / u.max_hp, Color("b83a30"), "生命 %d / %d" % [u.hp, u.max_hp])
		_bar(p, float(u.sp) / maxi(1, u.max_sp), Color("3f7fc0"), "能量 %d / %d" % [u.sp, u.max_sp])
	var list := _vbox(v, 10)
	list.custom_minimum_size.x = 760
	list.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for i in e.picks.size():
		var o: Dictionary = e.picks[i]
		_row(list, "dice" if o.has("odds") else "coin" if o.has("price") else "hand", Look.GOLD if o.has("odds") else Look.BLUE,
			o.name, o.desc + ("（成功率 %d%%）" % roundi(o.odds * 100) if o.has("odds") else ""), str(o.price) if o.has("price") else "", _choose_event.bind(i), run.gold >= o.get("price", 0))
	_spring(v)


func _choose_event(i: int) -> void:
	var lucky: bool = Events.TABLE[run.event].picks[i].has("odds")
	var name: String = Events.TABLE[run.event].name
	var was: int = run.party.reduce(func(sum, u): return sum + u.hp, 0)
	var text := run.choose(i)
	run.store()
	show_contracts(_won)
	Sound.play("crit" if run.party.reduce(func(sum, u): return sum + u.hp, 0) < was else "level" if lucky else "coin")
	var v := _open_over(name, 620)
	_wrap(v, text, 21)
	_button(v, "繼續", _close_over, true, 21)


## 圖鑑：把手上有的傳奇裝與寶石記下來
func _note_finds() -> void:
	var have := run.gems.duplicate()
	var worn := run.stash.duplicate()
	for u in run.party:
		worn.append_array(u.gear.values())
		for list in u.sockets.values():
			have.append_array(list)
	have.append_array(worn.filter(func(g): return g.legend != "").map(func(g): return g.legend))
	var size := Settings.found.size()
	for k in have:
		if not Settings.found.has(k):
			Settings.found.append(k)
	if Settings.found.size() > size:
		Settings.keep()


func _contract(to: Node, c: Dictionary) -> void:
	var m: Dictionary = Data.MODS[c.mod]
	var th: Dictionary = Data.THEMES[c.theme]
	var card := _card(to, "挑戰" + c.mod, _fight.bind(c), true, Look.RED if c.mod == "boss" else th.floor.lightened(0.1))
	card[0].custom_minimum_size = Vector2(440, 350)
	var v := _vbox(card[1], 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vista(v, c)
	var foes := _hbox(v, 6)
	foes.alignment = BoxContainer.ALIGNMENT_CENTER
	foes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	foes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ids := []
	var crowd: Array = c.foes + c.get("next", [])
	for f in crowd:
		if not ids.has(f):
			ids.append(f)
	for f in ids:
		var t := _vbox(foes, 0)
		t.alignment = BoxContainer.ALIGNMENT_CENTER
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pic(t, Look.face_of(f, self), 96 if Data.ENEMIES[f].has("boss") else minf(78, 400.0 / ids.size()))
		var k: int = crowd.count(f)
		_label(t, Data.ENEMIES[f].name + (" ×%d" % k if k > 1 else ""), 13).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var d := _label(v, m.desc + ("半血時%s：%s。" % [Data.PHASES[c.foes[0]].name, Data.PHASES[c.foes[0]].desc] if c.mod == "boss" and Data.PHASES.has(c.foes[0]) else "") + _threat(c), 15)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var team := Data.squad_in(c.foes)
	if team:
		_label(v, "%s：%s" % [Data.SQUADS[team].name, Data.SQUADS[team].desc], 15, Look.GOLD).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if c.get("tactic", ""): # 舊存檔的挑戰沒有這個
		var tac: Dictionary = Data.TACTICS[c.tactic]
		var h := _hbox(v, 6)
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pic(h, Look.icon(tac.icon), 20, Color("ffb347"))
		_label(h, "敵隊戰術．%s：%s" % [tac.name, tac.desc], 15, Color("ffb347"))
	var g := _hbox(v, 6)
	g.alignment = BoxContainer.ALIGNMENT_CENTER
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic(g, Look.icon("coin"), 22, Look.GOLD)
	_label(g, "%d 金幣%s" % [run.prize(c), "＋兩件裝備" if m.has("prize") or c.mod == "boss" else "＋一件裝備"], 19, Look.GOLD)
	_label(g, "＋%d 寶石" % (1 + c.elites), 19, Color("9fe0ff"))
	if c.get("gem", ""):
		var x: Dictionary = Gems.GEMS[c.gem]
		_label(g, "場上可撿", 15, Look.DIM)
		_pic(g, Look.icon(x.icon), 20, Gems.KINDS[x.kind].color)
		_label(g, x.name, 16, Gems.KINDS[x.kind].color)


## 合約卡上的敵人等級與詞綴數
func _threat(c: Dictionary) -> String:
	var n := run.round_no + 1
	var t := "\n敵人 %d 級" % (1 + (n - 1) / 3)
	if c.elites > 0:
		t += "．%d 名精英，各 %d 個詞綴" % [c.elites, Data.affix_count(n) + int(c.mod == "elite")]
	if c.mod == "boss" and Data.affix_count(n, true) > 0:
		t += "．首領 %d 個詞綴" % Data.affix_count(n, true)
	return t


## 合約卡上方的場地實景：圖往下淡出，左下是賽制與場地名，右上是規則圖示
func _vista(to: Node, c: Dictionary) -> void:
	var m: Dictionary = Data.MODS[c.mod]
	var hot := Color("ff9a78") if c.mod == "boss" else Look.GOLD
	var box := Control.new()
	box.custom_minimum_size.y = 126
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pic: Texture2D = load("res://art/theme_%s.jpg" % c.theme) # 要在外面拿著，不然畫完就被釋放
	box.draw.connect(func():
		var w := box.size.x
		var h := box.size.y
		var cut := pic.get_height() / float(pic.get_width()) * w / h # 圖比框高時裁掉上下
		var top := maxf(0.0, (1.0 - 1.0 / cut) / 2.0) if cut > 1.0 else 0.0
		var side := maxf(0.0, (1.0 - cut) / 2.0) if cut < 1.0 else 0.0
		var clear := Color(1, 1, 1, 0.0)
		var uv := func(x: float, y: float) -> Vector2: return Vector2(lerpf(side, 1.0 - side, x), lerpf(top, 1.0 - top, y))
		for o in [[0.0, 0.5, Color.WHITE, Color.WHITE], [0.5, 1.0, Color.WHITE, clear]]:
			box.draw_polygon([Vector2(0, h * o[0]), Vector2(w, h * o[0]), Vector2(w, h * o[1]), Vector2(0, h * o[1])], [o[2], o[2], o[3], o[3]],
				[uv.call(0, o[0]), uv.call(1, o[0]), uv.call(1, o[1]), uv.call(0, o[1])], pic)
		var at := Vector2(w - 30, 30)
		box.draw_circle(at, 23, Color(0.05, 0.035, 0.06, 0.88), true, -1, true)
		box.draw_circle(at, 23, hot.darkened(0.15), false, 2.0, true)
		box.draw_texture_rect(Look.icon(m.icon), Rect2(at - Vector2(14, 14), Vector2(28, 28)), false, hot))
	to.add_child(box)
	var words := _vbox(box, -2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.offset_left = 8
	words.alignment = BoxContainer.ALIGNMENT_END
	for l in [_heading(words, Data.match_name(c), 32, hot), _label(words, "%s：%s" % [Data.THEMES[c.theme].name, Data.THEMES[c.theme].rule], 15)]:
		l.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.04, 0.85))
		l.add_theme_constant_override("outline_size", 7)


## 離營地還有幾場：打完的填滿、下一場發亮，第三場是首領
func _track(to: Node) -> void:
	var done := run.round_no % Run.CAMP_EVERY
	var c := Control.new()
	c.custom_minimum_size = Vector2(300, 44)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		var gap := 82.0
		for i in Run.CAMP_EVERY + 1:
			var at := Vector2(26 + i * gap, 22)
			var past := i < done
			var now := i == done
			if i < Run.CAMP_EVERY:
				c.draw_line(at + Vector2(20, 0), at + Vector2(gap - 20, 0), Look.GOLD if past else Color("4a3d2c"), 2.0, true)
			var ink := Look.GOLD if past or now else Look.DIM.darkened(0.3)
			if now:
				c.draw_circle(at, 21, Color(Look.GOLD, 0.2), true, -1, true)
			c.draw_circle(at, 17, Color("3a2c14") if past else Color(0.06, 0.045, 0.07, 0.95), true, -1, true)
			c.draw_circle(at, 17, ink, false, 2.0, true)
			var icon := "tent" if i == Run.CAMP_EVERY else ("horns" if i == Run.CAMP_EVERY - 1 else "swords")
			c.draw_texture_rect(Look.icon(icon), Rect2(at - Vector2(10, 10), Vector2(20, 20)), false, ink))
	to.add_child(c)


# ---------- 裝備 ----------

var _scrolled := 0 # 清單捲到哪裡；每點一下就會重畫，要捲回原處

func _keep_scroll(list: Node) -> void:
	var box: ScrollContainer = list.get_parent().get_parent()
	var at := _scrolled
	await get_tree().process_frame # 排版完才知道能捲多長
	if is_instance_valid(box):
		box.scroll_vertical = at
		box.get_v_scroll_bar().value_changed.connect(func(x): _scrolled = int(x))


## 兩場之間的裝備視窗；營地用的是右側的裝備分頁
func show_gear() -> void:
	run.store()
	if not is_instance_valid(chosen) or not run.party.has(chosen):
		chosen = run.party[0]
	var v := _open_over("裝備", 640)
	_who(v, show_gear)
	var list := _scroll(v)
	list.get_parent().get_parent().custom_minimum_size.y = 560
	_worn(list, show_gear)
	_bag(list, show_gear)
	_keep_scroll(list)
	_button(v, "完成", func():
		_close_over()
		show_contracts(_won), true, 21)


## 一排鬥士名字，點了換人
func _who(to: Node, redo: Callable) -> void:
	var h := _hbox(to, 8)
	for u in run.party:
		var b := _button(h, u.title, func():
			chosen = u
			_scrolled = 0
			redo.call())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if u == chosen:
			b.add_theme_stylebox_override("normal", Look.picked())


## 鐵匠改裝：先挑一件。每次都連底下的營地一起重畫，隨時關掉視窗金幣和數值都是對的
func show_forge() -> void:
	show_camp()
	var v := _open_over("改裝裝備", 640)
	_who(v, show_forge)
	var list := _scroll(v)
	list.get_parent().get_parent().custom_minimum_size.y = 560
	for part in [["%s身上" % chosen.title, chosen.gear.values()], ["背包", run.stash]]:
		_label(list, part[0] if part[1] else part[0] + "沒有裝備", 17, Look.DIM)
		for g in part[1]:
			_gear_row(list, g, "改裝", show_work.bind(g), true)
	_keep_scroll(list)
	_button(v, "完成", _close_over, true, 21)


## 改一件：每條詞條一列，右邊是重骰和升級。was 是上一次改之前那條的樣子
func show_work(g: Dictionary, was := "") -> void:
	show_camp()
	var v := _open_over("改裝：" + Data.gear_name(g), 760)
	var fix: String = g.get("fix", "")
	_lead(v, "選定後就只能一直改同一條，而且越改越貴。" if fix == "" else "這件已選定一條，改過 %d 次。" % g.works)
	var line := func(k: String) -> String: return Data.gear_effect(g) if k == "perk" else Data.mods_text(g, [k])
	for k in g.mods.keys() + (["perk"] if Data.gear_effect(g) else []):
		var h := _hbox(v, 10)
		var t := _label(h, line.call(k), 18, Look.GOLD if k == "perk" else Color("8df0a0") if Data.tier(g, k) == 1 else Look.TEXT)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if fix and fix != k:
			t.modulate.a = 0.5
		for up in [false, true]:
			if k == "perk" and up:
				continue
			var no := run.work_block(g, k, up)
			var price := Run.work_price(g, up)
			var b := _button(h, no if no else "%s　%d" % ["升到 T%d" % (Data.tier(g, k) - 1) if up else "重骰", price], func():
				var old: String = line.call(k)
				if run.work(g, k, up):
					Sound.play("level")
					show_work(g, old), no == "" and run.gold >= price, 16)
			b.custom_minimum_size = Vector2(150, 46)
			if not up and no == "":
				b.tooltip_text = "換成其中一種：" + "、".join(run.fresh(g, k).map(func(x): return Data.PERKS[x].name if k == "perk" else Data.STATS[x].name))
			if no and not up: # 整條都不能改，寫一次原因就好
				break
	if was:
		_label(v, "剛才：%s → %s" % [was, line.call(fix)], 16, Look.GREEN).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(v, "金幣 %d" % run.gold, 17, Look.GOLD)
	_button(v, "改別件", show_forge, true, 21)
	_button(v, "完成", _close_over, true, 21)


func _gear_tip(g: Dictionary) -> String:
	var t := "%s\n%s%s" % [Data.gear_name(g), Data.RARES[g.rare].name, Data.SLOTS[g.slot].name]
	if g.cls:
		t += "．%s專用" % Data.CLASSES[g.cls].name
	if g.mods:
		t += "\n" + Data.mods_text(g)
	if Data.gear_effect(g):
		t += "\n" + Data.gear_effect(g)
	var path: String = Data.LEGENDS[g.legend].get("path", "") if g.legend else ""
	if path:
		t += "\n流派核心：" + Data.CLASSES[g.cls].paths[path].name
	return t


## 身上的九格，點一下脫下
func _worn(to: Node, redo: Callable) -> void:
	var u := chosen
	_label(to, "%s身上的裝備（點一下脫下）" % u.title, 17, Look.DIM)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	to.add_child(grid)
	for k in Data.WORN:
		var g: Dictionary = u.gear.get(k, {})
		var tint: Color = Data.RARES[g.rare].color if g else Color("4a4350")
		var c := _card(grid, Data.WORN[k], func():
			run.take_off(u, k)
			_dressed(u)
			redo.call(), not g.is_empty(), tint)
		c[0].custom_minimum_size = Vector2(0, 56)
		c[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c[0].tooltip_text = _gear_tip(g) if g else ""
		var h := _hbox(c[1], 6)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pic(h, Look.icon(Data.gear_icon(g) if g else Data.SLOTS[k.trim_suffix("1").trim_suffix("2")].icon), 26, tint)
		var t := _vbox(h, -2)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.alignment = BoxContainer.ALIGNMENT_CENTER
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(t, Data.WORN[k], 12, Look.DIM)
		var n := _label(t, Data.gear_name(g) if g else "空", 14, tint if g else Look.DIM)
		n.clip_text = true
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _bag(to: Node, redo: Callable) -> void:
	var u := chosen
	_label(to, "背包（%d 件）" % run.stash.size() if run.stash else "背包是空的", 17, Look.DIM)
	var list := run.stash.duplicate()
	list.sort_custom(func(a, b): return [int(run.can_wear(u, a)), a.rare] > [int(run.can_wear(u, b)), b.rare])
	for g in list:
		var h := _hbox(to, 6)
		_gear_row(h, g, "穿上", _put_on.bind(u, g, redo), run.can_wear(u, g))
		var b := _button(h, "賣 %d" % run.sell_price(g), func():
			run.sell(g)
			Sound.play("coin")
			redo.call(), true, 15)
		b.custom_minimum_size.x = 64


## 一件裝備一列：名稱、詞條、特效，最後一行是現在穿的
func _gear_row(to: Node, g: Dictionary, right: String, action: Callable, enabled: bool) -> void:
	var u := chosen
	var tint: Color = Data.RARES[g.rare].color
	var c := _card(to, Data.gear_name(g), action, enabled, tint)
	c[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c[0].tooltip_text = _gear_tip(g)
	var h := _hbox(c[1], 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic(h, Look.icon(Data.gear_icon(g)), 34, tint)
	var v := _vbox(h, 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var path: String = Data.LEGENDS[g.legend].get("path", "") if g.legend else ""
	_label(v, "%s　%s%s%s" % [Data.gear_name(g), Data.RARES[g.rare].name, "．%s專用" % Data.CLASSES[g.cls].name if g.cls else "", "．%s核心" % Data.CLASSES[g.cls].paths[path].name if path else ""], 17, tint)
	var best: bool = g.mods.keys().any(func(m): return Data.tier(g, m) == 1) # 有 T1 就用亮綠色，掃一眼就看得到
	var lines := [[Data.mods_text(g), Color("8df0a0") if best else Look.TEXT], [Data.gear_effect(g), Look.GOLD]]
	var kit: String = Data.LEGENDS[g.legend].get("set", "") if g.legend else ""
	if kit and run.can_wear(u, g):
		lines.append(["%s身上有 %d 件同套裝" % [u.title, Run.set_count(u, kit)], Look.BLUE])
	if run.can_wear(u, g) and not u.gear.values().has(g):
		for k in Run.slots_for(g):
			if u.gear.has(k):
				var old: Dictionary = u.gear[k]
				lines.append(["現在：%s（%s）" % [Data.gear_name(old), Data.mods_text(old)], Look.DIM])
	for l in lines:
		if l[0]:
			var d := _label(v, l[0], 14, l[1])
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d.custom_minimum_size.x = 200
	var r := _hbox(h, 4)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_label(r, right, 17, Look.GOLD if enabled else Look.DIM)
	if right.is_valid_int():
		_pic(r, Look.icon("coin"), 18, Look.GOLD)


func _put_on(u: Unit, g: Dictionary, redo: Callable) -> void:
	if g.slot != "ring" or run.free_slot(u, g):
		run.wear(u, g)
		_dressed(u)
		redo.call()
		return
	var v := _open_over("換下哪一只戒指？", 560)
	for k in Run.slots_for(g):
		var old: Dictionary = u.gear[k]
		var h := _hbox(v, 0)
		_gear_row(h, old, "換下", func():
			_close_over()
			run.wear(u, g, k)
			_dressed(u)
			redo.call(), true)
	_button(v, "不換了", func():
		_close_over()
		redo.call(), true, 21)


func _dressed(u: Unit) -> void:
	Sound.play("level")
	if run.round_no > 0 and run.round_no % Run.CAMP_EVERY == 0: # 還在營地，上限變了就補滿
		u.refill()


func _to_title() -> void:
	run.store()
	run.dispose()
	run = null
	show_title()


# ---------- 營地 ----------

## 打贏冠軍戰：退場留名，或繼續無盡挑戰
func show_crown() -> void:
	run.store()
	_set_scene("camp")
	Sound.tune("music_title")
	var v := _vbox(_page(0.5, "crown"), 12)
	_spring(v)
	_medal(v, "crown", Look.GOLD)
	_heading(v, "新的冠軍！", 78).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, "你們在第 %d 場擊敗了不敗冠軍。難度：%s" % [run.round_no, Data.DIFFICULTY[run.difficulty].name], 22).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var h := _hbox(v, 20)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	for u in run.party:
		var p := _panel(h, 200)
		_pic(p, Look.face(u, self), 110).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_label(p, "%s　%d 級" % [u.title, u.lvl], 18).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, "競技場沒有最後一場。之後每三場仍有首領，敵人會越來越強。", 17, Look.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var foot := _hbox(v, 18)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	_button(foot, "光榮退場，結束這一輪", show_end.bind(true), true, 21).custom_minimum_size = Vector2(320, 62)
	_button(foot, "繼續無盡挑戰", func():
		run.crown = false
		show_camp(), true, 23).custom_minimum_size = Vector2(320, 62)
	_spring(v)


## 打贏首領後，進營地前先選一個祝福
func show_boons() -> void:
	run.store()
	_set_scene("camp")
	Sound.tune("music_camp")
	var v := _vbox(_page(0.2, "boons"), 10)
	_heading(v, "競技場的祝福", 54).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, "首領倒下，觀眾為你們歡呼。選一個祝福，全隊從此受用。", 19, Look.TEXT).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spring(v)
	var row := _hbox(v, 22)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for id in run.boon_offers:
		var b: Dictionary = Data.BOONS[id]
		var tint: Color = Look.BLUE if b.has("stat") else Look.GOLD
		var c := _card(row, b.name, _take_boon.bind(id), true, tint)
		c[0].custom_minimum_size = Vector2(330, 320)
		var t := _vbox(c[1], 8)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.alignment = BoxContainer.ALIGNMENT_CENTER
		_medal(t, b.icon, tint)
		_heading(t, b.name, 30, tint.lightened(0.25)).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var d := _label(t, Data.boon_desc(id), 17)
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# 每行差不多長，不要只剩一個字掉到下一行
		var full := d.get_theme_font("font").get_string_size(d.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		d.custom_minimum_size.x = minf(300, full / ceilf(full / 300) + 26)
		d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_boon_line(v)


## 祝福的徽章：背後慢慢轉的光芒、雙層金屬圈、一圈鉚釘
func _medal(to: Node, icon: String, tint: Color) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(170, 164)
	c.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var halo := Fx.tex("dot")
	var pic := Look.icon(icon)
	c.draw.connect(func():
		var mid := c.size / 2
		var t := Time.get_ticks_msec() * 0.001
		c.draw_texture_rect(halo, Rect2(mid - Vector2(150, 150), Vector2(300, 300)), false, Color(tint, 0.35 + 0.08 * sin(t * 2.0)))
		for i in 16:
			var a := TAU * i / 16 + t * 0.15
			var far := (92.0 if i % 2 == 0 else 78.0) + 4.0 * sin(t * 2.0 + i)
			var wide := Vector2.from_angle(a + PI / 2) * 6.0
			var root := mid + Vector2.from_angle(a) * 56
			c.draw_polygon([root - wide, mid + Vector2.from_angle(a) * far, root + wide], [Color(tint, 0.55), Color(tint, 0.0), Color(tint, 0.55)])
		c.draw_circle(mid, 58, Color("16111a"), true, -1, true)
		c.draw_circle(mid, 47, tint.darkened(0.72), true, -1, true)
		c.draw_circle(mid, 58, Look.GOLD, false, 3.0, true)
		c.draw_circle(mid, 47, Look.GOLD.darkened(0.35), false, 1.5, true)
		for i in 12:
			c.draw_circle(mid + Vector2.from_angle(TAU * i / 12) * 52.5, 2.2, Look.GOLD.lightened(0.3), true, -1, true)
		c.draw_texture_rect(pic, Rect2(mid - Vector2(31, 28), Vector2(62, 62)), false, Color(0, 0, 0, 0.6))
		c.draw_texture_rect(pic, Rect2(mid - Vector2(31, 31), Vector2(62, 62)), false, tint.lightened(0.35)))
	get_tree().process_frame.connect(c.queue_redraw)
	to.add_child(c)


func _take_boon(id: String) -> void:
	run.take_boon(id)
	Sound.play("level")
	show_camp()


## 已經拿到的祝福，一排小圖示
func _boon_line(to: Node) -> void:
	if run.boons.is_empty():
		return
	var h := _hbox(to, 8)
	_label(h, "祝福", 16, Look.DIM).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for id in Data.BOONS:
		var n := run.boons.count(id)
		if n > 0:
			var p := _pic(h, Look.icon(Data.BOONS[id].icon), 28, Look.GOLD)
			p.mouse_filter = Control.MOUSE_FILTER_PASS
			p.tooltip_text = "%s\n%s" % [Data.BOONS[id].name, Data.boon_desc(id)]
			if n > 1:
				_label(h, "×%d" % n, 15, Look.GOLD).size_flags_vertical = Control.SIZE_SHRINK_CENTER


func show_camp() -> void:
	if run.crown:
		show_crown()
		return
	if not run.boon_offers.is_empty():
		show_boons()
		return
	_note_finds()
	var kept := run.store() # 每次買東西、升級都會重畫營地，順便存檔
	_set_scene("camp")
	Sound.tune("music_camp")
	var v := _vbox(_page(0.0, "camp"), 12)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var head := _hbox(v, 16)
	_heading(head, "營地", 46)
	_label(head, "已完成 %d 場．全隊升級，生命與能量全滿．%s" % [run.round_no, "進度已自動存檔" if kept else "存檔失敗，關掉遊戲會失去進度！"], 16,
		Look.DIM if kept else Look.RED).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_spring(head)
	_pic(head, Look.icon("coin"), 34, Look.GOLD)
	var purse := _heading(head, str(run.gold), 38)
	if _shown_gold != run.gold:
		purse.create_tween().tween_method(func(g: int): purse.text = str(g), _shown_gold, run.gold, 0.5)
		_shown_gold = run.gold
	_boon_line(v)
	var cols := _hbox(v, 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_camp_party(cols)
	var broad := tab in ["up", "gems"] # 圓盤與寶石台要整片版面
	if not broad:
		_spring(cols)
	var right := _panel(cols, 560)
	if broad:
		right.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tabs := _hbox(right, 8)
	var can_forge := run.party.any(func(x): return run.gold >= mini(run.weapon_price(x), run.armor_price(x)))
	for k in TABS:
		var hint := "（%d 件戰利品）" % run.stash.size() if k == "gear" and run.stash else "（%d）" % run.gems.size() if k == "gems" and run.gems else "（可強化）" if k == "shop" and can_forge else "（用完了）" if k == "items" and run.items.values().max() == 0 else ""
		var b := _button(tabs, TABS[k][0] + hint, _tab.bind(k))
		b.icon = Look.icon(TABS[k][1])
		b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if k == tab:
			b.add_theme_stylebox_override("normal", Look.picked())
	match tab:
		"up": _camp_talents(right)
		"gems": _bench(right, show_camp, true)
		_:
			var list := _scroll(right)
			match tab:
				"gear":
					_worn(list, show_camp)
					_bag(list, show_camp)
				"shop": _camp_shop(list)
				"items": _camp_items(list)
			_keep_scroll(list)
	var waiting: int = run.party.reduce(func(sum, x): return sum + run.points.get(x, 0), 0)
	var foot := _hbox(v, 14)
	_button(foot, "存檔並回標題", _to_title)
	_spring(foot)
	var go := _button(foot, "出發%s" % ("（還有 %d 點天賦沒用，可以留著）" % waiting if waiting else ""), show_contracts, true, 24)
	go.custom_minimum_size = Vector2(560, 60)
	if run.gem_picks:
		_offer_gems()


func _camp_party(to: Node) -> void:
	var left := _vbox(to, 8)
	left.custom_minimum_size.x = 400
	for x in run.party:
		var on: bool = x == chosen
		var c := _card(left, x.title, _choose.bind(x), true, x.color.lightened(0.2), on)
		c[0].custom_minimum_size.y = 78
		var h := _hbox(c[1], 12)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pic(h, Look.face(x, self), 60)
		var t := _vbox(h, 1)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.alignment = BoxContainer.ALIGNMENT_CENTER
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var path: String = "．" + Data.CLASSES[x.cls].paths[x.path].name if x.path else ""
		_label(t, "%s　%d 級%s" % [x.title, x.lvl, path], 19)
		_label(t, "生命 %d　能量 %d　防禦 %d" % [x.max_hp, x.max_sp, x.ac], 14, Look.DIM)
		_label(t, "武器 +%d　護甲 +%d" % [x.weapon_lv, x.armor_lv], 14, Look.DIM)
		if run.points.get(x, 0) > 0:
			_label(h, "%d 點" % run.points[x], 16, Look.GREEN).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var u := chosen
	var a := _panel(left)
	a.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := _scroll(a)
	_label(list, "命中 %+d　傷害 %+d　豁免 %+d　移動 %d　先攻 %+d" % [u.hit, u.dmg, u.save, u.speed, u.init], 15)
	if u.leech:
		_label(list, "吸血 %d" % u.leech, 15)
	var flow := HFlowContainer.new()
	list.add_child(flow)
	for k in u.arts():
		var t := Tile.make(Data.resolve(u, Data.SKILLS[k], k), 48)
		t.holes = Gems.slots(u, k)
		t.tooltip_text = "%s\n%s\n%s%s" % [t.skill.name, Look.cost_text(t.skill), t.skill.desc, "\n★ 精通：" + t.skill.mastery if t.skill.has("mastery") else ""]
		flow.add_child(t)
	for k in u.traits():
		_label(list, Data.perk_text(k), 14, Look.GOLD).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## 天賦頁：左邊圓盤，右邊是滑過或選取的天賦說明
func _camp_talents(to: Node) -> void:
	var u := chosen
	var left: int = run.points.get(u, 0)
	if node_at == "" or not Talents.disc(u.cls).has(node_at):
		node_at = Talents.suggest(u)
	var h := _hbox(to, 14)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var disc := Disc.make(u, left, node_at, 560)
	h.add_child(disc)
	var side := _vbox(h, 10)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card := _panel(side)
	card.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var show := func(id: String) -> void:
		for c in card.get_children():
			card.remove_child(c)
			c.queue_free()
		_talent_card(card, u, id)
	show.call(node_at)
	disc.looked.connect(show)
	disc.picked.connect(func(id: String, twice: bool):
		node_at = id
		Sound.play("click")
		if twice and run.can_take(u, id):
			_take(u, id)
		else:
			show.call(id))
	_button(side, "照推薦點完剩下的 %d 點" % left, func():
		run.take_all(u)
		Sound.play("level")
		show_camp(), left > 0 and Talents.suggest(u) != "", 17)
	_button(side, "全部重點（%d 金幣）" % Run.RESPEC_PRICE, func():
		run.respec(u)
		Sound.play("coin")
		show_camp(), not u.talents.is_empty() and run.gold >= Run.RESPEC_PRICE, 17)
	_wrap(side, "每次營地每人 %d 點。小圈加數值、中圈學招式與被動、大圈改變打法，最多 %d 個大圈。" % [Run.POINTS, Talents.BIG_MAX], 14, Look.DIM)


func _talent_card(to: Node, u: Unit, id: String) -> void:
	if id == "":
		_label(to, "全部的天賦都點完了", 18)
		return
	var n: Dictionary = Talents.disc(u.cls)[id]
	var tint: Color = Disc.TINT[n.size]
	var h := _hbox(to, 12)
	_pic(h, Look.icon(n.icon), 48, tint)
	var v := _vbox(h, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wrap(v, Talents.title(u, n), 22, tint)
	_label(v, "%s天賦．%s" % [Talents.SIZES[n.size], Data.CLASSES[u.cls].paths[n.path].name if n.path else "連接兩個流派"], 14, Look.DIM)
	var text := Talents.text(u, n)
	if text:
		_wrap(to, text, 16)
	_spring(to)
	var why := Talents.blocked(u, id)
	if why == "" and run.points.get(u, 0) < 1:
		why = "沒有點數了，下次營地會再得到 %d 點" % Run.POINTS
	if why:
		_wrap(to, why, 16, Look.GREEN if u.talents.has(id) else Look.RED)
	else:
		_button(to, "點這個天賦", _take.bind(u, id), true, 20)


func _take(u: Unit, id: String) -> void:
	run.take(u, id)
	Sound.play("level")
	if run.points.get(u, 0) > 0:
		node_at = Talents.suggest(u)
	elif run.party.all(func(x): return run.points.get(x, 0) < 1):
		tab = "shop" # 全隊都點完了，接著花錢強化
		_scrolled = 0
	show_camp()


# ---------- 寶石 ----------

## 不在營地也能換寶石
func show_gems() -> void:
	if chosen == null or not is_instance_valid(chosen) or not run.party.has(chosen):
		chosen = run.party[0]
	run.store()
	var v := _open_over("寶石", 1240)
	var who := _hbox(v, 8)
	for x in run.party:
		var b := _button(who, x.title, func():
			chosen = x
			skill_at = ""
			show_gems())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if x == chosen:
			b.add_theme_stylebox_override("normal", Look.picked())
	var body := _vbox(v)
	body.custom_minimum_size.y = 560
	_bench(body, show_gems, false)
	_button(v, "好了", func():
		_close_over()
		run.store()
		show_contracts(), true, 21)


## 寶石台：左邊是招式與插槽，右邊是袋子。shop 是營地才有的買、換、打孔
func _bench(to: Node, redraw: Callable, shop: bool) -> void:
	var u := chosen
	var bar: Array = ["attack"] + u.skills
	if not bar.has(skill_at):
		skill_at = bar[1]
	var h := _hbox(to, 14)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := _vbox(h, 8)
	left.custom_minimum_size.x = 500
	var skills := _scroll(left)
	for k in bar:
		_socket_row(skills, u, k, redraw, shop)
	var tools := _hbox(left, 8)
	_button(tools, "自動裝填", func():
		run.fill_gems(u)
		redraw.call(), not run.gems.is_empty(), 16)
	_button(tools, "全部取下", func():
		for k in u.sockets.keys():
			for id in u.sockets[k].duplicate():
				run.unsocket(u, k, id)
		redraw.call(), not u.sockets.is_empty(), 16)
	var right := _vbox(h, 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title: String = "普通攻擊" if skill_at == "attack" else Data.SKILLS[skill_at].name
	_label(right, "袋子裡的寶石：裝到「%s」" % title, 18, Look.GOLD)
	var bag := _scroll(right)
	if shop and run.gem_offers:
		_label(bag, "寶石商人", 16, Look.DIM)
		for id in run.gem_offers:
			var x: Dictionary = Gems.GEMS[id]
			_row(bag, x.icon, Gems.KINDS[x.kind].color, "%s（%s）" % [x.name, Gems.KINDS[x.kind].name], "%s\n%s" % [Gems.desc(id), Gems.where(id)],
				str(Gems.price(id)), func():
					run.buy_gem(id)
					Sound.play("coin")
					redraw.call(), run.gold >= Gems.price(id))
		_label(bag, "袋子", 16, Look.DIM)
	trade = trade.filter(func(id): return run.gems.count(id) >= trade.count(id))
	var ids := []
	for id in run.gems:
		if not ids.has(id):
			ids.append(id)
	ids.sort_custom(func(a, b):
		var fa := Gems.fits(a, u, skill_at)
		var fb := Gems.fits(b, u, skill_at)
		return fa if fa != fb else Gems.GEMS.keys().find(a) < Gems.GEMS.keys().find(b))
	if ids.is_empty():
		_wrap(bag, "袋子是空的。每打贏一場得到 1 顆，每名精英再多 1 顆；首領給三選一。", 16, Look.DIM)
	for id in ids:
		_gem_row(bag, u, id, redraw, shop)
	if shop:
		_button(right, "三換一（已挑 %d / 3）：交出去，換一次三選一" % trade.size(), func():
			run.trade_gems(trade)
			trade = []
			Sound.play("coin")
			redraw.call(), trade.size() == 3, 16)


## 一招一列：圖示、名稱、插槽、打孔、往前移
func _socket_row(to: Node, u: Unit, k: String, redraw: Callable, shop: bool) -> void:
	var s := Data.resolve(u, Gems.raw(u, k), k)
	var c := _card(to, s.name, func():
		skill_at = k
		redraw.call(), true, Data.ELEMS[s.elem].color.lightened(0.2), k == skill_at)
	c[0].custom_minimum_size.y = 64
	c[0].tooltip_text = "%s\n%s\n%s" % [Look.cost_text(s), s.desc, "標籤：" + "、".join(Gems.tags(Data.resolve(u, Gems.raw(u, k), k, true)))]
	var h := _hbox(c[1], 8)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic(h, Look.icon(s.icon), 34, Data.ELEMS[s.elem].color.lightened(0.35))
	var v := _vbox(h, 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(v, s.name, 17)
	_label(v, Look.cost_text(s), 13, Look.DIM)
	var have: Array = u.sockets.get(k, [])
	for i in Gems.slots(u, k):
		var b := _button(h, "", func():
			skill_at = k
			if i < have.size():
				run.unsocket(u, k, have[i])
			redraw.call())
		b.custom_minimum_size = Vector2(42, 42)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.tooltip_text = "空插槽"
		if i < have.size():
			var x: Dictionary = Gems.GEMS[have[i]]
			b.tooltip_text = "%s：%s\n按一下取下" % [x.name, Gems.desc(have[i])]
			b.set_meta("label", x.name)
			b.icon = Look.icon(x.icon)
			b.expand_icon = true
			for o in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
				b.add_theme_color_override(o, Gems.KINDS[x.kind].color)
	if shop and run.can_drill(u, k):
		var b := _button(h, "打孔 %d" % Gems.HOLE_PRICE, func():
			run.drill(u, k)
			Sound.play("coin")
			redraw.call(), run.gold >= Gems.HOLE_PRICE, 14)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if k != "attack":
		var b := _button(h, "▲", func():
			var i := u.skills.find(k)
			u.skills.remove_at(i)
			u.skills.insert(i - 1, k)
			redraw.call(), u.skills.find(k) > 0, 14)
		b.tooltip_text = "往前移。技能列的順序也決定「雙招」會帶出哪一招"
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _gem_row(to: Node, u: Unit, id: String, redraw: Callable, shop: bool) -> void:
	var x: Dictionary = Gems.GEMS[id]
	var why := Gems.blocked(id, u, skill_at)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Look.box(Color(0.09, 0.075, 0.1, 0.92), 8, Gems.KINDS[x.kind].color.darkened(0.5), 7))
	to.add_child(p)
	var h := _hbox(p, 10)
	_pic(h, Look.icon(x.icon), 34, Gems.KINDS[x.kind].color)
	var v := _vbox(h, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var n := run.gems.count(id)
	_label(v, "%s%s　%s" % [x.name, " ×%d" % n if n > 1 else "", Gems.KINDS[x.kind].name], 17, Gems.KINDS[x.kind].color)
	_wrap(v, Gems.desc(id), 14)
	_wrap(v, Gems.where(id), 13, Look.DIM)
	var act := _vbox(h, 4)
	act.alignment = BoxContainer.ALIGNMENT_CENTER
	_button(act, "裝上" if why == "" else why, func():
		run.socket(u, skill_at, id)
		Sound.play("level")
		redraw.call(), why == "", 15)
	if shop:
		var picked_n := trade.count(id)
		_button(act, "拿去換%s" % (" ×%d" % picked_n if picked_n else ""), func():
			if trade.size() < 3 and trade.count(id) < run.gems.count(id):
				trade.append(id)
			else:
				trade.erase(id)
			redraw.call(), true, 13)


## 首領或三換一：三選一
func _offer_gems() -> void:
	var v := _open_over("選一顆寶石", 720)
	for id in run.gem_picks:
		var x: Dictionary = Gems.GEMS[id]
		_row(v, x.icon, Gems.KINDS[x.kind].color, "%s（%s）" % [x.name, Gems.KINDS[x.kind].name], "%s\n%s" % [Gems.desc(id), Gems.where(id)], "", func():
			run.pick_gem(id)
			Sound.play("level")
			_close_over()
			show_camp())


## 剛拿到的寶石，一排圖示
func _new_gems(to: Node) -> void:
	var h := _hbox(to, 10)
	_label(h, "得到寶石", 17, Color("9fe0ff")).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for id in run.new_gems:
		var x: Dictionary = Gems.GEMS[id]
		_pic(h, Look.icon(x.icon), 26, Gems.KINDS[x.kind].color)
		var l := _label(h, x.name, 17, Gems.KINDS[x.kind].color)
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		l.tooltip_text = Gems.desc(id)


func _camp_shop(list: Node) -> void:
	var u := chosen
	_label(list, "鐵匠：替%s強化，換裝備也不會消失" % u.title, 17, Look.DIM)
	_row(list, "sword", Color("d8a070"), "強化武器 +%d" % (u.weapon_lv + 1), "命中 +1、傷害 +1", str(run.weapon_price(u)), _buy.bind(run.buy_weapon.bind(u)), run.gold >= run.weapon_price(u))
	_row(list, "shield", Color("7fa8d8"), "強化護甲 +%d" % (u.armor_lv + 1), "防禦 +1", str(run.armor_price(u)), _buy.bind(run.buy_armor.bind(u)), run.gold >= run.armor_price(u))
	_row(list, "hammer", Color("c9a45c"), "改裝裝備", "重骰一條詞條，或把一條升一級", "", show_forge)
	_label(list, "裝備：買了先放背包，%s那一格空著就直接穿上" % u.title, 17, Look.DIM)
	for g in run.offers:
		_gear_row(list, g, str(Data.gear_price(g)), _buy.bind(run.buy_gear.bind(u, g)), run.gold >= Data.gear_price(g))
	_row(list, "dice", Color("9a9088"), "換一批裝備", "重新抽 %d 件" % Run.SHOP_SIZE, str(Run.REROLL_PRICE), _buy.bind(run.reroll), run.gold >= Run.REROLL_PRICE)


func _camp_items(list: Node) -> void:
	_label(list, "全隊共用，都只花附贈動作。每種最多帶 %d 份" % Run.ITEM_MAX, 17, Look.DIM)
	for k in Data.ITEMS.keys().filter(func(x): return Settings.open(Data.ITEMS[x]) or run.items[x] > 0):
		var t: Dictionary = Data.ITEMS[k]
		_row(list, t.icon, Data.ELEMS[t.get("elem", "phys")].color, "%s　%d / %d" % [t.name, run.items[k], Run.ITEM_MAX], t.desc, str(t.price), _buy.bind(run.buy_item.bind(k)), run.gold >= t.price and run.items[k] < Run.ITEM_MAX)


func _choose(u: Unit) -> void:
	chosen = u
	_scrolled = 0
	node_at = ""
	skill_at = ""
	show_camp()


func _tab(k: String) -> void:
	tab = k
	_scrolled = 0
	show_camp()


func _buy(action: Callable) -> void:
	action.call()
	Sound.play("coin")
	show_camp()


# ---------- 結束 ----------

## glory：拿到冠軍後自己選擇退場
func show_end(glory := false) -> void:
	var fresh := Settings.record(run.difficulty, run.round_no)
	_set_scene("camp" if glory else "fallen")
	Sound.tune("music_title")
	var v := _vbox(_page(0.12, "end"), 10)
	var shade := TextureRect.new() # 標題後面壓暗
	var dusk := GradientTexture2D.new()
	dusk.gradient = Gradient.new()
	dusk.gradient.set_color(0, Color(0.03, 0.01, 0.02, 0.92))
	dusk.gradient.set_color(1, Color(0.03, 0.01, 0.02, 0.0))
	dusk.fill_to = Vector2(0, 1)
	shade.texture = dusk
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.anchor_bottom = 0.3
	ui.add_child(shade)
	ui.move_child(shade, 1)
	_heading(v, "光榮退場" if glory else "全隊倒下", 72, Look.GOLD if glory else Look.RED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(v, "%s撐過了 %d 場．難度：%s%s" % ["冠軍隊伍" if run.crowned else "你們", run.round_no, Data.DIFFICULTY[run.difficulty].name, "　新紀錄！" if fresh else ""], 24,
		Look.GOLD if fresh else Look.TEXT).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spring(v)
	var worth := func(u: Unit) -> int: return u.tally.dmg + u.tally.heal + u.tally.kills * 15
	var best: Unit = run.party.reduce(func(a, b): return a if worth.call(a) >= worth.call(b) else b)
	var row := _hbox(v, 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for u in run.party:
		var p := _panel(row, 300)
		var head := _hbox(p, 12)
		_pic(head, Look.face(u, self), 72)
		var who := _vbox(head, 0)
		who.alignment = BoxContainer.ALIGNMENT_CENTER
		_heading(who, u.title, 26, u.color.lightened(0.45))
		if u == best and worth.call(u) > 0:
			var crown := _hbox(who, 5)
			_pic(crown, Look.icon("crown"), 20, Look.GOLD)
			_label(crown, "本局最佳", 15, Look.GOLD)
		var path: String = Data.CLASSES[u.cls].paths[u.path].name if u.path else "無流派"
		_label(p, "%d 級．%s．武器 +%d．護甲 +%d" % [u.lvl, path, u.weapon_lv, u.armor_lv], 14, Look.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		for o in [["dmg", "造成傷害", Color("b8492e")], ["kills", "擊倒", Color("a8842f")], ["heal", "治療", Color("3f8f55")], ["taken", "承受傷害", Color("4f6f9c")]]:
			var most: int = run.party.map(func(x): return x.tally[o[0]]).max()
			_bar(p, float(u.tally[o[0]]) / maxi(1, most), o[2], "%s %d" % [o[1], u.tally[o[0]]])
	var foot := _hbox(v, 16)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	_button(foot, "回標題", show_title, true, 22).custom_minimum_size = Vector2(240, 60)
	_button(foot, "再來一次", show_recruit, true, 22).custom_minimum_size = Vector2(240, 60)
	run.dispose()
	run = null
	Run.erase()


# ---------- 暫停、設定、說明 ----------

func _close_over() -> void:
	for c in over.get_children():
		over.remove_child(c)
		c.queue_free()
	Settings.keep()
	get_tree().paused = false


func _open_over(title: String, wide: float) -> VBoxContainer:
	_close_over()
	get_tree().paused = battle != null
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	over.add_child(bg)
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	over.add_child(c)
	var v := _panel(c, wide)
	v.add_theme_constant_override("separation", 14)
	v.get_parent().add_theme_stylebox_override("panel", Look.panel(0.98, 28))
	_heading(v, title, 36)
	return v


func show_pause() -> void:
	var v := _open_over("暫停", 380)
	_button(v, "回到戰鬥", _close_over, true, 21)
	_button(v, "玩法說明", show_help, true, 21)
	_button(v, "設定", show_settings, true, 21)
	_button(v, "放棄這一場，回標題", _abandon, true, 21)
	_label(v, "這一場不會算數，下次從開打前繼續。", 14, Look.DIM)


func _abandon() -> void:
	_close_over()
	battle.queue_free() # 英雄是它的子節點，會一起釋放
	battle = null
	Sound.crowd(false)
	run.party.clear()
	run = null
	show_title()


func _back() -> void:
	if battle:
		show_pause()
	else:
		_close_over()


## 局外目標一覽；fresh 有值時只列剛達成的
func show_unlocks(fresh := []) -> void:
	var v := _open_over("解鎖目標" if fresh.is_empty() else "解鎖了新選項", 760)
	if fresh.is_empty():
		_label(v, "達成一次就永久開放，任何難度都算。只增加選項，不加永久數值。", 16, Look.DIM)
	var list := v
	if fresh.is_empty():
		list = _scroll(v)
		list.get_parent().get_parent().custom_minimum_size.y = 560
	for id in (Data.UNLOCKS if fresh.is_empty() else fresh):
		var x: Dictionary = Data.UNLOCKS[id]
		var done := Settings.unlocked.has(id)
		var h := _hbox(list, 14)
		_pic(h, Look.icon(x.icon), 44, Look.GOLD if done else Look.DIM)
		var t := _vbox(h, 2)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_label(t, x.name + ("　已達成" if done else ""), 20, Look.GOLD if done else Look.TEXT)
		_label(t, "目標：" + x.goal, 16, Look.DIM if done else Look.TEXT)
		_label(t, "開放：" + x.gift, 16, Look.TEXT if done else Look.DIM)
	_button(v, "知道了", _close_over, true, 21)


# ---------- 圖鑑 ----------

const CODEX := {"foe": ["敵人", "skull"], "boss": ["首領", "horns"], "legend": ["傳奇裝備", "amulet"], "set": ["套裝", "plate"], "gem": ["寶石", "crown"]}
var codex_tab := "foe"
var codex_at := ""

func show_codex() -> void:
	var v := _open_over("圖鑑", 1240)
	var ids := {
		"foe": Data.ENEMIES.keys().filter(func(k): return not Data.ENEMIES[k].has("boss") and Data.ENEMIES[k].from < 99),
		"boss": Data.PHASES.keys(),
		"legend": Data.LEGENDS.keys().filter(func(k): return not Data.LEGENDS[k].has("set")),
		"set": Data.LEGENDS.keys().filter(func(k): return Data.LEGENDS[k].has("set")),
		"gem": Gems.GEMS.keys()}
	var known := func(k: String) -> bool: return Settings.kills.has(k) or Settings.found.has(k)
	var tabs := _hbox(v, 8)
	for k in CODEX:
		var b := _button(tabs, "%s　%d / %d" % [CODEX[k][0], ids[k].filter(known).size(), ids[k].size()], func():
			codex_tab = k
			codex_at = ""
			show_codex(), true, 17)
		b.icon = Look.icon(CODEX[k][1])
		b.add_theme_constant_override("icon_max_width", 22)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 44
		if k == codex_tab:
			b.add_theme_stylebox_override("normal", Look.picked())
	var body := _hbox(v, 16)
	body.custom_minimum_size.y = 560
	var shelf := _scroll(body)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	shelf.add_child(flow)
	var side := _panel(body, 430)
	var show := func(k: String) -> void:
		for c in side.get_children():
			side.remove_child(c)
			c.queue_free()
		_codex_page(side, k, known.call(k))
	var beasts := codex_tab in ["foe", "boss"]
	for k in ids[codex_tab]:
		var seen: bool = known.call(k)
		var tint: Color = Look.GOLD if beasts else Gems.KINDS[Gems.GEMS[k].kind].color if codex_tab == "gem" else Data.RARES[3].color
		var c := _card(flow, k, func():
			codex_at = k
			show.call(k), true, tint)
		c[0].custom_minimum_size = Vector2(118, 118) if beasts else Vector2(66, 66)
		c[0].mouse_entered.connect(show.bind(k))
		var pic: Texture2D = Look.face_of(k, self) if beasts else Look.icon(Gems.GEMS[k].icon) if codex_tab == "gem" else Look.icon(Data.gear_icon(_sample(k)))
		_pic(c[1], pic, 96 if beasts else 42, (Color.WHITE if beasts else tint) if seen else Color(0, 0, 0, 0.75))
	show.call(codex_at if codex_at else ids[codex_tab][0])
	_button(v, "關閉", _close_over, true, 21)


func _sample(id: String) -> Dictionary:
	var l: Dictionary = Data.LEGENDS[id]
	return {"slot": l.slot, "rare": 3, "mods": l.get("mods", {}), "perk": l.get("perk", ""), "legend": id, "cls": l.get("cls", "")}


func _codex_page(to: Node, id: String, seen: bool) -> void:
	if not seen:
		_heading(to, "？？？", 30, Look.DIM)
		var how := "還沒打贏過。"
		if Gems.GEMS.has(id):
			how = "還沒拿到過。分類：" + Gems.KINDS[Gems.GEMS[id].kind].name
		elif Data.LEGENDS.has(id):
			var l: Dictionary = Data.LEGENDS[id]
			how = "還沒拿到過。部位：%s%s" % [Data.SLOTS[l.slot].name, "．%s專用" % Data.CLASSES[l.cls].name if l.has("cls") else ""]
		elif Data.ENEMIES[id].from < 99:
			how += "最早在第 %d 場出現。" % Data.ENEMIES[id].from
		_wrap(to, how, 17, Look.DIM)
		return
	if Data.ENEMIES.has(id):
		var u := Unit.make(id, Data.ENEMIES[id], 1)
		_pic(to, Look.face_of(id, self), 150).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_label(to, "打贏過 %d 名．以下是第 1 級的數值" % Settings.kills[id], 15, Look.DIM)
		var list := _scroll(to)
		_rich(list, Look.unit_text(u), 16)
		if Data.PHASES.has(id):
			_rich(list, "[color=#ff8a5a]半血絕招．%s[/color]：%s。" % [Data.PHASES[id].name, Data.PHASES[id].desc], 16)
		var ranks: Dictionary = Data.RANKS.get(id, {})
		if ranks:
			_rich(list, "[color=#d8b25c]升級後學會[/color]：" + "、".join(ranks.keys().map(func(n): return "%d 級%s" % [n, (Data.PERKS.get(ranks[n], Data.SKILLS.get(ranks[n]))).name])), 16)
		u.free()
		return
	if Gems.GEMS.has(id):
		var x: Dictionary = Gems.GEMS[id]
		_pic(to, Look.icon(x.icon), 84, Gems.KINDS[x.kind].color)
		_heading(to, x.name, 30, Gems.KINDS[x.kind].color)
		_label(to, Gems.KINDS[x.kind].name, 16, Look.DIM)
		_wrap(to, Gems.desc(id), 18)
		_wrap(to, Gems.where(id), 16, Look.DIM)
		return
	var g := _sample(id)
	_pic(to, Look.icon(Data.gear_icon(g)), 84, Data.RARES[3].color)
	_heading(to, Data.gear_name(g), 30, Data.RARES[3].color)
	_wrap(to, _gear_tip(g).split("\n", true, 1)[-1], 18)


func show_settings() -> void:
	var v := _open_over("設定", 520)
	for o in [["音樂", "music"], ["音效", "sfx"], ["畫面震動", "shake"]]:
		var h := _hbox(v, 16)
		_label(h, o[0], 19).custom_minimum_size.x = 130
		var s := HSlider.new()
		s.max_value = 1.0
		s.step = 0.05
		s.value = {"music": Settings.music, "sfx": Settings.sfx, "shake": Settings.shake}[o[1]]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.value_changed.connect(func(x):
			match o[1]:
				"music": Settings.music = x
				"sfx": Settings.sfx = x
				"shake": Settings.shake = x
			Settings.apply()
			if o[1] == "sfx":
				Sound.play("hit"))
		h.add_child(s)
	_choice(v, "戰鬥速度", ["正常", "快", "很快"], Settings.pace, func(i): Settings.pace = i)
	_choice(v, "畫面", ["視窗", "全螢幕"], int(Settings.fullscreen), func(i): Settings.fullscreen = i == 1)
	_choice(v, "畫質", ["省效能", "高"], Settings.quality, func(i): Settings.quality = i)
	_button(v, "完成", _back, true, 21)


func _choice(to: Node, title: String, names: Array, now: int, action: Callable) -> void:
	var h := _hbox(to, 8)
	_label(h, title, 19).custom_minimum_size.x = 138
	for i in names.size():
		var b := _button(h, names[i], func():
			action.call(i)
			Settings.apply()
			show_settings())
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if i == now:
			b.add_theme_stylebox_override("normal", Look.picked())


const HELP := {"turn": ["回合", "hourglass"], "hit": ["命中", "target"], "place": ["站位", "boot"], "grow": ["天賦寶石", "crown"], "gear": ["裝備", "plate"], "ground": ["地面", "flames"], "status": ["狀態", "venom"], "tactic": ["戰術", "banner"], "feat": ["打賞", "coin"]}
var help_tab := "turn"


func show_help() -> void:
	var v := _open_over("玩法說明", 1120)
	var tabs := _hbox(v, 8)
	for k in HELP:
		var b := _button(tabs, HELP[k][0], func():
			help_tab = k
			show_help())
		b.icon = Look.icon(HELP[k][1])
		b.add_theme_constant_override("icon_max_width", 24)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 46
		if k == help_tab:
			b.add_theme_stylebox_override("normal", Look.picked())
	var body := _vbox(v, 24)
	body.custom_minimum_size.y = 500
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 28)
	grid.add_theme_constant_override("v_separation", 30)
	var green := Color("6fe07a")
	var orange := Color("ffa640")
	match help_tab:
		"grow":
			_lead(body, "天賦決定你會什麼招，寶石決定那些招怎麼運作。兩者都能隨時改變主意。")
			body.add_child(grid)
			_tip(grid, "star", Look.GOLD, "天賦盤", "每次營地每人 %d 點，從中間往外點。四條支線是四個流派，可以混搭。" % Run.POINTS)
			_tip(grid, "crown", Color("9fe0ff"), "輔助寶石", "塞進技能的插槽。取下免費，不會壞，每場之間都能換。")
			_tip(grid, "hourglass", Look.BLUE, "冷卻", "技能格中間的數字是還要等幾個自己的回合。只有寶石會帶來冷卻。")
			_tip(grid, "hammer", orange, "插槽", "每招一開始 1 個。花 %d 金幣打孔多 1 個，點到流派大圈再多 1 個。" % Gems.HOLE_PRICE)
			_tip(grid, "fist", green, "威力", "各顆寶石的威力加減先相加再計算，最低剩三成。")
			_tip(grid, "boot", Color("ffd24a"), "場上的寶石", "有些挑戰場上會有發光的寶石，走過去就能撿走。")
		"turn":
			_lead(body, "擊倒所有敵人就獲勝，全隊倒下就結束。每打贏三場進一次營地，第三場一定是首領。")
			body.add_child(grid)
			_tip(grid, "sword", green, "一個動作", "攻擊，或大部分的技能。圖示左下角是綠點。")
			_tip(grid, "push", orange, "一個附贈動作", "推撞、喝藥水等小動作。圖示左下角是橘色三角。")
			_tip(grid, "ether", Look.BLUE, "能量", "強力技能要花能量，只有營地會回滿。")
			_tip(grid, "boot", Look.GOLD, "移動", "金色條是剩下的距離，可以分段走。")
			_tip(grid, "heart", Color("ff8a8a"), "救起隊友", "隊友倒下後，治療或藥水都能讓他再站起來。")
			_tip(grid, "crown", Look.GOLD, "首領與冠軍", "首領半血後狂暴並放一次絕招。打贏選一個祝福。第 %d 場是冠軍戰，贏了可以退場或繼續。" % Run.TITLE_ROUND)
			_keys(body)
		"hit":
			_lead(body, "擲 1 到 20 再加上命中，大於等於對方防禦就打中。例如命中 +5 打防禦 14，擲 9 以上才中：")
			_odds(body, 9)
			body.add_child(grid)
			_tip(grid, "dice", green, "優勢：擲兩次取高", "目標定身或暈眩、近戰打倒地的人、自己隱身。")
			_tip(grid, "down", Color("ff8a6a"), "劣勢：擲兩次取低", "敵人貼身時射箭、遠程打倒地的人、自己中毒或恐懼。")
			_tip(grid, "star", Look.GOLD, "重擊", "擲出 20 必中，傷害骰子加倍；擲出 1 必定落空。")
			_tip(grid, "eye", Look.BLUE, "先看再打", "游標指著目標，會顯示命中率、原因和預估傷害。")
		"place":
			_lead(body, "站在哪裡，往往比用哪一招更重要。")
			body.add_child(grid)
			_tip(grid, "lift", green, "搶高台", "從高處打低處命中 +2，從低處打高處命中 -2。")
			_tip(grid, "shield", Look.BLUE, "找掩護", "中間隔著矮牆，遠程攻擊命中 -2。柱子會完全擋住視線。")
			_tip(grid, "back", orange, "別隨便走開", "從敵人身邊離開會挨一次藉機攻擊，用「撤離」可以避免。")
			_tip(grid, "push", orange, "推下去", "把敵人推下高台會摔傷並倒地，也能推進火裡、毒霧裡或雷印上。")
			_tip(grid, "bomb", Color("ff8a6a"), "火藥桶", "被打破就爆炸，敵我都會受傷。引敵人過去，自己離遠一點。")
			_tip(grid, "fire", Color("ff8a6a"), "地面會連鎖", "油漬和毒霧碰到火都會燒起來。")
			_tip(grid, "banner", Color("ffb347"), "先打指揮官", "聰明的敵人會下令圍攻。打倒或打暈頭上有旗子的，命令就失效。最後一個倒下時，憑本能的會潰逃或發狂。")
			_tip(grid, "eye", Look.BLUE, "看穿敵人", "游標移到敵人身上，看牠是憑本能、懂戰術，還是會指揮。")
		"gear":
			_lead(body, "每名鬥士有九格裝備，戒指可以戴兩只。打贏每場都會掉裝備，營地也能買；不要的可以賣掉。")
			body.add_child(grid)
			_tip(grid, "boot", Data.RARES[0].color, "普通", "一條數值詞條。")
			_tip(grid, "belt", Data.RARES[1].color, "魔法", "兩條數值詞條。")
			_tip(grid, "helm", Data.RARES[2].color, "稀有", "兩條數值，再加一條特效，例如命中時點燃。")
			_tip(grid, "amulet", Data.RARES[3].color, "傳奇", "只有一條隨機數值，但帶著改變打法的效果或技能，不一定比稀有強。")
			_tip(grid, "star", Look.GOLD, "流派核心與套裝", "核心裝配合特定流派最強。套裝穿兩件給數值，三件給特效。")
			_tip(grid, "moon", Color("c77adf"), "詛咒裝", "數值都是目前最高級，但帶一個缺點，而且不能改裝。")
			_tip(grid, "hammer", orange, "鐵匠改裝", "營地商店裡可以重骰一條詞條，或把一條升一級。每件只能選定一條來改，越改越貴。")
			_tip(grid, "sword", Color("8df0a0"), "詞條級別", "T1 最強，數字越大越弱。打得越後面，越可能出高級詞條；T1 要打贏 %d 場後才會出現。" % Data.T1_ROUND)
		"ground":
			_lead(body, "技能和道具會改變地面，有些競技場本來就有。除了聖域都不分敵我，站位前先看清楚。")
			body.add_child(grid)
			var icons := {"fire": "flames", "oil": "jug", "poison": "cloud", "ice": "snow", "mire": "swirl", "holy": "sun"}
			for k in Data.SURFACES:
				var x: Dictionary = Data.SURFACES[k]
				_tip(grid, icons[k], x.color.lightened(0.35), x.name, x.desc)
		"status":
			grid.columns = 3
			grid.add_theme_constant_override("h_separation", 20)
			grid.add_theme_constant_override("v_separation", 13)
			_lead(body, "紅色是壞狀態，綠色是好狀態。戰鬥中把游標移到人身上，也看得到說明。")
			body.add_child(grid)
			for k in Data.STATUS:
				var x: Dictionary = Data.STATUS[k]
				var bad := Color("ff9f7a") if x.has("bad") else Color("8df0a0")
				var h := _hbox(grid, 10)
				_pic(h, Look.icon(Look.STATUS_ICON[k]), 32, bad)
				var l := _rich(h, "[color=#%s][font_size=18]%s[/font_size][/color]\n%s" % [bad.to_html(false), x.name, x.desc], 15)
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				l.custom_minimum_size.x = 290
		"tactic":
			_lead(body, "敵隊每場有自己的打法，選挑戰時就看得到。憑本能的敵人不會照做。")
			body.add_child(grid)
			for k in Data.TACTICS:
				var x: Dictionary = Data.TACTICS[k]
				_tip(grid, x.icon, Color("ffb347"), "%s：%s" % [x.name, x.desc.trim_suffix("。")], x.tip)
			_tip(grid, "eye", Look.BLUE, "指揮官會看你的打法", "常用範圍技，他會叫人散開；有人快倒了，他會叫全部壓上。")
			_tip(grid, "horns", Color("ff8a6a"), "敵人會升級", "每三場升一級，2 級和 4 級各學一招或一個被動。")
			_tip(grid, "star", Look.GOLD, "精英詞綴", "星號旁的數字是詞綴數，越後面越多。游標移過去看每個的效果，再決定先打誰。")
		"feat":
			_lead(body, "打得精彩，觀眾會多給獎金。每種每場算一次，可以一起拿。")
			body.add_child(grid)
			for k in Data.FEATS:
				var x: Dictionary = Data.FEATS[k]
				_tip(grid, x.icon, Look.GOLD, "%s　獎金 +%d%%" % [x.name, roundi(x.gold * 100)], x.desc + "。")
	_button(v, "知道了", _back if battle == null or Settings.seen_help and battle.turn_no > 0 else _close_over, true, 21)


func _lead(to: Node, text: String) -> void:
	_label(to, text, 20).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## 說明的一格：圓形徽章加標題與一句話
func _tip(to: Node, icon: String, tint: Color, title: String, text: String) -> void:
	var h := _hbox(to, 14)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var c := Control.new()
	c.custom_minimum_size = Vector2(76, 76)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pic := Look.icon(icon)
	c.draw.connect(func():
		var mid := Vector2(38, 38)
		c.draw_circle(mid, 37, tint.darkened(0.75), true, -1, true)
		c.draw_circle(mid, 37, tint.darkened(0.2), false, 2.0, true)
		c.draw_circle(mid, 31, Color(tint, 0.3), false, 1.0, true)
		c.draw_texture_rect(pic, Rect2(16, 16, 44, 44), false, tint.lightened(0.3)))
	h.add_child(c)
	var v := _vbox(h, 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	_label(v, title, 22, tint.lightened(0.35))
	var d := _label(v, text, 18)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.custom_minimum_size = Vector2(420, 52)


## 二十格骰面：擲到 need 以上才打中
func _odds(to: Node, need: int) -> void:
	var c := Control.new()
	c.custom_minimum_size.y = 84
	c.draw.connect(func():
		var f := c.get_theme_default_font()
		var w := c.size.x / 20
		for i in range(1, 21):
			var tint := Look.GOLD if i == 20 else Color("4f9a5c") if i >= need else Color("8a3f3a")
			var box := Rect2((i - 1) * w + 2, 0, w - 4, 46)
			c.draw_style_box(Look.box(tint.darkened(0.45), 0, tint, 5, 2), box)
			c.draw_string(f, Vector2(box.position.x, 31), str(i), HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 20)
		for z in [[0, need - 1, "落空", Color("ff9f7a")], [need - 1, 19, "打中（連重擊共 %d%%）" % ((21 - need) * 5), Color("8df0a0")], [19, 20, "重擊", Look.GOLD]]:
			c.draw_line(Vector2(z[0] * w + 4, 54), Vector2(z[1] * w - 4, 54), z[3], 2.0)
			c.draw_string(f, Vector2(z[0] * w, 76), z[2], HORIZONTAL_ALIGNMENT_CENTER, (z[1] - z[0]) * w, 16, z[3]))
	to.add_child(c)


## 按鍵圖示一覽
func _keys(to: Node) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 18)
	flow.add_theme_constant_override("v_separation", 8)
	to.add_child(flow)
	for k in [["左鍵", "移動或攻擊"], ["右鍵", "取消"], ["1–9", "選技能"], ["空白", "結束回合"], ["T", "AI 託管"], ["WASD", "移動鏡頭"], ["Q E", "旋轉"], ["滾輪", "縮放"], ["F", "看目前鬥士"], ["Esc", "暫停"]]:
		var h := _hbox(flow, 7)
		var cap := PanelContainer.new()
		var st := Look.box(Color("2c2630"), 5, Color("8d7a55"), 5)
		st.border_width_bottom = 4
		cap.add_theme_stylebox_override("panel", st)
		h.add_child(cap)
		_label(cap, k[0], 15, Look.GOLD)
		_label(h, k[1], 15)
