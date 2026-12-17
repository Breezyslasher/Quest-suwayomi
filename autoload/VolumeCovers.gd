extends Node
## Per-volume covers from MangaDex (autoload "VolumeCovers").
##
## A series is matched through the trackers you linked in Suwayomi: a MangaDex
## search result is only accepted when its AniList / MyAnimeList /
## MangaUpdates / Kitsu link equals your tracker's ID, so a wrong series (a
## spin-off with the same name, say) can never be picked. If the Suwayomi
## source is MangaDex itself, its ID is used directly.
##
## Only titles and IDs are sent to MangaDex, never anything about your server.
## Answers are cached on disk so each series is looked up once.

const API := "https://api.mangadex.org"
const UPLOADS := "https://uploads.mangadex.org"
const USER_AGENT := "QuestSuwayomi/0.1"
const CACHE := "user://mangadex.json"
## Seconds between lookups; each is at most a few requests (MangaDex allows ~5 a second).
const SPACING := 1.0
const RETRY_MISS := 7 * 86400  # look again for an unmatched series weekly
const REFRESH_VOLUMES := 3 * 86400  # new volumes appear now and then

# Suwayomi tracker IDs (TrackerManager) -> MangaDex link keys.
const TRACKER_LINKS := {1: "mal", 2: "al", 3: "kt", 7: "mu"}

const UUID_RE := "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"

## Overridable for tests.
var api_base := API
var uploads_base := UPLOADS

var _cache := {}  # "match:<key>" -> {id, t}; "vol:<uuid>" -> {covers, ranges, lang, t}
var _busy := {}
var _next_at := 0.0
var _dirty := false


