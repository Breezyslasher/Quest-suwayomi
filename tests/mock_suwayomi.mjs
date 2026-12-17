// Stand-in Suwayomi for tests and local runs: same GraphQL shapes and image
// routes the app uses, with generated cover and page images.
//   node tests/mock_suwayomi.mjs [port]
import http from 'node:http';
import zlib from 'node:zlib';

const port = Number(process.argv[2] || 4567);
// Sign-in like Suwayomi's auth modes: none, basic, jwt (UI login) or simple
// (simple login: a session cookie from /login.html). User reader / s3cret.
const authMode = process.argv[3] || 'none';
const USER = 'reader'; const PASS = 's3cret';
const tokens = new Set(); const sessions = new Set(); let issued = 0;
// What a real server sends back: the exception with its whole stack trace.
const unauthorized = 'suwayomi.tachidesk.server.user.UnauthorizedException: Unauthorized\n\tat suwayomi.tachidesk.graphql.server.TachideskDataLoaderRegistryFactory.check(Unknown Source)\n\tat graphql.GraphQL.parseValidateAndExecute(GraphQL.java:242)\n\tat graphql.GraphQL.lambda$executeAsync$1(GraphQL.java:220)\n\tat java.base/java.util.concurrent.CompletableFuture.uniComposeStage(Unknown Source)';
function cookies(req) { return Object.fromEntries((req.headers.cookie || '').split(';').map((c) => c.trim().split('=')).filter((p) => p.length === 2)); }
function signedIn(req) {
  const auth = req.headers.authorization || '';
  if (authMode === 'basic') return auth === 'Basic ' + Buffer.from(`${USER}:${PASS}`).toString('base64');
  if (authMode === 'jwt') return tokens.has(auth.replace(/^Bearer /, '')) || tokens.has(cookies(req)['suwayomi-server-token']);
  if (authMode === 'simple') return sessions.has(cookies(req).JSESSIONID);
  return true;
}
function png(w, h, draw) {
  const crcT = []; for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; crcT[n] = c >>> 0; }
  const crc = (b) => { let c = 0xffffffff; for (const x of b) c = crcT[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (t, d) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const td = Buffer.concat([Buffer.from(t), d]); const c = Buffer.alloc(4); c.writeUInt32BE(crc(td)); return Buffer.concat([l, td, c]); };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4); ihdr[8] = 8; ihdr[9] = 2;
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) { raw[y * (w * 3 + 1)] = 0; for (let x = 0; x < w; x++) { const [r, g, b] = draw(x, y); const o = y * (w * 3 + 1) + 1 + x * 3; raw[o] = r; raw[o + 1] = g; raw[o + 2] = b; } }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
const palette = [[180, 40, 60], [40, 90, 200], [230, 200, 60], [30, 140, 90], [120, 60, 160], [220, 120, 40], [20, 20, 30], [240, 235, 225]];
const titles = ['Moonlit Harbor', 'Paper Lanterns', 'Iron Orchard', 'The Quiet Summit', 'Starfall Academy', 'Kitsune Delivery Service', 'Midnight Bakery', 'Salt and Thunder', 'A Very Long Title That Will Not Fit On The Spine Of Any Reasonable Book', 'Echo', 'Northern Lights Detective Agency', 'Garden of Gears'];
// MOCK_COUNT=400 makes a big library, a third with Japanese titles.
const count = Number(process.env.MOCK_COUNT || titles.length);
const jp = ['葬送のフリーレン', 'チェンソーマン', '呪術廻戦', '進撃の巨人', 'ワンピース', '鬼滅の刃', '僕のヒーローアカデミア', '薬屋のひとりごと', 'ダンジョン飯', '推しの子'];
const allTitles = Array.from({ length: count }, (_, i) => i < titles.length ? titles[i] : (i % 3 === 0 ? `${jp[i % jp.length]} ${i}` : `${titles[i % titles.length]} ${i}`));
const mangas = allTitles.map((title, i) => ({
  id: i + 1, title, thumbnailUrl: `/api/v1/manga/${i + 1}/thumbnail`,
  description: `${title} is a test series number ${i + 1}. A wandering hero, an unlikely friend, and a town with a secret.`,
  author: `Author ${i + 1}`, artist: null, genre: ['Action', 'Drama', 'Fantasy'].slice(0, (i % 3) + 1), status: 'ONGOING',
  unreadCount: i % 4, chapters: { totalCount: 3 + i * 4 }, categories: { nodes: i % 3 === 0 ? [] : [{ id: (i % 3) }] },
  trackRecords: { nodes: i === 0 ? [{ trackerId: 2, remoteId: 118586, title: 'Sousou no Frieren' }, { trackerId: 7, remoteId: 66789011, title: 'Frieren' }] : [] }, firstUnreadChapter: i === 0 ? { chapterNumber: 61 } : null, source: { name: i === 1 ? 'MangaDex' : 'Mock' }, url: i === 1 ? '/manga/b0b721ff-c388-4486-aa0f-c2b0bb321512' : `/m/${i}`,
}));
// Bookstores: each source sells its own made-up series (ids from 1000 up);
// series 1 is on sale at Mock Books too, so it shows as already owned.
const sources = [
  { id: '1001', name: 'mockbooks', displayName: 'Mock Books (EN)', lang: 'en', isNsfw: false, supportsLatest: true },
  { id: '2002', name: 'oldpaper', displayName: 'Old Paper (EN)', lang: 'en', isNsfw: false, supportsLatest: false },
  { id: '3003', name: 'afterdark', displayName: 'After Dark (EN)', lang: 'en', isNsfw: true, supportsLatest: true },
];
const words = ['Crimson', 'Silent', 'Clockwork', 'Velvet', 'Hollow', 'Golden', 'Paper', 'Winter', 'Lantern', 'Tide'];
const nouns = ['Knight', 'Garden', 'Archive', 'Fox', 'Station', 'Witch', 'Harbor', 'Engine', 'Sword', 'Café'];
const storeManga = new Map();
function storeBook(src, n) {
  const id = Number(src) + n;
  if (!storeManga.has(id)) {
    const title = `${words[n % 10]} ${nouns[Math.floor(n / 10) % 10]}`;
    storeManga.set(id, { id, title, thumbnailUrl: `/api/v1/manga/${id}/thumbnail`, inLibrary: false, initialized: false,
      description: '', author: null, artist: null, genre: [], status: 'UNKNOWN', url: `/s/${id}`, source: { name: src }, categories: { nodes: [] } });
  }
  return storeManga.get(id);
}
function storePage(src, type, page, query) {
  const per = 20;
  if (type === 'SEARCH') {
    // Searches the store's bestsellers by title.
    const q = String(query || '').toLowerCase();
    const hits = [];
    for (let n = 1; n <= 50; n++) if (storeBook(src, n).title.toLowerCase().includes(q)) hits.push(storeBook(src, n));
    const start = (page - 1) * per;
    return { hasNextPage: start + per < hits.length, mangas: hits.slice(start, start + per).map((m) => ({ ...m, inLibrary: m.inLibrary ?? true })) };
  }
  const total = type === 'LATEST' ? 12 : 50;
  const start = (page - 1) * per; const list = [];
  for (let n = start; n < Math.min(total, start + per); n++) list.push(n === 0 && src === '1001' && type === 'POPULAR' ? mangas[0] : storeBook(src, n + (type === 'LATEST' ? 100 : 1)));
  return { hasNextPage: start + per < total, mangas: list.map((m) => ({ ...m, inLibrary: m.inLibrary ?? true })) };
}
const anyManga = (id) => mangas.find((x) => x.id === id) || storeManga.get(id);
const chaptersFor = (mid) => [1, 2, 3].map((n) => ({ id: mid * 100 + n, name: `Chapter ${n}`, chapterNumber: n, sourceOrder: n, pageCount: 5, isRead: n === 1, lastPageRead: n === 2 ? 2 : 0 }));
export const calls = [];
http.createServer(async (req, res) => {
  const chunks = []; for await (const c of req) chunks.push(c);
  const body = Buffer.concat(chunks).toString();
  calls.push(`${req.method} ${req.url}`);
  if (process.env.MOCK_LOG) console.log(req.method, req.url, body.slice(0, 80));
  if (req.url === '/mock/expire') { tokens.clear(); sessions.clear(); res.writeHead(200); return res.end(); }
  if (req.url === '/login.html' && req.method === 'POST') {
    const f = new URLSearchParams(body);
    if (authMode === 'simple' && f.get('user') === USER && f.get('pass') === PASS) {
      const id = `s${++issued}`; sessions.add(id);
      res.writeHead(303, { location: '/', 'set-cookie': `JSESSIONID=${id}; Path=/; HttpOnly` }); return res.end();
    }
    res.writeHead(200, { 'content-type': 'text/html' }); return res.end('<html>login</html>');
  }
  if (authMode === 'basic' && !signedIn(req)) { res.writeHead(401, { 'www-authenticate': 'Basic realm="Suwayomi"' }); return res.end(); }
  if (req.url === '/api/graphql' && req.method === 'POST') {
    const q0 = JSON.parse(body);
    if (q0.query.includes('login(')) {
      const v0 = q0.variables || {};
      res.writeHead(200, { 'content-type': 'application/json' });
      if (authMode !== 'jwt') return res.end(JSON.stringify({ errors: [{ message: 'UI login is not enabled' }] }));
      if (v0.username !== USER || v0.password !== PASS) return res.end(JSON.stringify({ errors: [{ message: unauthorized }] }));
      const t = `t${++issued}`; tokens.add(t);
      return res.end(JSON.stringify({ data: { login: { accessToken: t, refreshToken: `r${issued}` } } }));
    }
    if (!q0.query.includes('aboutServer') && !signedIn(req)) {
      res.writeHead(200, { 'content-type': 'application/json' });
      return res.end(JSON.stringify({ data: null, errors: [{ message: unauthorized }] }));
    }
  } else if (!signedIn(req)) { res.writeHead(401); return res.end(); }
  if (req.url === '/api/graphql' && req.method === 'POST') {
    const q = JSON.parse(body); const v = q.variables || {}; let data;
    if (q.query.includes('aboutServer')) data = { aboutServer: { name: 'Suwayomi-Server', version: 'v2.0-mock' } };
    else if (q.query.includes('sources {')) data = { sources: { nodes: sources } };
    else if (q.query.includes('fetchSourceManga')) {
      const i = v.input || {};
      if (!sources.some((x) => x.id === String(i.source))) { res.writeHead(200); return res.end(JSON.stringify({ errors: [{ message: 'No source' }] })); }
      data = { fetchSourceManga: storePage(String(i.source), i.type, i.page || 1, i.query) };
    }
    else if (q.query.includes('fetchManga(')) {
      const m = anyManga(v.id);
      if (m && !m.description) { m.description = `${m.title}: a store sample. A quiet town, a strange visitor, and a promise kept for a hundred years.`; m.author = 'Store Author'; m.genre = ['Mystery', 'Slice of Life']; m.status = 'ONGOING'; m.initialized = true; }
      data = { fetchManga: { manga: m ? { ...m, inLibrary: m.inLibrary ?? true } : null } };
    }
    else if (q.query.includes('updateManga(')) {
      const m = anyManga(v.id);
      if (m && m.inLibrary === false) { m.inLibrary = true; m.unreadCount = 3; m.chapters = { totalCount: 3 }; m.trackRecords = { nodes: [] }; mangas.push(m); }
      data = { updateManga: { manga: { id: v.id, inLibrary: true } } };
    }
    else if (q.query.includes('fetchChapters(')) data = { fetchChapters: { chapters: chaptersFor(v.id).map((c) => ({ id: c.id })) } };
    else if (q.query.includes('inLibrary')) data = { categories: { nodes: [{ id: 0, name: 'Default', order: 0 }, { id: 1, name: 'Reading', order: 1 }, { id: 2, name: 'Favorites', order: 2 }, { id: 3, name: 'Empty', order: 3 }] }, mangas: { nodes: mangas } };
    else if (q.query.trim() === 'query { categories { nodes { id } } }') data = { categories: { nodes: [{ id: 0 }, { id: 1 }, { id: 2 }, { id: 3 }] } };
    else if (q.query.includes('chapters(')) data = { chapters: { nodes: chaptersFor(v.mangaId) } };
    else if (q.query.includes('fetchChapterPages')) { const ch = v.chapterId; data = { fetchChapterPages: { pages: [0, 1, 2, 3, 4].map((i) => `/api/v1/manga/${Math.floor(ch / 100)}/chapter/${ch % 100}/page/${i}`) } }; }
    else if (q.query.includes('updateMangaCategories')) {
      const m = anyManga(v.id);
      let ids = v.clear ? [] : m.categories.nodes.map((c) => c.id);
      ids = ids.filter((id) => !(v.remove || []).includes(id));
      for (const id of v.add || []) if (!ids.includes(id)) ids.push(id);
      m.categories.nodes = ids.map((id) => ({ id }));
      data = { updateMangaCategories: { manga: { id: m.id, categories: { nodes: m.categories.nodes } } } };
    }
    else if (q.query.includes('updateChapter')) data = { updateChapter: { chapter: { id: v.id } } };
    res.writeHead(200, { 'content-type': 'application/json' });
    return res.end(JSON.stringify(data ? { data } : { errors: [{ message: 'unknown query' }] }));
  }
  let m;
  if ((m = req.url.match(/^\/api\/v1\/manga\/(\d+)\/thumbnail$/))) {
    const i = +m[1]; const bg = palette[i % palette.length]; const fg = palette[(i + 3) % palette.length];
    res.writeHead(200, { 'content-type': 'image/png' });
    return res.end(png(200, 300, (x, y) => (y > 30 && y < 70 && x > 20 && x < 180 ? fg : (x > 180 ? bg.map((c) => c * 0.7) : bg))));
  }
  if ((m = req.url.match(/^\/api\/v1\/manga\/(\d+)\/chapter\/(\d+)\/page\/(\d+)$/))) {
    const p = +m[3]; const wide = p === 3;
    res.writeHead(200, { 'content-type': 'image/png' });
    return res.end(png(wide ? 800 : 400, 580, (x, y) => ((x + y) % 40 < 3 ? [30, 30, 30] : (y < 60 ? [40 + p * 40, 60, 160] : [245, 242, 235]))));
  }
  res.writeHead(404); res.end();
}).listen(port, '127.0.0.1', () => console.log(`mock suwayomi on ${port}`));
