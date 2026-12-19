extends Node
## Suwayomi-Server client (autoload "Api"): GraphQL at /api/graphql, plain
## HTTP for images. Every call returns a Dictionary with an "error" string that
## is empty on success, so callers never have to guess what went wrong.

## Library with tracker links and reading progress (for volume covers).
const LIBRARY_QUERY := "query { categories { nodes { id name order } } mangas(condition: { inLibrary: true }) { nodes { id title thumbnailUrl description author artist genre status unreadCount chapters { totalCount } categories { nodes { id } } url source { name } trackRecords { nodes { trackerId remoteId title } } firstUnreadChapter { chapterNumber } latestReadChapter { chapterNumber } } } }"
## Older servers may not know the extra fields: this is the fallback.
const LIBRARY_QUERY_BASIC := "query { categories { nodes { id name order } } mangas(condition: { inLibrary: true }) { nodes { id title thumbnailUrl description author artist genre status unreadCount chapters { totalCount } categories { nodes { id } } } } }"
const CHAPTERS_QUERY := "query($mangaId: Int!) { chapters(condition: { mangaId: $mangaId }) { nodes { id name chapterNumber sourceOrder pageCount isRead lastPageRead } } }"
const PAGES_MUTATION := "mutation($chapterId: Int!) { fetchChapterPages(input: { chapterId: $chapterId }) { pages } }"
## Move a series between categories. clear empties its categories (it goes to
## Default); add/remove are category ids.
const CATEGORY_MUTATION := "mutation($id: Int!, $clear: Boolean, $add: [Int!], $remove: [Int!]) { updateMangaCategories(input: { id: $id, patch: { clearCategories: $clear, addToCategories: $add, removeFromCategories: $remove } }) { manga { id categories { nodes { id } } } } }"
const PROGRESS_MUTATION := "mutation($id: Int!, $lastPageRead: Int!, $isRead: Boolean!) { updateChapter(input: { id: $id, patch: { lastPageRead: $lastPageRead, isRead: $isRead } }) { chapter { id } } }"
const ABOUT_QUERY := "{ aboutServer { name version } }"

# Bookstores (sources)
const SOURCES_QUERY := "{ sources { nodes { id name lang displayName isNsfw supportsLatest } } }"
const STORE_FIELDS := "id title thumbnailUrl inLibrary description author artist genre status url initialized source { name }"
## One page of a store: Popular, Latest or a search. The input goes as one
## object (as Suwayomi's web UI sends it), source id as a string.
const STORE_MUTATION := "mutation($input: FetchSourceMangaInput!) { fetchSourceManga(input: $input) { hasNextPage mangas { " + STORE_FIELDS + " } } }"
## Full details of one series from its source (blurb, author, genres).
const DETAILS_MUTATION := "mutation($id: Int!) { fetchManga(input: { id: $id }) { manga { " + STORE_FIELDS + " } } }"
const REMOVE_MUTATION := "mutation($id: Int!) { updateManga(input: { id: $id, patch: { inLibrary: false } }) { manga { id inLibrary } } }"
const BUY_MUTATION := "mutation($id: Int!) { updateManga(input: { id: $id, patch: { inLibrary: true } }) { manga { id inLibrary } } }"
## Ask the source for a series' chapter list (needed before a first read).
const FETCH_CHAPTERS_MUTATION := "mutation($id: Int!) { fetchChapters(input: { mangaId: $id }) { chapters { id } } }"

const MAX_REQUESTS := 8

var _active := 0


func base_url() -> String:
	return Settings.server_url()


func is_configured() -> bool:
	return not base_url().is_empty()


## How the server wants you signed in, found by sign_in() the way Suwayomi's
## auth modes work:
##   "none"     no login
##   "jwt"      UI login: the login mutation hands out a token, sent as a
##              Bearer header and the suwayomi-server-token cookie
##   "session"  simple login: POST /login.html gives a session cookie
##   "basic"    HTTP Basic on every request
## "" until known for this server and login.
var auth_mode := ""
var _token := ""
var _cookie := ""
## Server, username and password the sign-in above belongs to.
var _auth_key := ""
var _signing_in := false
var _sign_in_error := ""
signal _signed_in