func _ready() -> void:
	var f := FileAccess.open(CACHE, FileAccess.READ)
	if f != null:
		var data: Variant = JSON.parse_string(f.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			_cache = data


## The URL of the cover for the volume you're up to in this series, or "".
func cover_url(manga: Dictionary) -> String:
	var info := await cover_info(manga)
	return str(info.get("url", ""))


## {url, volume} for the cover of the volume you're up to, or {} when there's
## none. `volume` is the volume that cover belongs to.
func cover_info(manga: Dictionary) -> Dictionary:
	if not Settings.volume_covers:
		return {}
	var uuid := await find(manga)
	if uuid.is_empty():
		return {}
	var vols := await volumes(uuid)
	var covers: Array = vols.get("covers", [])
	if covers.is_empty():
		return {}
	var chapter := float(manga.get("progress_chapter", 1.0))
	var ranges: Array = vols.get("ranges", [])
	var volume := volume_for_chapter(ranges, chapter) if not ranges.is_empty() else estimate_volume(covers, chapter, int(manga.get("chapter_count", 0)))
	var file := pick_cover(covers, volume, str(vols.get("lang", "ja")))
	if file.is_empty():
		return {}
	var picked := volume
	for c in covers:
		if str(c.file) == file:
			picked = float(c.volume)
			break
	return {"url": "%s/covers/%s/%s.512.jpg" % [uploads_base, uuid, file], "volume": picked}


# ------------------------------------------------------------------ matching

## The MangaDex ID for a series, or "" when it can't be matched for certain.
func find(manga: Dictionary) -> String:
	var direct := mangadex_id_from_source(manga)
	if not direct.is_empty():
		return direct
	var trackers: Dictionary = manga.get("trackers", {})
	var key := match_key(trackers)
	if key.is_empty():
		return ""  # not tracked: no safe way to match
	var hit: Variant = _cache.get("match:" + key)
	if typeof(hit) == TYPE_DICTIONARY:
		if not str(hit.id).is_empty() or _now() - float(hit.get("t", 0)) < RETRY_MISS:
			return str(hit.id)
	await _wait_turn("match:" + key)
	var found := ""
	var titles: Array[String] = []
	for t in [str(manga.get("title", ""))] + Array(manga.get("tracker_titles", [])):
		var s := str(t).strip_edges()
		if not s.is_empty() and not titles.has(s):
			titles.append(s)
	for title in titles.slice(0, 3):
		var res := await _api_get("/manga?limit=20&title=%s&contentRating[]=safe&contentRating[]=suggestive&contentRating[]=erotica&contentRating[]=pornographic" % title.uri_encode())
		if res.is_empty():
			continue
		for m in res.get("data", []):
			if typeof(m) != TYPE_DICTIONARY:
				continue
			var attrs: Dictionary = m.get("attributes", {})
			if links_match(attrs.get("links", {}), trackers):
				found = str(m.id)
				_store_lang(found, str(attrs.get("originalLanguage", "")))
				break
		if not found.is_empty():
			break
	_cache["match:" + key] = {"id": found, "t": _now()}
	_save_later()
	_busy.erase("match:" + key)
	return found


## "MangaDex" source in Suwayomi: the manga URL holds the MangaDex ID.
static func mangadex_id_from_source(manga: Dictionary) -> String:
	if not str(manga.get("source_name", "")).to_lower().contains("mangadex"):
		return ""
	var re := RegEx.create_from_string(UUID_RE)
	var m := re.search(str(manga.get("url", "")).to_lower())
	return m.get_string() if m != null else ""


## A stable cache key from the tracker IDs we can match on ("al:1234").
static func match_key(trackers: Dictionary) -> String:
	for tid in [2, 1, 7, 3]:
		if trackers.has(tid):
			return "%s:%s" % [TRACKER_LINKS[tid], str(trackers[tid])]
	return ""


## True when any of the result's tracker links equals one of ours.
static func links_match(links: Variant, trackers: Dictionary) -> bool:
	if typeof(links) != TYPE_DICTIONARY:
		return false
	for tid in trackers:
		var key: String = TRACKER_LINKS.get(int(tid), "")
		if key.is_empty() or not links.has(key):
			continue
		var theirs := str(links[key]).strip_edges().to_lower()
		var ours := int(trackers[tid])
		if theirs.is_valid_int() and int(theirs) == ours:
			return true
		# MangaUpdates' newer IDs are written in base 36 on MangaDex.
		if key == "mu" and base36(theirs) == ours:
			return true
	return false


static func base36(s: String) -> int:
	var n := 0
	for ch in s:
		var d := "0123456789abcdefghijklmnopqrstuvwxyz".find(ch)
		if d < 0:
			return -1
		n = n * 36 + d
	return n


# ------------------------------------------------------------------- volumes

## {covers: [{volume: float, file, locale}], ranges: [[volume, first, last]], lang}
func volumes(uuid: String) -> Dictionary:
	var cached: Variant = _cache.get("vol:" + uuid)
	if typeof(cached) == TYPE_DICTIONARY and cached.has("covers") and _now() - float(cached.get("t", 0)) < REFRESH_VOLUMES:
		return cached
	await _wait_turn("vol:" + uuid)
	var covers: Array = []
	var offset := 0
	while true:
		var res := await _api_get("/cover?limit=100&offset=%d&manga[]=%s&order[volume]=asc" % [offset, uuid])
		if res.is_empty():
			break
		for c in res.get("data", []):
			var a: Dictionary = c.get("attributes", {}) if typeof(c) == TYPE_DICTIONARY else {}
			var file := str(a.get("fileName", ""))
			if file.is_empty():
				continue
			var vol: Variant = a.get("volume")
			covers.append({"volume": float(vol) if vol != null and str(vol).is_valid_float() else -1.0, "file": file, "locale": str(a.get("locale", ""))})
		offset += 100
		if offset >= int(res.get("total", 0)):
			break
	var ranges: Array = []
	var agg := await _api_get("/manga/%s/aggregate" % uuid)
	if typeof(agg.get("volumes")) == TYPE_DICTIONARY:
		ranges = parse_aggregate(agg.volumes)
	var entry := {"covers": covers, "ranges": ranges, "lang": _lang_of(uuid), "t": _now()}
	if covers.is_empty() and typeof(cached) == TYPE_DICTIONARY:
		entry = cached  # keep what we had if MangaDex didn't answer
	_cache["vol:" + uuid] = entry
	_save_later()
	_busy.erase("vol:" + uuid)
	return entry


## MangaDex aggregate -> [[volume, first chapter, last chapter]], by volume.
static func parse_aggregate(vols: Dictionary) -> Array:
	var out: Array = []
	for k in vols:
		var v: Variant = vols[k]
		if typeof(v) != TYPE_DICTIONARY or not str(k).is_valid_float():
			continue
		var lo := INF
		var hi := -INF
		var chapters: Variant = v.get("chapters", {})
		if typeof(chapters) != TYPE_DICTIONARY:
			continue
		for c in chapters:
			if str(c).is_valid_float():
				lo = minf(lo, float(c))
				hi = maxf(hi, float(c))
		if lo != INF:
			out.append([float(k), lo, hi])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return out


## The volume a chapter belongs to. MangaDex often only knows some chapters
## (licensed series), so between known volumes it interpolates, and past the
## last one it carries on at that series' chapters-per-volume pace.
static func volume_for_chapter(ranges: Array, chapter: float) -> float:
	if ranges.is_empty():
		return 1.0
	var first: Array = ranges[0]
	if chapter < float(first[1]) - 0.001:
		return maxf(1.0, float(first[0]) - ceilf((float(first[1]) - chapter) / 9.0))
	for i in ranges.size():
		var r: Array = ranges[i]
		if chapter <= float(r[2]) + 0.001:
			if chapter >= float(r[1]) - 0.001:
				return r[0]
			# In the gap between the previous known volume and this one.
			var p: Array = ranges[i - 1]
			var frac := (chapter - float(p[2])) / maxf(0.001, float(r[1]) - float(p[2]))
			return clampf(roundf(lerpf(float(p[0]), float(r[0]), frac)), float(p[0]), float(r[0]))
	var last: Array = ranges[ranges.size() - 1]
	var per := 9.0
	if ranges.size() > 1 and float(last[0]) > float(first[0]):
		per = clampf((float(last[2]) - float(first[1]) + 1.0) / (float(last[0]) - float(first[0]) + 1.0), 4.0, 15.0)
	return float(last[0]) + ceilf((chapter - float(last[2])) / per)


## No chapter list on MangaDex (licensed series): spread the series'
## chapters evenly over its volumes, assuming 4-15 chapters a volume.
static func estimate_volume(covers: Array, chapter: float, chapter_count: int) -> float:
	var last := 1.0
	for c in covers:
		last = maxf(last, float(c.volume))
	var per := 9.0
	if chapter_count > 0:
		per = clampf(float(chapter_count) / last, 4.0, 15.0)
	return clampf(ceilf(maxf(1.0, chapter) / per), 1.0, last)


## Cover file for a volume: that volume (or the nearest earlier one with a
## cover), preferring the original edition's art.
static func pick_cover(covers: Array, volume: float, lang: String) -> String:
	var best := ""
	var best_vol := -INF
	var best_rank := 99
	for c in covers:
		var v := float(c.volume)
		if v > volume + 0.001:
			continue
		var rank := _locale_rank(str(c.locale), lang)
		if v > best_vol + 0.001 or (absf(v - best_vol) <= 0.001 and rank < best_rank):
			best = c.file
			best_vol = v
			best_rank = rank
	if best.is_empty():
		# Only later volumes have covers: take the earliest.
		for c in covers:
			if best.is_empty() or float(c.volume) < best_vol:
				best = c.file
				best_vol = float(c.volume)
	return best


static func _locale_rank(locale: String, lang: String) -> int:
	if locale == lang:
		return 0
	if locale == "en":
		return 1
	if locale == "ja":
		return 2
	return 3


# ---------------------------------------------------------------- plumbing

func _api_get(path: String) -> Dictionary:
	var res := await Api.http(api_base + path, HTTPClient.METHOD_GET, PackedStringArray(["User-Agent: " + USER_AGENT, "Accept: application/json"]), "", 20.0)
	if not res.ok:
		return {}
	var data: Variant = JSON.parse_string((res.body as PackedByteArray).get_string_from_utf8())
	return data if typeof(data) == TYPE_DICTIONARY else {}


## One lookup per key at a time, and requests spaced out for MangaDex.
func _wait_turn(key: String) -> void:
	while _busy.has(key):
		await get_tree().process_frame
	_busy[key] = true
	while Time.get_ticks_msec() / 1000.0 < _next_at:
		await get_tree().process_frame
	_next_at = Time.get_ticks_msec() / 1000.0 + SPACING


func _store_lang(uuid: String, lang: String) -> void:
	if not lang.is_empty():
		_cache["lang:" + uuid] = lang


func _lang_of(uuid: String) -> String:
	return str(_cache.get("lang:" + uuid, "ja"))


func _now() -> float:
	return Time.get_unix_time_from_system()


func _save_later() -> void:
	if _dirty:
		return
	_dirty = true
	await get_tree().create_timer(2.0).timeout
	_dirty = false
	var f := FileAccess.open(CACHE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_cache))
