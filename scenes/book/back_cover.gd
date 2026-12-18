class_name BackCover
extends RefCounted
## Back cover design 2, "Solid Color": one colour from the front cover, a
## small copy of the cover with the title, author, status and genre tags
## beside it, the blurb on a cream card, and the source name with a
## decorative barcode at the foot.
##
## Rendered once per book in a throwaway 2D SubViewport, kept as a texture
## and cached to disk as WebP (quality 90: about 40 KB a back, no visible
## loss), next to the front covers, so each back is only ever built once.

## Bump when the design changes, so cached backs are rebuilt.
const VERSION := 1
const DIR := "user://covers/backs"
## Where backs were kept as PNG before; moved over as WebP when next needed.
const OLD_DIR := "user://backs"
const WEBP_QUALITY := 0.9
## Pixel size: 512 wide, the book's shape (0.128 x 0.182).
const PX_W := 512
const PX_H := 728
const CREAM := Color8(247, 243, 232)
const SYNOPSIS_INK := Color8(35, 35, 35)
const DARK_TEXT := Color8(20, 20, 20)
const LIGHT_TEXT := Color8(245, 245, 245)
const SYNOPSIS_MAX := 400

## One back at a time: rendering and reading back a viewport is the costly bit.
static var _busy := false
static var _fonts := {}


## The back cover texture for this book: from disk when it has been built
## before, else built now. `cover_url` is the front cover it's made from.
## `keep` false (a bookstore's book): built fresh, not saved.
static func texture_for(host: Node, manga: Dictionary, cover_url: String, keep: bool = true) -> Texture2D:
	if DisplayServer.get_name() == "headless":
		return null  # nothing renders without a display (tests, exports)
	var name := "%d_%s_v%d" % [int(manga.get("id", 0)), (cover_url + str(manga.get("title", ""))).md5_text().left(12), VERSION]
	var path := "%s/%s.webp" % [DIR, name]
	var old := "%s/%s.png" % [OLD_DIR, name]
	if not FileAccess.file_exists(path) and FileAccess.file_exists(old):
		DirAccess.make_dir_recursive_absolute(DIR)
		await _run(host, func() -> Variant:
			var png := Image.load_from_file(old)
			if png != null and not png.is_empty() and png.save_webp(path, true, WEBP_QUALITY) == OK:
				DirAccess.remove_absolute(old)
			return null)
	if keep and FileAccess.file_exists(path):
		var cached: Variant = await _run(host, func() -> Variant:
			var img := Image.load_from_file(path)
			if img != null and not img.is_empty():
				img.generate_mipmaps()
			return img)
		if cached is Image and not (cached as Image).is_empty():
			var t0 := Time.get_ticks_usec()
			var tex := ImageTexture.create_from_image(cached)
			Diag.took("back cover loaded", t0)
			return tex
	var cover: Image = null
	if not cover_url.is_empty():
		cover = await ImageCache.cover_image(cover_url, keep)
	if not is_instance_valid(host) or not host.is_inside_tree():
		return null
	while _busy:
		await host.get_tree().process_frame
		if not is_instance_valid(host) or not host.is_inside_tree():
			return null
	_busy = true
	var img := await render(host, manga, cover)
	_busy = false
	if img == null:
		return null
	if keep:
		DirAccess.make_dir_recursive_absolute(DIR)
		var to_save := img.duplicate() as Image
		await _run(host, func() -> Variant: return to_save.save_webp(path, true, WEBP_QUALITY))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Draw the back cover. Returns the image, or null where nothing renders