## A query only a signed-in user may make (aboutServer is open to anyone).
const PROTECTED_QUERY := "query { categories { nodes { id } } }"
const LOGIN_MUTATION := "mutation Login($username: String!, $password: String!) { login(input: { username: $username, password: $password }) { accessToken refreshToken } }"


func _key() -> String:
	return "%s|%s|%s" % [base_url(), Settings.username(), Settings.password()]


func auth_headers() -> PackedStringArray:
	var headers := PackedStringArray()
	var mode := auth_mode if _auth_key == _key() else ""
	match mode:
		"none":
			pass
		"jwt":
			headers.append("Authorization: Bearer " + _token)
			headers.append("Cookie: suwayomi-server-token=" + _token)
		"session":
			headers.append("Cookie: " + _cookie)
		_:
			var user := Settings.username()
			if not user.is_empty():
				var basic := Marshalls.utf8_to_base64("%s:%s" % [user, Settings.password()])
				headers.append("Authorization: Basic " + basic)
	return headers


## Work out how the active server wants you signed in and sign in (again,
## with `force`). Returns "" or why it failed. Calls made meanwhile wait.
func sign_in(force: bool = false) -> String:
	if _signing_in:
		await _signed_in
		return _sign_in_error
	if not force and auth_mode != "" and _auth_key == _key():
		return ""
	_signing_in = true
	_sign_in_error = await _detect_and_sign_in()
	_signing_in = false
	_signed_in.emit()
	return _sign_in_error


func _detect_and_sign_in() -> String:
	var url := base_url()
	var user := Settings.username()
	var pass_word := Settings.password()
	_auth_key = _key()
	_token = ""
	_cookie = ""
	# Open to anyone? Then send no login at all.
	auth_mode = "none"
	var open := await _raw_graphql(url, PROTECTED_QUERY, {}, PackedStringArray(), 15.0)
	if open.error.is_empty():
		Diag.log("sign-in: the server needs no login")
		return ""
	if not open.reachable:
		auth_mode = ""
		return open.error
	if user.is_empty():
		auth_mode = ""
		return "Suwayomi wants a username and password"
	# UI login: a token from the login mutation.
	var login := await _raw_graphql(url, LOGIN_MUTATION, {"username": user, "password": pass_word}, PackedStringArray(), 15.0)
	var tokens: Variant = (login.data as Dictionary).get("login")
	if typeof(tokens) == TYPE_DICTIONARY and not str(tokens.get("accessToken", "")).is_empty():
		_token = str(tokens.accessToken)
		auth_mode = "jwt"
		if await _signed_in_ok(url):
			Diag.log("sign-in: UI login (token)")
			return ""
	# Simple login: a session cookie from the login form.
	var form := "user=%s&pass=%s" % [user.uri_encode(), pass_word.uri_encode()]
	var res := await http(url + "/login.html", HTTPClient.METHOD_POST, PackedStringArray(["Content-Type: application/x-www-form-urlencoded"]), form, 15.0, false)
	var cookie := _session_cookie(res.get("headers", PackedStringArray()))
	if int(res.code) >= 300 and int(res.code) < 400 and not cookie.is_empty():
		_cookie = cookie
		auth_mode = "session"
		if await _signed_in_ok(url):
			Diag.log("sign-in: simple login (session cookie)")
			return ""
	# Basic auth.
	_cookie = ""
	_token = ""
	auth_mode = "basic"
	if await _signed_in_ok(url):
		Diag.log("sign-in: basic auth")
		return ""
	auth_mode = ""
	return "Suwayomi didn't accept that username and password"


func _signed_in_ok(url: String) -> bool:
	var res := await _raw_graphql(url, PROTECTED_QUERY, {}, auth_headers(), 15.0)
	return res.error.is_empty()


## The name=value part of the session cookie in a Set-Cookie header.
static func _session_cookie(headers: PackedStringArray) -> String:
	for h in headers:
		if h.to_lower().begins_with("set-cookie:"):
			var value := h.substr(11).strip_edges().get_slice(";", 0)
			if not value.is_empty():
				return value
	return ""


