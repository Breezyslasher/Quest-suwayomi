extends Node
## Headless checks of the data layer against tests/mock_suwayomi.mjs:
##   node tests/mock_suwayomi.mjs 4599 &
##   godot --headless --path . res://tests/test_api.tscn
## Exits 0 when everything passes.

var failures := 0


func check(cond: bool, what: String) -> void:
	if cond:
		print("  ok   ", what)
	else:
		failures += 1
		printerr("  FAIL ", what)


func _ready() -> void:
	print("Quest Suwayomi data-layer tests")
	check(Settings.normalize_url("192.168.1.5") == "http://192.168.1.5:4567", "bare IP gets scheme and default port")
	check(Settings.normalize_url("https://manga.example/") == "https://manga.example", "explicit scheme kept, slash trimmed")
	check(Settings.normalize_url("http://10.0.0.2:8080") == "http://10.0.0.2:8080", "explicit port kept")

	Settings.profiles = []
	Settings.use_server("127.0.0.1:4599")
	check(Api.base_url() == "http://127.0.0.1:4599", "profile becomes active server")
	check(Api.auth_headers().is_empty(), "no login -> no Authorization header")

	var about := await Api.probe("http://127.0.0.1:4599")
	check(about.begins_with("Suwayomi-Server"), "probe finds server: " + about)
	check((await Api.probe("http://127.0.0.1:4598", 1.0)).is_empty(), "probe of closed port is empty")

	await Library.refresh()
	check(Library.last_error.is_empty(), "library loads: " + Library.last_error)
	check(Library.mangas.size() == 12, "12 series")
	var names: Array = Library.shelves.map(func(s): return s.name)
	check(names == ["Library", "Reading", "Favorites"], "shelves by category, empty skipped: %s" % [names])
	var total := 0
	for s in Library.shelves:
		total += s.mangas.size()
	check(total == 12, "every series on exactly one shelf")
	var first: Dictionary = Library.mangas[0]
	check(first.chapter_count > 0 and first.thumbnail.begins_with("/api/v1/manga/"), "series fields parsed")

	var ch := await Api.fetch_chapters(1)
	check(ch.error.is_empty() and ch.chapters.size() == 3, "chapters load")
	var start := Api.reading_start(ch.chapters)
	check(start.chapter == 1 and start.page == 2, "resume at first unread chapter, last page read: %s" % [start])

	var pages := await Api.fetch_page_urls(ch.chapters[1].id)
	check(pages.error.is_empty() and pages.pages.size() == 5, "page urls")
	check(str(pages.pages[0]).begins_with("http://127.0.0.1:4599/api/v1/manga/1/chapter/2/page/0"), "page urls are absolute")

	var cov := await ImageCache.cover(first.thumbnail)
	check(cov.texture != null, "cover decodes")
	check(cov.colors.has("spine") and cov.colors.has("text"), "cover colours picked")
	var cover_file := "%s.bin" % Api.absolute(first.thumbnail).md5_text()
	check(FileAccess.file_exists(ImageCache.COVER_DIR + "/" + cover_file), "covers are saved in their own folder")
	check(not FileAccess.file_exists(ImageCache.DISK_DIR + "/" + cover_file), "not in the page cache that gets cleared")
	var p := await ImageCache.page(pages.pages[0])
	check(p.texture != null and abs(p.aspect - 400.0 / 580.0) < 0.01, "page decodes with aspect %.3f" % p.aspect)
	var wide := await ImageCache.page(pages.pages[3])
	check(wide.aspect > 1.0, "wide spread page detected")
	check(ImageCache.has_page(pages.pages[0]), "page kept in memory")
	var again := await ImageCache.page(pages.pages[0])
	check(again.texture == p.texture, "second request served from memory")

	check((await Api.save_progress(102, 3, false)).is_empty(), "progress saves")

	# Moving a series between bookcases moves it between categories.
	check(Api.category_patch(1, 2) == {"clear": false, "add": [2], "remove": [1]}, "move: add the new category, drop the old")
	check(Api.category_patch(0, 2) == {"clear": false, "add": [2], "remove": []}, "from Default: just add")
	check(Api.category_patch(1, 0).clear, "to Default: no categories")
	var reading: Dictionary = Library.shelves[1]
	var mover: Dictionary = reading.mangas[0]
	var moved := await Api.move_manga(int(mover.id), 1, 2)
	check(moved.error.is_empty() and moved.categories == [2], "server moves it to Favorites: %s" % [moved])
	Library.recategorize(mover, moved.categories)
	var favs: Array = Library.shelves.filter(func(s): return s.name == "Favorites")
	check(not favs.is_empty() and (favs[0].mangas as Array).has(mover), "and it's on the Favorites shelf")
	var back := await Api.move_manga(int(mover.id), 2, 0)
	check(back.error.is_empty() and back.categories.is_empty(), "to Default clears its categories")
	Library.recategorize(mover, back.categories)
	check((Library.shelves[0].mangas as Array).has(mover), "and it's on the Library shelf")

	await _test_stores()
	await _test_auth()
	_test_webp()

	var bad := ImageCache.decode_image(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]), 512)
	check(bad == null, "garbage bytes are rejected, not crashed on")

	_test_volume_covers(Library.mangas)
	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _test_stores() -> void:
	var src := await Api.fetch_sources()
	check(src.error.is_empty() and src.sources.size() == 3, "three bookstores: %s" % [src.error])
	if src.sources.size() < 3:
		return
	check(src.sources[0].name == "After Dark (EN)" and src.sources[0].nsfw, "sorted by name, adult flag read")
	check(not src.sources[2].latest, "Old Paper has no Latest shelf")
	var shop: String = src.sources[1].id
	var p1 := await Api.fetch_store_page(shop, "POPULAR", 1)
	check(p1.error.is_empty() and p1.mangas.size() == 20 and p1.has_next, "Popular page 1: 20 books, more to come")
	var p3 := await Api.fetch_store_page(shop, "POPULAR", 3)
	check(p3.mangas.size() == 10 and not p3.has_next, "Popular page 3 is the last")
	var latest := await Api.fetch_store_page(shop, "LATEST", 1)
	check(latest.mangas.size() == 12, "Latest: 12 books")
	var found := await Api.fetch_store_page(shop, "SEARCH", 1, "fox")
	check(found.error.is_empty() and found.mangas.size() == 10 and str(found.mangas[0].title).ends_with("Fox"), "search a store: %s" % [found.error])
	check(p1.mangas[0].in_library and Library.owns(int(p1.mangas[0].id)), "a series you have shows as owned")
	var book: Dictionary = p1.mangas[1]
	check(not book.in_library and not Library.owns(int(book.id)), "a store book isn't owned yet")
	check(book.description.is_empty(), "store listings come without a blurb")
	var det := await Api.fetch_details(int(book.id))
	check(det.error.is_empty() and not det.manga.description.is_empty(), "details fill the blurb in")
	check((await Api.fetch_store_page("999", "POPULAR", 1)).error != "", "unknown store: error, no crash")

	var err := await Api.buy(int(book.id), 2)
	check(err.is_empty(), "buying works: " + err)
	var mine := Library.add_bought(det.manga, 2)
	check(Library.owns(int(book.id)) and mine.categories == [2], "bought series joins the library")
	var favs: Array = Library.shelves.filter(func(s): return s.name == "Favorites")
	check(not favs.is_empty() and (favs[0].mangas as Array).has(mine), "on the shelf of the category chosen")
	check(Library.add_bought(det.manga, 2) == mine and Library.mangas.size() == 13, "buying twice doesn't duplicate")
	check((await Api.fetch_source_chapters(int(book.id))).is_empty(), "server fetches its chapters")
	var again := await Api.fetch_store_page(shop, "POPULAR", 1)
	check(again.mangas[1].in_library, "the store now shows it owned")
	await Library.refresh()
	check(Library.owns(int(book.id)), "and it comes back on reload")
	var cats: Array = (Library.mangas.filter(func(m): return int(m.id) == int(book.id))[0] as Dictionary).categories
	check(cats == [2], "in the chosen category on the server: %s" % [cats])


