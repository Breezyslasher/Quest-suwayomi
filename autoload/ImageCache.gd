extends Node
## Covers and pages (autoload "ImageCache"): download -> disk cache -> decode on
## a worker thread -> ImageTexture -> memory cache.
##
## Covers stay in memory (they are small and every shelf shows them); pages
## are kept in a short least-recently-used list so the headset only holds the
## spread being read plus a few pages either side.
##
## On disk, covers have their own folder that is never cleared (a cover is
## downloaded once); pages go in a cache that drops the oldest past a limit.

const COVER_MAX := 384
const PAGE_MAX := 2048
const PAGE_MEMORY_LIMIT := 20
## Pages (cleared oldest first past DISK_LIMIT_BYTES).
const DISK_DIR := "user://cache"
## Covers (kept). Back covers live in a folder inside it (BackCover.DIR).
const COVER_DIR := "user://covers"
const DISK_LIMIT_BYTES := 500 * 1024 * 1024

## path -> {"texture": ImageTexture, "colors": Dictionary}
var _covers := {}
## url -> {"texture": ImageTexture, "aspect": float, "used": int}
var _pages := {}
var _pending := {}
var _tick := 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DISK_DIR)
	DirAccess.make_dir_recursive_absolute(COVER_DIR)
	_prune_disk.call_deferred()


## A series cover plus the colours picked from it for the spine.
## Returns {"texture": ImageTexture or null, "colors": {spine, text, back, accent}}.
## `keep`: a cover of your own, saved for good; false for a bookstore's,
## which goes in the page cache (pruned) instead.
func cover(path: String, keep: bool = true) -> Dictionary:
	if path.is_empty():
		return {"texture": null, "colors": default_colors()}
	if _covers.has(path):
		return _covers[path]
	await _wait_pending(path)
	if _covers.has(path):
		return _covers[path]
	_pending[path] = true
	var bytes := await _bytes(Api.absolute(path), COVER_DIR if keep else DISK_DIR)
	var result := {"texture": null, "colors": default_colors()}
	if not bytes.is_empty():
		var decoded := await _decode_async(bytes, COVER_MAX, true)
		if decoded.img != null:
			var t0 := Time.get_ticks_usec()
			result = {"texture": ImageTexture.create_from_image(decoded.img), "colors": decoded.colors}
			Diag.took("cover upload", t0)
	_covers[path] = result
	_pending.erase(path)
	return result


## Let go of a bookstore cover held in memory.
func forget_cover(path: String) -> void:
	_covers.erase(path)


## A cover as an Image (for building a back cover from it), decoded from the
## disk cache on a worker thread. Not kept in memory.
func cover_image(path: String, keep: bool = true) -> Image:
	if path.is_empty():
		return null
	var bytes := await _bytes(Api.absolute(path), COVER_DIR if keep else DISK_DIR)
	if bytes.is_empty():
		return null
	var decoded := await _decode_async(bytes, 512, false)
	return decoded.img


## A page image. Returns {"texture": ImageTexture or null, "aspect": width/height}.
func page(url: String) -> Dictionary:
	_tick += 1
	if _pages.has(url):
		_pages[url].used = _tick
		return _pages[url]
	await _wait_pending(url)
	if _pages.has(url):
		_pages[url].used = _tick
		return _pages[url]
	_pending[url] = true
	var bytes := await _bytes(url)
	var entry := {"texture": null, "aspect": 0.7, "used": _tick}
	if not bytes.is_empty():
		var decoded := await _decode_async(bytes, PAGE_MAX, false)
		if decoded.img != null:
			var img: Image = decoded.img
			var t0 := Time.get_ticks_usec()
			entry = {"texture": ImageTexture.create_from_image(img), "aspect": float(img.get_width()) / max(1.0, float(img.get_height())), "used": _tick}
			Diag.took("page upload", t0)
	_pending.erase(url)
	if entry.texture != null:
		_pages[url] = entry
		_evict_pages()
	return entry


## Already in memory? (No network.)
func has_page(url: String) -> bool:
	return _pages.has(url)


## Keep these pages from being evicted next.
func touch(urls: Array) -> void:
	_tick += 1
	for u in urls:
		if _pages.has(u):
			_pages[u].used = _tick


func clear_memory() -> void:
	_pages.clear()