## A server error fit to show: the first line, without a Java stack trace.
static func friendly_error(message: String) -> String:
	if message.contains("Unauthorized") or message.contains("UnauthorizedException"):
		return "Suwayomi wants you signed in: check the username and password"
	var line := message.strip_edges().get_slice("\n", 0).strip_edges()
	if line.length() > 160:
		line = line.substr(0, 157) + "..."
	return line


static func _is_auth_error(res: Dictionary) -> bool:
	return int(res.get("code", 0)) == 401 or str(res.get("raw_error", "")).contains("Unauthorized")


func absolute(path: String) -> String:
	if path.begins_with("http://") or path.begins_with("https://"):
		return path
	return base_url() + ("" if path.begins_with("/") else "/") + path


## One HTTP round trip, at most MAX_REQUESTS at a time.
## Returns {"ok": bool, "code": int, "body": PackedByteArray, "error": String}.
## Returns {"ok", "code", "body", "headers", "error"}; `follow` false keeps a
## redirect as the answer (its Set-Cookie is what a login form gives).
func http(url: String, method: int = HTTPClient.METHOD_GET, headers: PackedStringArray = PackedStringArray(), body: String = "", timeout: float = 30.0, follow: bool = true) -> Dictionary:
	while _active >= MAX_REQUESTS:
		await get_tree().process_frame
	_active += 1
	var req := HTTPRequest.new()
	req.timeout = timeout
	req.use_threads = true
	req.max_redirects = 8 if follow else 0
	add_child(req)
	var err := req.request(url, headers, method, body)
	if err != OK:
		req.queue_free()
		_active -= 1
		return {"ok": false, "code": 0, "body": PackedByteArray(), "error": "Could not start request (%s)" % error_string(err)}
	var res: Array = await req.request_completed
	req.queue_free()
	_active -= 1
	var result: int = res[0]
	var code: int = res[1]
	var got_headers: PackedStringArray = res[2]
	var bytes: PackedByteArray = res[3]
	if not follow and code >= 300 and code < 400:
		return {"ok": false, "code": code, "body": bytes, "headers": got_headers, "error": "Redirected"}
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "code": code, "body": bytes, "headers": got_headers, "error": _result_text(result)}
	if code < 200 or code >= 300:
		var why := "Server answered HTTP %d" % code
		if code == 401:
			why = "Suwayomi wants a username and password"
		return {"ok": false, "code": code, "body": bytes, "headers": got_headers, "error": why}
	return {"ok": true, "code": code, "body": bytes, "headers": got_headers, "error": ""}


