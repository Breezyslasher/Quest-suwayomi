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
	var p := await ImageCache.page(pages.pages[0])
	check(p.texture != null and abs(p.aspect - 400.0 / 580.0) < 0.01, "page decodes with aspect %.3f" % p.aspect)
	var wide := await ImageCache.page(pages.pages[3])
	check(wide.aspect > 1.0, "wide spread page detected")
	check(ImageCache.has_page(pages.pages[0]), "page kept in memory")
	var again := await ImageCache.page(pages.pages[0])
	check(again.texture == p.texture, "second request served from memory")

	check((await Api.save_progress(102, 3, false)).is_empty(), "progress saves")

	var bad := ImageCache.decode_image(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]), 512)
	check(bad == null, "garbage bytes are rejected, not crashed on")

	print("%d failure(s)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