## (headless runs).
static func render(host: Node, manga: Dictionary, cover: Image) -> Image:
	var colors: Dictionary = await _run(host, func() -> Variant: return palette(cover))
	if not is_instance_valid(host) or not host.is_inside_tree():
		return null
	var main: Color = colors.main
	var accent: Color = colors.accent
	var on_main := text_on(main)
	var w := float(PX_W)
	var h := float(PX_H)
	var px := w / 512.0  # the design's pixel sizes are for a 512-wide cover
	var pad := 0.08 * w

	var vp := SubViewport.new()
	vp.size = Vector2i(PX_W, PX_H)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
	var root := Control.new()
	root.size = Vector2(w, h)
	vp.add_child(root)

	var bg := ColorRect.new()
	bg.color = main
	bg.size = Vector2(w, h)
	root.add_child(bg)

	# Cover thumbnail with a white border.
	var thumb_w := 0.26 * w
	var aspect := float(cover.get_height()) / float(cover.get_width()) if cover != null and cover.get_width() > 0 else h / w
	var thumb_h := thumb_w * aspect
	var border := 3.0 * px
	var frame := Panel.new()
	frame.add_theme_stylebox_override("panel", _box(Color.WHITE, 0.0))
	frame.position = Vector2(pad, pad)
	frame.size = Vector2(thumb_w + border * 2.0, thumb_h + border * 2.0)
	root.add_child(frame)
	var thumb := TextureRect.new()
	thumb.position = Vector2(border, border)
	thumb.size = Vector2(thumb_w, thumb_h)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_SCALE
	if cover != null:
		var small := cover.duplicate() as Image
		small.resize(int(thumb_w), int(thumb_h), Image.INTERPOLATE_LANCZOS)
		thumb.texture = ImageTexture.create_from_image(small)
	else:
		thumb.texture = _flat_texture(accent)
	frame.add_child(thumb)

	# Title, author | status, genre tags.
	var col_x := pad + frame.size.x + 0.05 * w
	var col_w := w - pad - col_x
	var column := VBoxContainer.new()
	column.position = Vector2(col_x, pad - 4.0 * px)
	column.custom_minimum_size = Vector2(col_w, 0)
	column.size = Vector2(col_w, 0)
	column.add_theme_constant_override("separation", int(6 * px))
	root.add_child(column)
	var title_size := int(0.07 * w)
	var title := _label(str(manga.get("title", "")).to_upper(), sans_bold(), title_size, on_main)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(col_w, 0)
	title.add_theme_constant_override("line_spacing", int(0.075 * w - sans_bold().get_height(title_size)))
	column.add_child(title)
	var info_bits: Array = []
	if not author_text(str(manga.get("author", ""))).is_empty():
		info_bits.append(author_text(str(manga.get("author", ""))))
	if not status_text(str(manga.get("status", ""))).is_empty():
		info_bits.append(status_text(str(manga.get("status", ""))))
	if not info_bits.is_empty():
		var info := _label("  |  ".join(PackedStringArray(info_bits)), ThemeDB.fallback_font, int(0.032 * w), on_main)
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.custom_minimum_size = Vector2(col_w, 0)
		column.add_child(info)
	var genres: Array = (manga.get("genres", []) as Array).slice(0, 4)
	if not genres.is_empty():
		var tags := HFlowContainer.new()
		tags.custom_minimum_size = Vector2(col_w, 0)
		tags.add_theme_constant_override("h_separation", int(6 * px))
		tags.add_theme_constant_override("v_separation", int(0.06 * w - 0.048 * w))
		var on_accent := text_on(accent)
		for g in genres:
			var tag := PanelContainer.new()
			var sb := _box(accent, 10.0 * px)
			sb.content_margin_left = 8.0 * px
			sb.content_margin_right = 8.0 * px
			tag.add_theme_stylebox_override("panel", sb)
			tag.custom_minimum_size = Vector2(0, 0.048 * w)
			var tl := _label(str(g), sans_bold(), int(0.03 * w), on_accent)
			tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			tag.add_child(tl)
			tags.add_child(tag)
		column.add_child(tags)

	# Footer: source name and barcode.
	var bar_w := 0.32 * w
	var bar_h := 0.085 * h
	var bar_pos := Vector2(w - pad - bar_w, h - pad - bar_h)
	var code := TextureRect.new()
	code.texture = ImageTexture.create_from_image(barcode(str(manga.get("title", "")), int(bar_w), int(bar_h)))
	code.position = bar_pos
	code.size = Vector2(bar_w, bar_h)
	root.add_child(code)
	var digits := _label(barcode_digits(str(manga.get("title", ""))), ThemeDB.fallback_font, int(0.026 * w), DARK_TEXT)
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digits.position = Vector2(bar_pos.x, bar_pos.y + bar_h * 0.7)
	digits.size = Vector2(bar_w, bar_h * 0.3)
	digits.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	root.add_child(digits)
	var store_name := str(manga.get("source_name", "")).to_upper()
	if not store_name.is_empty():
		var store := _label(store_name, sans_bold(), int(0.035 * w), on_main)
		store.position = Vector2(pad, bar_pos.y)
		store.size = Vector2(bar_pos.x - pad - 8.0 * px, bar_h)
		store.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		store.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		root.add_child(store)

	# Let the column lay out, then put the card below whichever is lower.
	await host.get_tree().process_frame
	if not is_instance_valid(vp):
		return null
	var top := maxf(frame.position.y + frame.size.y, column.position.y + column.get_combined_minimum_size().y) + 0.06 * w
	var bottom := h - pad - 0.12 * h
	var text := synopsis(str(manga.get("description", "")))
	if text.is_empty():
		text = "No description available."
	var card := PanelContainer.new()
	var card_box := _box(CREAM, 12.0 * px)
	var inner := 18.0 * px
	card_box.content_margin_left = inner
	card_box.content_margin_right = inner
	card_box.content_margin_top = inner
	card_box.content_margin_bottom = inner
	card.add_theme_stylebox_override("panel", card_box)
	card.position = Vector2(pad, top)
	card.size = Vector2(w - pad * 2.0, maxf(40.0, bottom - top))
	root.add_child(card)
	var fit := synopsis_fit(text, serif(), card.size.x - inner * 2.0, card.size.y - inner * 2.0, h / 768.0)
	var body := _label(text, serif(), fit, SYNOPSIS_INK)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	body.add_theme_constant_override("line_spacing", int(fit * 1.35 - serif().get_height(fit)))
	card.add_child(body)

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(vp):
		return null
	var t0 := Time.get_ticks_usec()
	var img := vp.get_texture().get_image() if vp.get_texture() != null else null
	Diag.took("back cover read back for '%s'" % str(manga.get("title", "")).left(24), t0)
	Diag.mark("back cover drawn")
	vp.queue_free()
	if img == null or img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