static func _result_text(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Can't reach the server"
		HTTPRequest.RESULT_TIMEOUT:
			return "The server took too long to answer"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Secure connection failed"
		_:
			return "Network error (%d)" % result


## GraphQL call against `url` (defaults to the active server).
## Returns {"data": Dictionary, "error": String}.
func graphql(query: String, variables: Dictionary = {}, timeout: float = 30.0, url: String = "") -> Dictionary:
	# Calls to the active server sign in first, and once more if the login
	# has expired meanwhile.
	var active := url.is_empty()
	if active and Settings.username() != "" and (auth_mode == "" or _auth_key != _key()):
		var err := await sign_in()
		if not err.is_empty():
			return {"data": {}, "error": err}
	var target := url if not url.is_empty() else base_url()
	var res := await _raw_graphql(target, query, variables, auth_headers(), timeout)
	if active and _is_auth_error(res):
		if Settings.username().is_empty():
			return {"data": {}, "error": "Suwayomi wants a username and password"}
		var err := await sign_in(true)
		if not err.is_empty():
			return {"data": {}, "error": err}
		res = await _raw_graphql(target, query, variables, auth_headers(), timeout)
	return {"data": res.data, "error": res.error}


## One GraphQL round trip. Returns {"data", "error" (fit to show),
## "raw_error", "code", "reachable"}.
func _raw_graphql(url: String, query: String, variables: Dictionary, headers: PackedStringArray, timeout: float) -> Dictionary:
	var h := headers.duplicate()
	h.append("Content-Type: application/json")
	var body := JSON.stringify({"query": query, "variables": variables})
	var res := await http(url + "/api/graphql", HTTPClient.METHOD_POST, h, body, timeout)
	var out := {"data": {}, "error": "", "raw_error": "", "code": int(res.code), "reachable": int(res.code) > 0}
	if not res.ok:
		out.error = res.error
		out.raw_error = res.error
		return out
	var parsed: Variant = JSON.parse_string((res.body as PackedByteArray).get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		out.error = "That doesn't look like a Suwayomi server"
		return out
	var data: Variant = parsed.get("data")
	var errors: Variant = parsed.get("errors")
	if typeof(data) != TYPE_DICTIONARY or (typeof(errors) == TYPE_ARRAY and not errors.is_empty() and str(errors).contains("Unauthorized")):
		var msg := "Suwayomi returned no data"
		if typeof(errors) == TYPE_ARRAY and not errors.is_empty() and typeof(errors[0]) == TYPE_DICTIONARY:
			msg = str(errors[0].get("message", msg))
		out.raw_error = msg
		out.error = friendly_error(msg)
		if typeof(data) == TYPE_DICTIONARY:
			out.data = data
		return out
	out.data = data
	return out


## Library categories and the series in them.
## Returns {"categories": [{id, name, order}], "mangas": [...], "error"}.
func fetch_library() -> Dictionary:
	var res := await graphql(LIBRARY_QUERY, {}, 90.0)
	if not res.error.is_empty() and res.data.is_empty() and (res.error.contains("Validation") or res.error.contains("FieldUndefined") or res.error.contains("undefined")):
		res = await graphql(LIBRARY_QUERY_BASIC, {}, 90.0)
	if not res.error.is_empty():
		return {"categories": [], "mangas": [], "error": res.error}
	var categories: Array = []
	for n in nodes(res.data, "categories"):
		if typeof(n) == TYPE_DICTIONARY and typeof(n.get("id")) != TYPE_NIL:
			categories.append({"id": int(n.id), "name": str_or_empty(n.get("name")), "order": int(n.get("order", 0))})
	categories.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.order < b.order)
	var mangas: Array = []
	for n in nodes(res.data, "mangas"):
		var m := parse_manga(n)
		if not m.is_empty():
			mangas.append(m)
	mangas.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.title.naturalnocasecmp_to(b.title) < 0)
	return {"categories": categories, "mangas": mangas, "error": ""}


static func parse_manga(n: Variant) -> Dictionary:
	if typeof(n) != TYPE_DICTIONARY or typeof(n.get("id")) == TYPE_NIL:
		return {}
	var chapters: Variant = n.get("chapters")
	var cats: Array = []
	for c in nodes(n, "categories"):
		if typeof(c) == TYPE_DICTIONARY and typeof(c.get("id")) != TYPE_NIL:
			cats.append(int(c.id))
	var genres: Array = []
	if typeof(n.get("genre")) == TYPE_ARRAY:
		for g in n.genre:
			genres.append(str(g))
	var trackers := {}
	var tracker_titles: Array = []
	for t in nodes(n, "trackRecords"):
		if typeof(t) == TYPE_DICTIONARY and typeof(t.get("trackerId")) != TYPE_NIL and typeof(t.get("remoteId")) != TYPE_NIL:
			trackers[int(t.trackerId)] = int(t.remoteId)
			if not str_or_empty(t.get("title")).is_empty():
				tracker_titles.append(str(t.title))
	var progress := 1.0
	var unread_ch: Variant = n.get("firstUnreadChapter")
	var read_ch: Variant = n.get("latestReadChapter")
	if typeof(unread_ch) == TYPE_DICTIONARY and typeof(unread_ch.get("chapterNumber")) in [TYPE_INT, TYPE_FLOAT] and float(unread_ch.chapterNumber) > 0:
		progress = float(unread_ch.chapterNumber)
	elif typeof(read_ch) == TYPE_DICTIONARY and typeof(read_ch.get("chapterNumber")) in [TYPE_INT, TYPE_FLOAT] and float(read_ch.chapterNumber) > 0:
		progress = float(read_ch.chapterNumber)
	var source: Variant = n.get("source")
	return {
		"id": int(n.id),
		"url": str_or_empty(n.get("url")),
		"source_name": str_or_empty(source.get("name")) if typeof(source) == TYPE_DICTIONARY else "",
		"trackers": trackers,
		"tracker_titles": tracker_titles,
		"progress_chapter": progress,
		"title": str_or_empty(n.get("title")) if not str_or_empty(n.get("title")).is_empty() else "Untitled",
		"thumbnail": str_or_empty(n.get("thumbnailUrl")),
		"description": str_or_empty(n.get("description")).strip_edges(),
		"author": str_or_empty(n.get("author")),
		"artist": str_or_empty(n.get("artist")),
		"genres": genres,
		"status": str_or_empty(n.get("status")),
		"unread": int_or(n.get("unreadCount"), 0),
		"chapter_count": int_or(chapters.get("totalCount"), 0) if typeof(chapters) == TYPE_DICTIONARY else 0,
		"categories": cats,
		"in_library": n.get("inLibrary") == true,
		"initialized": n.get("initialized") != false,
	}