func _test_volume_covers(mangas: Array) -> void:
	var tracked: Dictionary = {}
	for m in mangas:
		if not m.trackers.is_empty():
			tracked = m
	check(tracked.get("trackers", {}).get(2) == 118586, "tracker IDs come through from Suwayomi")
	check(is_equal_approx(float(tracked.get("progress_chapter", 0)), 61.0), "reading progress comes through")
	check(tracked.get("tracker_titles", []).has("Frieren"), "tracker titles come through")
	var VC = load("res://autoload/VolumeCovers.gd")
	check(VC.links_match({"al": "118586"}, {2: 118586}), "AniList link matches")
	check(not VC.links_match({"al": "220518"}, {2: 118586}), "a spin-off with another AniList ID is rejected")
	check(VC.links_match({"mu": "ugf5dzu"}, {7: VC.base36("ugf5dzu")}), "MangaUpdates base-36 link matches")
	check(not VC.links_match({}, {2: 1}), "no links, no match")
	check(VC.mangadex_id_from_source({"source_name": "MangaDex", "url": "/manga/B0B721FF-c388-4486-aa0f-c2b0bb321512"}) == "b0b721ff-c388-4486-aa0f-c2b0bb321512", "MangaDex source gives its ID directly")
	check(VC.mangadex_id_from_source({"source_name": "Other", "url": "/manga/b0b721ff-c388-4486-aa0f-c2b0bb321512"}) == "", "other sources aren't trusted for IDs")
	var ranges := [[1.0, 1.0, 2.0], [12.0, 111.0, 117.0], [13.0, 118.0, 127.0]]
	check(VC.volume_for_chapter(ranges, 1.0) == 1.0, "chapter 1 is volume 1")
	check(VC.volume_for_chapter(ranges, 60.0) == 7.0, "gap between known volumes is interpolated")
	check(VC.volume_for_chapter(ranges, 120.0) == 13.0, "known chapter gives its volume")
	check(VC.volume_for_chapter(ranges, 140.0) >= 14.0, "past the last known volume carries on")
	var covers := [{"volume": 1.0, "file": "v1en", "locale": "en"}, {"volume": 1.0, "file": "v1ja", "locale": "ja"}, {"volume": 3.0, "file": "v3ja", "locale": "ja"}]
	check(VC.pick_cover(covers, 1.0, "ja") == "v1ja", "original-language cover preferred")
	check(VC.pick_cover(covers, 2.0, "ja") == "v1ja", "missing volume falls back to the one before")
	check(VC.pick_cover(covers, 9.0, "ja") == "v3ja", "beyond the last cover uses the last")
	check(VC.estimate_volume(covers, 20.0, 30) == 2.0, "estimate spreads chapters over volumes")
	check(VC.match_key({7: 5, 2: 9}) == "al:9", "AniList is the preferred cache key")


