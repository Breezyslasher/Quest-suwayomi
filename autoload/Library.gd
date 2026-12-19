extends Node
## Library state (autoload "Library"): categories, the series in each, and the
## reading progress the books show (unread badges, bookmark ribbons).

signal loading_started
signal loaded
signal failed(message: String)

## [{id, name, order, mangas: [manga, ...]}] in the server's category order.
var shelves: Array = []
var mangas: Array = []
var categories: Array = []
var server_name := ""
var last_error := ""
var is_loading := false


func refresh() -> void:
	if is_loading:
		return
	is_loading = true
	loading_started.emit()
	if not Api.is_configured():
		_fail("No server set up yet")
		return
	Diag.log("asking server for its name")
	server_name = await Api.probe(Api.base_url(), 8.0)
	Diag.log("server: '%s'; asking for the library" % server_name)
	var res := await Api.fetch_library()
	Diag.log("library answer: %d series, error='%s'" % [res.mangas.size(), res.error])
	is_loading = false
	if not res.error.is_empty():
		_fail(res.error)
		return
	mangas = res.mangas
	categories = res.categories
	shelves = group_by_category(res.categories, res.mangas)
	last_error = ""
	loaded.emit()


func _fail(message: String) -> void:
	is_loading = false
	last_error = message
	failed.emit(message)


## One bookcase per category, in the server's order. Series with no category
## go on the "Default" bookcase (Suwayomi's category 0). Empty categories are
## skipped so the room doesn't fill up with bare shelves.
static func group_by_category(categories: Array, all_mangas: Array) -> Array:
	var by_id := {}
	var out: Array = []
	var default_shelf := {"id": 0, "name": "Default", "order": -1, "mangas": []}
	for c in categories:
		var shelf := {"id": c.id, "name": c.name if not str(c.name).is_empty() else "Category", "order": c.order, "mangas": []}
		if int(c.id) == 0:
			default_shelf = shelf
			default_shelf.name = "Library" if str(c.name) == "Default" else c.name
		else:
			by_id[int(c.id)] = shelf
			out.append(shelf)
	if default_shelf.name == "Default":
		default_shelf.name = "Library"
	for m in all_mangas:
		var placed := false
		for cid in m.categories:
			if by_id.has(int(cid)):
				by_id[int(cid)].mangas.append(m)
				placed = true
		if not placed:
			default_shelf.mangas.append(m)
	var result: Array = []
	if not default_shelf.mangas.is_empty():
		result.append(default_shelf)
	for shelf in out:
		if not shelf.mangas.is_empty():
			result.append(shelf)
	return result


## A series' categories changed on the server (moved to another bookcase).
func recategorize(manga: Dictionary, category_ids: Array) -> void:
	manga.categories = category_ids
	shelves = group_by_category(categories, mangas)


## Is this series in the library (bought)?
func owns(manga_id: int) -> bool:
	for m in mangas:
		if int(m.id) == manga_id:
			return true
	return false


## A series was bought in a bookstore: put it on its category's shelf.
## Returns the library's copy of it.
func add_bought(manga: Dictionary, category_id: int) -> Dictionary:
	for m in mangas:
		if int(m.id) == int(manga.id):
			return m
	var copy := manga.duplicate(true)
	copy.categories = [category_id] if category_id != 0 else []
	copy.in_library = true
	if int(copy.get("unread", 0)) == 0:
		copy.unread = int(copy.get("chapter_count", 0))
	mangas.append(copy)
	mangas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.title).naturalnocasecmp_to(str(b.title)) < 0)
	shelves = group_by_category(categories, mangas)
	return copy


## A series was thrown out (taken out of the library on the server).
func forget(manga_id: int) -> void:
	mangas = mangas.filter(func(m: Dictionary) -> bool: return int(m.id) != manga_id)
	shelves = group_by_category(categories, mangas)


## After reading: keep the shelf badge in step without a full reload.
func set_unread(manga_id: int, unread: int) -> void:
	for m in mangas:
		if m.id == manga_id:
			m.unread = unread