## A series' chapters in reading order.
func fetch_chapters(manga_id: int) -> Dictionary:
	var res := await graphql(CHAPTERS_QUERY, {"mangaId": manga_id})
	if not res.error.is_empty():
		return {"chapters": [], "error": res.error}
	var chapters: Array = []
	for n in nodes(res.data, "chapters"):
		if typeof(n) == TYPE_DICTIONARY and typeof(n.get("id")) != TYPE_NIL:
			chapters.append({
				"id": int(n.id),
				"name": str_or_empty(n.get("name")),
				"number": float(n.chapterNumber) if typeof(n.get("chapterNumber")) != TYPE_NIL else -1.0,
				"order": int_or(n.get("sourceOrder"), 0),
				"page_count": int_or(n.get("pageCount"), 0),
				"is_read": bool(n.get("isRead", false)),
				"last_page": int_or(n.get("lastPageRead"), 0),
			})
	return {"chapters": order_chapters(chapters), "error": ""}


## Absolute page-image URLs for one chapter (Suwayomi downloads it if needed).
func fetch_page_urls(chapter_id: int) -> Dictionary:
	var res := await graphql(PAGES_MUTATION, {"chapterId": chapter_id}, 90.0)
	if not res.error.is_empty():
		return {"pages": [], "error": res.error}
	var payload: Variant = res.data.get("fetchChapterPages")
	var pages: Array = []
	if typeof(payload) == TYPE_DICTIONARY and typeof(payload.get("pages")) == TYPE_ARRAY:
		for p in payload.pages:
			if typeof(p) == TYPE_STRING and not str(p).is_empty():
				pages.append(absolute(str(p)))
	return {"pages": pages, "error": ""}


# ---------------------------------------------------------------- bookstores