func _evict_pages() -> void:
	while _pages.size() > PAGE_MEMORY_LIMIT:
		var oldest := ""
		var oldest_used := 1 << 62
		for k in _pages:
			if _pages[k].used < oldest_used:
				oldest_used = _pages[k].used
				oldest = k
		_pages.erase(oldest)


func _wait_pending(key: String) -> void:
	while _pending.has(key):
		await get_tree().process_frame


## Bytes for a URL: the disk copy when there is one, else the network.
## Saved in `dir` (the page cache unless it's a cover).
func _bytes(url: String, dir: String = DISK_DIR) -> PackedByteArray:
	var name := "%s.bin" % url.md5_text()
	var file_path := "%s/%s" % [dir, name]
	if dir != DISK_DIR and not FileAccess.file_exists(file_path) and FileAccess.file_exists("%s/%s" % [DISK_DIR, name]):
		# Saved before covers had their own folder: move it over.
		DirAccess.rename_absolute("%s/%s" % [DISK_DIR, name], file_path)
	if FileAccess.file_exists(file_path):
		var cached := FileAccess.get_file_as_bytes(file_path)
		if not cached.is_empty():
			return cached
	# Your Suwayomi login only ever goes to your Suwayomi server.
	var ours := url.begins_with(Api.base_url())
	var headers := Api.auth_headers() if ours else PackedStringArray(["User-Agent: " + VolumeCovers.USER_AGENT])
	var res := await Api.http(url, HTTPClient.METHOD_GET, headers, "", 60.0)
	if ours and int(res.code) == 401 and not Settings.username().is_empty():
		# The login ran out: sign in again and ask once more.
		if (await Api.sign_in(true)).is_empty():
			res = await Api.http(url, HTTPClient.METHOD_GET, Api.auth_headers(), "", 60.0)
	if not res.ok:
		return PackedByteArray()
	var bytes: PackedByteArray = res.body
	var f := FileAccess.open(file_path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()
	return bytes


## Drop the oldest disk entries once the cache is over its size limit.
func _prune_disk() -> void:
	var dir := DirAccess.open(DISK_DIR)
	if dir == null:
		return
	var files: Array = []
	var total := 0
	for name in dir.get_files():
		var p := "%s/%s" % [DISK_DIR, name]
		var size := 0
		var f := FileAccess.open(p, FileAccess.READ)
		if f != null:
			size = f.get_length()
			f.close()
		files.append({"path": p, "size": size, "time": FileAccess.get_modified_time(p)})
		total += size
	if total <= DISK_LIMIT_BYTES:
		return
	files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	for entry in files:
		if total <= DISK_LIMIT_BYTES * 0.8:
			break
		DirAccess.remove_absolute(entry.path)
		total -= entry.size


func _decode_async(bytes: PackedByteArray, max_size: int, analyze: bool) -> Dictionary:
	var holder := {"img": null, "colors": default_colors()}
	var task := WorkerThreadPool.add_task(func() -> void:
		var img := decode_image(bytes, max_size)
		holder.img = img
		if img != null and analyze:
			holder.colors = analyze_cover(img))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return holder


static func decode_image(bytes: PackedByteArray, max_size: int) -> Image:
	if bytes.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		# Animated WebP (which Godot can't read): its first frame, as a still.
		var still := webp_first_frame(bytes)
		err = img.load_webp_from_buffer(still if not still.is_empty() else bytes)
	else:
		# GIF, AVIF and anything else Godot can't decode.
		return null
	if err != OK or img.is_empty():
		return null
	if img.get_format() != Image.FORMAT_RGB8 and img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var long_side: int = max(img.get_width(), img.get_height())
	if long_side > max_size:
		var s := float(max_size) / float(long_side)
		img.resize(max(1, int(img.get_width() * s)), max(1, int(img.get_height() * s)), Image.INTERPOLATE_CUBIC)
	img.generate_mipmaps()
	return img


## An animated WebP's first frame, repacked as a still WebP (empty when it
## isn't animated, or can't be read). Godot's WebP loader only reads stills.
static func webp_first_frame(bytes: PackedByteArray) -> PackedByteArray:
	if bytes.size() < 30 or bytes.slice(12, 16).get_string_from_ascii() != "VP8X":
		return PackedByteArray()
	if (bytes[20] & 0x02) == 0:
		return PackedByteArray()  # VP8X without animation: a still already
	var i := 12
	while i + 8 <= bytes.size():
		var id := bytes.slice(i, i + 4).get_string_from_ascii()
		var size := bytes.decode_u32(i + 4)
		if id == "ANMF" and i + 8 + size <= bytes.size() and size >= 16:
			var frame := bytes.slice(i + 8, i + 8 + size)
			var w := (frame[6] | frame[7] << 8 | frame[8] << 16) + 1
			var h := (frame[9] | frame[10] << 8 | frame[11] << 16) + 1
			var data := frame.slice(16)  # ALPH (maybe) and VP8 / VP8L
			var body := PackedByteArray()
			if data.slice(0, 4).get_string_from_ascii() == "ALPH":
				# Lossy with alpha: needs the extended header saying so.
				var vp8x := PackedByteArray([0x10, 0, 0, 0])
				for v: int in [w - 1, h - 1]:
					vp8x.append_array(PackedByteArray([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF]))
				body.append_array("VP8X".to_ascii_buffer())
				body.append_array(_u32(vp8x.size()))
				body.append_array(vp8x)
			body.append_array(data)
			var out := "RIFF".to_ascii_buffer()
			out.append_array(_u32(4 + body.size()))
			out.append_array("WEBP".to_ascii_buffer())
			out.append_array(body)
			return out
		i += 8 + size + (size & 1)
	return PackedByteArray()


static func _u32(v: int) -> PackedByteArray:
	return PackedByteArray([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF])


static func default_colors() -> Dictionary:
	return {"spine": Color(0.18, 0.2, 0.28), "text": Color(0.95, 0.92, 0.85), "text2": Color(0.85, 0.75, 0.55), "back": Color(0.12, 0.13, 0.18)}


## Pick spine colours from a cover: the spine takes the colour of the cover's
## spine-side edge, and the title takes the most eye-catching colour on the
## cover that still reads against it (usually the cover's own title lettering).
## text2 is a second, nearby title colour for a two-tone gradient.
static func analyze_cover(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	if w < 4 or h < 4:
		return default_colors()
	var step: int = max(1, int(min(w, h) / 48))
	# Spine side of a right-to-left manga cover is its right edge.
	var edge := Color(0, 0, 0)
	var n := 0
	for y in range(0, h, step):
		for x in range(int(w * 0.9), w, step):
			edge += img.get_pixel(x, y)
			n += 1
	edge /= max(1, n)
	var spine := edge.darkened(0.12)
	spine.a = 1.0
	# Bucket colours and score them by how much they stand out.
	var buckets := {}
	for y in range(0, h, step):
		for x in range(0, w, step):
			var c := img.get_pixel(x, y)
			var key := (int(c.r * 7.99) << 6) | (int(c.g * 7.99) << 3) | int(c.b * 7.99)
			if not buckets.has(key):
				buckets[key] = [Color(0, 0, 0, 0), 0]
			buckets[key][0] += c
			buckets[key][1] += 1
	var best := Color(-1, 0, 0)
	var best_score := -1.0
	var second := Color(-1, 0, 0)
	var second_score := -1.0
	for key in buckets:
		var count: int = buckets[key][1]
		var col: Color = buckets[key][0] / float(count)
		var contrast: float = abs(col.get_luminance() - spine.get_luminance())
		if contrast < 0.3 or count < 3:
			continue
		var score: float = contrast * (0.6 + col.s) * sqrt(float(count))
		if score > best_score:
			second = best
			second_score = best_score
			best = col
			best_score = score
		elif score > second_score:
			second = col
			second_score = score
	var text: Color = best if best.r >= 0.0 else (Color(0.08, 0.08, 0.1) if spine.get_luminance() > 0.55 else Color(0.96, 0.94, 0.88))
	var text2: Color = second if second.r >= 0.0 and abs(second.get_luminance() - spine.get_luminance()) > 0.3 else text.lerp(Color.WHITE if text.get_luminance() < 0.5 else Color.BLACK, 0.25)
	text.a = 1.0
	text2.a = 1.0
	var back := spine.darkened(0.35)
	back.a = 1.0
	return {"spine": spine, "text": text, "text2": text2, "back": back}