## Signing in to servers in each of Suwayomi's auth modes (mock servers on
## 4601 basic, 4602 UI login, 4603 simple login): found by itself, the library
## loads, covers load, an expired login is renewed, and a wrong password
## gives a short message instead of a stack trace.
func _test_auth() -> void:
	var saved_profiles := Settings.profiles.duplicate(true)
	var saved_active := Settings.active_profile
	var modes := {4601: "basic", 4602: "jwt", 4603: "session"}
	for port: int in modes:
		var url := "http://127.0.0.1:%d" % port
		var want: String = modes[port]
		Settings.use_server(url, "reader", "s3cret")
		var err := await Api.sign_in(true)
		check(err.is_empty() and Api.auth_mode == want, "%s: signs in by itself (%s, %s)" % [want, Api.auth_mode, err])
		var lib := await Api.fetch_library()
		check(lib.error.is_empty() and lib.mangas.size() == 12, "%s: the library loads (%s)" % [want, lib.error])
		var cover := await Api.http(url + "/api/v1/manga/1/thumbnail", HTTPClient.METHOD_GET, Api.auth_headers())
		check(cover.ok, "%s: covers load with the login" % want)
		if want != "basic":
			await Api.http(url + "/mock/expire")
			lib = await Api.fetch_library()
			check(lib.error.is_empty() and lib.mangas.size() == 12, "%s: an expired login is renewed (%s)" % [want, lib.error])
		Settings.use_server(url, "reader", "wrong")
		lib = await Api.fetch_library()
		check(not lib.error.is_empty() and not lib.error.contains("\tat ") and lib.error.length() < 120, "%s: a wrong password says so briefly: %s" % [want, lib.error])
		Settings.use_server(url, "", "")
		lib = await Api.fetch_library()
		check(lib.error.contains("username and password") and lib.error.length() < 120, "%s: no login asks for one: %s" % [want, lib.error])
	check(Api.friendly_error("suwayomi.tachidesk.server.user.UnauthorizedException: Unauthorized\n\tat graphql.GraphQL.execute") == "Suwayomi wants you signed in: check the username and password", "a stack trace becomes one line")
	Settings.use_server("127.0.0.1:4599")
	Settings.profiles = saved_profiles
	Settings.active_profile = saved_active
	Settings.save_settings()


## Every kind of WebP decodes: lossy, lossless, with transparency, and
## animated (its first frame).
func _test_webp() -> void:
	var kinds := {"lossy": false, "lossless": false, "alpha_lossy": true, "alpha_lossless": true, "anim": false, "anim_alpha": true, "anim_lossless": false}
	for k: String in kinds:
		var bytes := FileAccess.get_file_as_bytes("res://tests/fixtures/webp/%s.webp" % k)
		var img := ImageCache.decode_image(bytes, 4096)
		var ok := img != null and img.get_width() == 64 and img.get_height() == 96
		if ok and k.begins_with("anim") and not k.ends_with("alpha"):
			# The first frame (red), not the second (green).
			var c := img.get_pixel(40, 10)
			ok = c.r > 0.6 and c.g < 0.4
		check(ok, "WebP %s decodes" % k)
	var still := ImageCache.webp_first_frame(FileAccess.get_file_as_bytes("res://tests/fixtures/webp/lossy.webp"))
	check(still.is_empty(), "a still WebP is used as it is")