# ------------------------------------------------------------------ text

## The blurb, capped at 400 characters: whitespace collapsed, trailing junk
## removed, cut at a sentence end when that keeps at least half, else at a
## word with "...".
static func synopsis(raw: String) -> String:
	var text := Book.clean_description(raw)
	text = RegEx.create_from_string("\\s+").sub(text, " ", true).strip_edges()
	var junk := RegEx.create_from_string("[\\s_\\-\u2013\u2014]+$")
	text = junk.sub(text, "", false).strip_edges()
	if text.length() <= SYNOPSIS_MAX:
		return text
	var head := text.left(SYNOPSIS_MAX)
	var cut := -1
	for mark in [". ", "! ", "? "]:
		cut = maxi(cut, head.rfind(mark))
	if head.ends_with(".") or head.ends_with("!") or head.ends_with("?"):
		cut = maxi(cut, head.length() - 1)
	if cut >= SYNOPSIS_MAX / 2:
		return head.left(cut + 1).strip_edges()
	var space := head.rfind(" ")
	if space > 0:
		head = head.left(space)
	return head.strip_edges() + "..."


## Biggest synopsis size (22 down to 13 px at a 768 px cover) that fits the card.
static func synopsis_fit(text: String, font: Font, width: float, height: float, scale: float) -> int:
	var size := 13
	for s in range(22, 12, -1):
		var fs := maxi(8, int(round(s * scale)))
		var lines := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, fs).y / maxf(1.0, font.get_height(fs))
		if ceilf(lines) * fs * 1.35 <= height:
			size = s
			break
	return maxi(8, int(round(size * scale)))


## "ONGOING" -> "Ongoing", "PUBLISHING_FINISHED" -> "Publishing Finished".
static func status_text(status: String) -> String:
	var s := status.strip_edges()
	if s.is_empty() or s.to_upper() == "UNKNOWN":
		return ""
	return s.replace("_", " ").to_lower().capitalize()


## The first two names of a list of authors.
static func author_text(author: String) -> String:
	var names: Array = []
	for part in RegEx.create_from_string("\\s*(?:,|/|&|;)\\s*").sub(author, "\n", true).split("\n"):
		if not part.strip_edges().is_empty():
			names.append(part.strip_edges())
	return ", ".join(PackedStringArray(names.slice(0, 2)))


static func text_on(c: Color) -> Color:
	return DARK_TEXT if 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b > 0.55 else LIGHT_TEXT


# ------------------------------------------------------------------ colours