## Installed sources, each a bookstore: [{id (string), name, lang, nsfw,
## latest}], sorted by name.
func fetch_sources() -> Dictionary:
	var res := await graphql(SOURCES_QUERY)
	if not res.error.is_empty():
		return {"sources": [], "error": res.error}
	var out: Array = []
	for n in nodes(res.data, "sources"):
		if typeof(n) != TYPE_DICTIONARY or typeof(n.get("id")) == TYPE_NIL:
			continue
		var display := str_or_empty(n.get("displayName"))
		out.append({
			"id": str(n.id),
			"name": display if not display.is_empty() else str_or_empty(n.get("name")),
			"lang": str_or_empty(n.get("lang")),
			"nsfw": bool(n.get("isNsfw", false)),
			"latest": bool(n.get("supportsLatest", true)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	return {"sources": out, "error": ""}


## A page of a store's shelf: kind is "POPULAR", "LATEST" or "SEARCH".
## Returns {"mangas": [...], "has_next": bool, "error"}.
func fetch_store_page(source_id: String, kind: String, page: int, query: String = "") -> Dictionary:
	var input := {"source": source_id, "type": kind, "page": page}
	if kind == "SEARCH":
		input["query"] = query
	var res := await graphql(STORE_MUTATION, {"input": input}, 60.0)
	if not res.error.is_empty():
		return {"mangas": [], "has_next": false, "error": res.error}
	var payload: Variant = res.data.get("fetchSourceManga")
	if typeof(payload) != TYPE_DICTIONARY:
		return {"mangas": [], "has_next": false, "error": "The store sent nothing back"}
	var mangas: Array = []
	for n in payload.get("mangas", []):
		var m := parse_manga(n)
		if not m.is_empty():
			mangas.append(m)
	return {"mangas": mangas, "has_next": bool(payload.get("hasNextPage", false)), "error": ""}


## Fill in a store book's details (blurb, author...). Returns {"manga", "error"}.
func fetch_details(manga_id: int) -> Dictionary:
	var res := await graphql(DETAILS_MUTATION, {"id": manga_id}, 60.0)
	if not res.error.is_empty():
		return {"manga": {}, "error": res.error}
	var payload: Variant = res.data.get("fetchManga")
	var m := parse_manga(payload.get("manga") if typeof(payload) == TYPE_DICTIONARY else null)
	return {"manga": m, "error": "" if not m.is_empty() else "No details"}


## Buy: add a series to the library, on a category's shelf (0: none).
## Returns the error, "" on success.
func buy(manga_id: int, category_id: int) -> String:
	var res := await graphql(BUY_MUTATION, {"id": manga_id})
	if not res.error.is_empty():
		return res.error
	if category_id != 0:
		var moved := await move_manga(manga_id, 0, category_id)
		return moved.error
	return ""


## Take a series out of the library (it stays on the server, like a book
## given away: it can be bought again in a bookstore). Returns the error, ""
## on success.
func remove_from_library(manga_id: int) -> String:
	var res := await graphql(REMOVE_MUTATION, {"id": manga_id})
	return res.error


## Have the server fetch a series' chapter list from its source.
func fetch_source_chapters(manga_id: int) -> String:
	var res := await graphql(FETCH_CHAPTERS_MUTATION, {"id": manga_id}, 90.0)
	return res.error


## What to ask the server for when a series moves from one category's
## bookcase to another's. Category 0 is Default (no category): moving there
## empties the series' categories; moving from it just adds the new one.
## Other categories the series is in are kept.
static func category_patch(from_cat: int, to_cat: int) -> Dictionary:
	if to_cat == 0:
		return {"clear": true, "add": [], "remove": []}
	return {"clear": false, "add": [to_cat], "remove": [] if from_cat == 0 else [from_cat]}


## Move a series to another category. Returns {"categories": [ids], "error"}.
func move_manga(manga_id: int, from_cat: int, to_cat: int) -> Dictionary:
	if not is_configured():
		return {"categories": [], "error": "No server set up"}
	var vars := category_patch(from_cat, to_cat)
	vars["id"] = manga_id
	var res := await graphql(CATEGORY_MUTATION, vars)
	if not res.error.is_empty():
		return {"categories": [], "error": res.error}
	var cats: Array = []
	var manga: Variant = (res.data.get("updateMangaCategories", {}) as Dictionary).get("manga", {}) if typeof(res.data.get("updateMangaCategories")) == TYPE_DICTIONARY else {}
	for c in nodes(manga, "categories"):
		if typeof(c) == TYPE_DICTIONARY and typeof(c.get("id")) != TYPE_NIL:
			cats.append(int(c.id))
	return {"categories": cats, "error": ""}


## Remember where the reader is.
func save_progress(chapter_id: int, last_page: int, is_read: bool) -> String:
	var res := await graphql(PROGRESS_MUTATION, {"id": chapter_id, "lastPageRead": last_page, "isRead": is_read})
	if not res.error.is_empty():
		push_warning("Progress not saved: " + res.error)
	return res.error


## Does a Suwayomi answer at this base URL? Returns "name version" or "".
func probe(url: String, timeout: float = 1.5) -> String:
	var res := await graphql(ABOUT_QUERY, {}, timeout, Settings.normalize_url(url))
	if not res.error.is_empty():
		return ""
	var about: Variant = res.data.get("aboutServer")
	if typeof(about) != TYPE_DICTIONARY:
		return ""
	return ("%s %s" % [str(about.get("name", "Suwayomi")), str(about.get("version", ""))]).strip_edges()


## Look for Suwayomi on port 4567 across this device's local network(s).
## Calls progress(done, total) as it goes. Returns the base URLs found.
func scan_network(progress: Callable = Callable(), port: int = 4567) -> Array:
	var hosts: Array = []
	if OS.has_feature("pc"):
		hosts.append("127.0.0.1")
	for prefix in local_subnet_prefixes():
		for i in range(1, 255):
			hosts.append("%s%d" % [prefix, i])
	var found: Array = []
	var state := {"pending": 0}
	var batch := 64
	var idx := 0
	while idx < hosts.size() and found.is_empty():
		var end_idx: int = min(idx + batch, hosts.size())
		for h in hosts.slice(idx, end_idx):
			state.pending += 1
			_probe_into("http://%s:%d" % [h, port], found, state)
		while state.pending > 0:
			await get_tree().process_frame
		idx = end_idx
		if progress.is_valid():
			progress.call(idx, hosts.size())
	return found


func _probe_into(url: String, found: Array, state: Dictionary) -> void:
	# Probes bypass the request limit: they are tiny and mostly time out.
	var req := HTTPRequest.new()
	req.timeout = 1.5
	add_child(req)
	var body := JSON.stringify({"query": ABOUT_QUERY})
	if req.request(url + "/api/graphql", PackedStringArray(["Content-Type: application/json"]), HTTPClient.METHOD_POST, body) == OK:
		var res: Array = await req.request_completed
		if res[0] == HTTPRequest.RESULT_SUCCESS and (res[3] as PackedByteArray).get_string_from_utf8().contains("aboutServer"):
			found.append(url)
	req.queue_free()
	state.pending -= 1


static func local_subnet_prefixes() -> Array:
	var out: Array = []
	for addr in IP.get_local_addresses():
		var parts := str(addr).split(".")
		if parts.size() != 4:
			continue
		var a := int(parts[0])
		var b := int(parts[1])
		var private := a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31)
		if not private:
			continue
		var prefix := "%s.%s.%s." % [parts[0], parts[1], parts[2]]
		if not out.has(prefix):
			out.append(prefix)
	return out


## Chapter-number order when every chapter has one, else the source's order.
static func order_chapters(chapters: Array) -> Array:
	var numbered := not chapters.is_empty()
	for c in chapters:
		if float(c.number) < 0.0:
			numbered = false
			break
	var sorted := chapters.duplicate()
	if numbered:
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.number == b.number:
				return a.order < b.order
			return a.number < b.number)
	else:
		sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.order < b.order)
	return sorted


## Where to open a series: first unread chapter, resuming its last page.
static func reading_start(chapters: Array) -> Dictionary:
	for i in chapters.size():
		var c: Dictionary = chapters[i]
		if not c.is_read:
			var page: int = c.last_page
			if page < 0 or (c.page_count > 0 and page >= c.page_count):
				page = 0
			return {"chapter": i, "page": page}
	return {"chapter": 0, "page": 0}


static func nodes(data: Variant, key: String) -> Array:
	if typeof(data) != TYPE_DICTIONARY:
		return []
	var list: Variant = data.get(key)
	if typeof(list) == TYPE_DICTIONARY and typeof(list.get("nodes")) == TYPE_ARRAY:
		return list.nodes
	return []


static func str_or_empty(v: Variant) -> String:
	return "" if typeof(v) == TYPE_NIL else str(v)


static func int_or(v: Variant, fallback: int) -> int:
	return fallback if typeof(v) == TYPE_NIL else int(v)