## Main colour (big, colourful areas win over dark shadows) and accent (the
## most saturated colour) from the cover, via a 6-colour median cut.
static func palette(cover: Image) -> Dictionary:
	if cover == null or cover.is_empty():
		return {"main": Color(0.18, 0.2, 0.28), "accent": Color(0.85, 0.45, 0.2)}
	var img := cover.duplicate() as Image
	if img.has_mipmaps():
		img.clear_mipmaps()
	img.convert(Image.FORMAT_RGB8)
	img.resize(96, 144, Image.INTERPOLATE_BILINEAR)
	var data := img.get_data()
	var n := data.size() / 3
	var boxes: Array = [range(n)]
	while boxes.size() < 6:
		# Split the box with the widest channel range at its median.
		var best_i := -1
		var best_range := -1
		var best_ch := 0
		for i in boxes.size():
			var box: Array = boxes[i]
			if box.size() < 2:
				continue
			for ch in 3:
				var lo := 255
				var hi := 0
				for idx in box:
					var v: int = data[idx * 3 + ch]
					lo = mini(lo, v)
					hi = maxi(hi, v)
				if hi - lo > best_range:
					best_range = hi - lo
					best_i = i
					best_ch = ch
		if best_i < 0 or best_range <= 0:
			break
		var box: Array = boxes[best_i]
		var vals := PackedInt32Array()
		vals.resize(box.size())
		for k in box.size():
			vals[k] = data[int(box[k]) * 3 + best_ch]
		var sorted := vals.duplicate()
		sorted.sort()
		var median := sorted[sorted.size() / 2]
		var a: Array = []
		var b: Array = []
		for k in box.size():
			if vals[k] < median:
				a.append(box[k])
			else:
				b.append(box[k])
		if a.is_empty() or b.is_empty():
			# Many equal values: split by position instead.
			a = box.slice(0, box.size() / 2)
			b = box.slice(box.size() / 2)
		boxes[best_i] = a
		boxes.append(b)
	var colors: Array = []  # [Color, share]
	for box in boxes:
		if (box as Array).is_empty():
			continue
		var r := 0
		var g := 0
		var bl := 0
		for idx in box:
			r += data[idx * 3]
			g += data[idx * 3 + 1]
			bl += data[idx * 3 + 2]
		var c: int = (box as Array).size()
		colors.append([Color8(r / c, g / c, bl / c), float(c) / float(n)])
	var main := Color(0.18, 0.2, 0.28)
	var best := -1.0
	for e in colors:
		var col: Color = e[0]
		if e[1] < 0.08:
			continue
		var score: float = e[1] * (0.35 + col.s) * (0.3 + col.v)
		if score > best:
			best = score
			main = col
	if best < 0.0 and not colors.is_empty():
		colors.sort_custom(func(x: Array, y: Array) -> bool: return x[1] > y[1])
		main = colors[0][0]
	# Very pale covers: darken so the cream card still stands out.
	if 0.2126 * main.r + 0.7152 * main.g + 0.0722 * main.b > 0.85:
		main = main.darkened(0.2)
	var ranked: Array = []
	for e in colors:
		if e[1] >= 0.04:
			ranked.append(e[0])
	ranked.sort_custom(func(x: Color, y: Color) -> bool: return x.s * (0.4 + x.v) > y.s * (0.4 + y.v))
	var accent: Color = main.lightened(0.3)
	for col in ranked:
		if not (col as Color).is_equal_approx(main):
			accent = col
			break
	return {"main": main, "accent": accent}


# ------------------------------------------------------------------ barcode

## Decorative barcode bars (not a real ISBN), the same for a title every time.
static func barcode(title: String, w: int, h: int) -> Image:
	var img := Image.create(maxi(8, w), maxi(8, h), false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(title)
	var margin := maxi(2, w / 16)
	var bars_h := int(h * 0.68)
	var x := margin
	while x < w - margin:
		var bw := rng.randi_range(1, 3)
		if rng.randf() < 0.55:
			img.fill_rect(Rect2i(x, margin / 2, bw, bars_h - margin / 2), Color.BLACK)
		x += bw
	return img


static func barcode_digits(title: String) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(title) + 1
	var s := "978"
	for i in 10:
		s += str(rng.randi_range(0, 9))
	return s


# ------------------------------------------------------------------ helpers

static func serif() -> Font:
	if not _fonts.has("serif"):
		var f := FontVariation.new()
		f.base_font = Book.SERIF_FONT
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 400}
		_fonts["serif"] = f
	return _fonts["serif"]


static func sans_bold() -> Font:
	return Book.spine_font("edge_wrap")  # Oswald, bold


static func _label(text: String, font: Font, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func _box(color: Color, radius: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	return sb


static func _flat_texture(color: Color) -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


## Run a function on a worker thread and wait for its result without
## blocking the frame.
static func _run(host: Node, fn: Callable) -> Variant:
	var box := {"v": null}
	var task := WorkerThreadPool.add_task(func() -> void: box.v = fn.call())
	while not WorkerThreadPool.is_task_completed(task):
		if not is_instance_valid(host) or not host.is_inside_tree():
			break
		await host.get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return box.v
