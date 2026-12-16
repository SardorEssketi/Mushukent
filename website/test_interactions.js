const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function element() {
  const listeners = {};
  const attributes = { 'aria-expanded': 'false' };
  return {
    dataset: { openLabel: 'Open menu', closeLabel: 'Close menu' },
    hidden: true,
    listeners,
    addEventListener(name, fn) { listeners[name] = fn; },
    getAttribute(name) { return attributes[name]; },
    setAttribute(name, value) { attributes[name] = value; },
    focus() { this.focused = true; },
  };
}

const toggle = element();
const menu = element();
const mobile = element();
const header = element();
const headerClasses = new Set();
header.offsetHeight = 80;
header.classList = {
  add(name) { headerClasses.add(name); },
  remove(name) { headerClasses.delete(name); },
  toggle(name, force) { if (force) headerClasses.add(name); else headerClasses.delete(name); },
};
header.contains = (node) => node !== undefined && node === header.focusedChild;
const windowListeners = {};
const fakeWindow = { scrollY: 0, addEventListener(name, fn) { windowListeners[name] = fn; } };
const documentListeners = {};
const values = {};
const context = {
  document: {
    documentElement: { dataset: { theme: 'auto' } },
    querySelector(selector) { return { '.theme-toggle': toggle, '.site-header': header }[selector] || menu; },
    getElementById() { return mobile; },
    addEventListener(name, fn) { documentListeners[name] = fn; },
  },
  localStorage: {
    getItem(key) { return values[key] || null; },
    setItem(key, value) { values[key] = value; },
  },
  matchMedia() { return { matches: false }; },
  window: fakeWindow,
  requestAnimationFrame(fn) { fn(); },
};
vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'src/site.js'), 'utf8'), context);
toggle.listeners.click();
assert.equal(context.document.documentElement.dataset.theme, 'dark');
assert.equal(toggle.getAttribute('aria-pressed'), 'true');
assert.equal(values['mushukistan-site-theme'], 'dark');
toggle.listeners.click();
assert.equal(context.document.documentElement.dataset.theme, 'light');
assert.equal(toggle.getAttribute('aria-pressed'), 'false');
menu.listeners.click();
assert.equal(menu.getAttribute('aria-expanded'), 'true');
assert.equal(menu.getAttribute('aria-label'), 'Close menu');
assert.equal(mobile.hidden, false);
documentListeners.keydown({ key: 'Escape' });
assert.equal(menu.getAttribute('aria-expanded'), 'false');
assert.equal(menu.getAttribute('aria-label'), 'Open menu');
assert.equal(mobile.hidden, true);
assert.equal(menu.focused, true);
console.log('Theme and mobile menu interactions passed.');

function scrollTo(y) { fakeWindow.scrollY = y; windowListeners.scroll(); }
const hidden = () => headerClasses.has('is-hidden');
assert.equal(headerClasses.has('is-scrolled'), false, 'no hairline at the top of the page');
scrollTo(60);
assert.equal(hidden(), false, 'bar stays while it is still in view');
assert.equal(headerClasses.has('is-scrolled'), true, 'hairline appears once the page has scrolled');
scrollTo(4);
assert.equal(headerClasses.has('is-scrolled'), false, 'hairline goes away back at the top');
scrollTo(60);
scrollTo(400);
assert.equal(hidden(), true, 'bar hides while scrolling down');
scrollTo(395);
assert.equal(hidden(), true, 'a tiny scroll up is ignored');
scrollTo(380);
assert.equal(hidden(), false, 'bar returns on a short scroll up');
scrollTo(700);
assert.equal(hidden(), true);
mobile.hidden = false;
scrollTo(900);
assert.equal(hidden(), false, 'bar stays while the mobile menu is open');
mobile.hidden = true;
scrollTo(1200);
assert.equal(hidden(), true);
header.listeners.focusin();
assert.equal(hidden(), false, 'keyboard focus brings the bar back');
console.log('Header hide-on-scroll passed.');

const beacons = [];
const beaconValues = {};
const beaconContext = {
  ...context,
  localStorage: {
    getItem(key) { return beaconValues[key] || null; },
    setItem(key, value) { beaconValues[key] = value; },
  },
  location: { hostname: 'mushukistan.uz', href: 'https://mushukistan.uz/uz/', pathname: '/uz/' },
  navigator: { doNotTrack: null, userAgent: 'TestAgent/1.0', language: 'uz' },
  screen: { width: 390, height: 844 },
  Intl,
  URL,
  URLSearchParams,
  fetch(url, options) { beacons.push({ url, body: JSON.parse(options.body) }); return Promise.resolve(); },
};
beaconContext.document = { ...context.document, referrer: '' };
vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'src/site.js'), 'utf8'), beaconContext);
assert.equal(beacons.length, 1);
assert.equal(beacons[0].body.distinct_id, '$posthog_cookieless');
assert.equal(beacons[0].body.properties.$cookieless_mode, true);
assert.equal(beacons[0].body.properties.$raw_user_agent, 'TestAgent/1.0');
assert.equal(beacons[0].body.properties.$pathname, '/uz/');
assert.equal(beacons[0].body.properties.$current_url, 'https://mushukistan.uz/uz/');
assert.equal(beacons[0].body.properties.utm_source, undefined);
assert.deepEqual(beaconValues, {}, 'beacon must not write browser storage');
console.log('Cookieless page-view beacon passed.');

// Attribution: only our slugs are kept, everything else in the query string is dropped, and
// the source is carried on to Google Play (install referrer) and to the web app.
function runBeacon({ hostname = 'mushukistan.uz', search = '', referrer = '', hrefs = [] }) {
  const sent = [];
  const links = hrefs.map((href) => {
    const attributes = { href };
    return { getAttribute: (name) => attributes[name], setAttribute: (name, value) => { attributes[name] = value; } };
  });
  const run = {
    ...beaconContext,
    location: { hostname, search, pathname: '/', href: `https://${hostname}/${search}` },
    fetch(url, options) { sent.push(JSON.parse(options.body)); return Promise.resolve(); },
  };
  run.document = { ...context.document, referrer, querySelectorAll: () => links };
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'src/site.js'), 'utf8'), run);
  return { sent, links: links.map((link) => link.getAttribute('href')) };
}

const play = 'https://play.google.com/store/apps/details?id=uz.mushukistan.app';
const expo = runBeacon({
  search: '?src=expo&fbclid=IwAR0abc&email=a%40b.uz&utm_campaign=autumn-2026',
  referrer: 'https://l.facebook.com/l.php?u=https%3A%2F%2Fmushukistan.uz%2F&h=private',
  hrefs: [play, '/feed', '/map', '/forum', '/privacy'],
});
assert.equal(expo.sent.length, 1);
const props = expo.sent[0].properties;
assert.equal(props.utm_source, 'expo');
assert.equal(props.utm_campaign, 'autumn-2026');
assert.equal(props.$current_url, 'https://mushukistan.uz/');
assert.equal(props.$referrer, 'https://l.facebook.com/');
assert.equal(props.$referring_domain, 'l.facebook.com');
const body = JSON.stringify(expo.sent[0]);
for (const secret of ['fbclid', 'IwAR0abc', 'a%40b', 'a@b', 'private']) {
  assert.ok(!body.includes(secret), `beacon must not carry ${secret}`);
}
assert.deepEqual(expo.links, [
  `${play}&referrer=utm_source%3Dexpo%26utm_campaign%3Dautumn-2026`,
  '/feed?src=expo',
  '/map?src=expo',
  '/forum?src=expo',
  '/privacy',
]);

const utm = runBeacon({ search: '?utm_source=flyer&utm_medium=qr' });
assert.equal(utm.sent[0].properties.utm_source, 'flyer');
assert.equal(utm.sent[0].properties.utm_medium, 'qr');

const freeText = runBeacon({ search: '?src=Expo%20Hall%20%2B998901234567', hrefs: [play] });
assert.equal(freeText.sent[0].properties.utm_source, undefined);
assert.deepEqual(freeText.links, [play], 'an invalid source leaves links unchanged');

assert.equal(runBeacon({ hostname: 'copy-of-the-site.example' }).sent.length, 0, 'copies elsewhere send nothing');
assert.equal(runBeacon({ hostname: 'www.mushukistan.uz' }).sent.length, 1);
console.log('Landing attribution and host check passed.');

// Live posts: the statuses section swaps its demo posts for the newest real ones, read from the
// same-origin public API. A small fake DOM with only what site.js touches.
function textNode(value) { return { nodeType: 3, nodeValue: value }; }
function node(tag, attributes = {}, childNodes = []) {
  const classes = new Set();
  const item = {
    tag, nodeType: 1, attributes: { ...attributes }, childNodes,
    classList: { add(name) { classes.add(name); }, contains(name) { return classes.has(name); } },
    getAttribute(name) { return name in this.attributes ? this.attributes[name] : null; },
    setAttribute(name, value) { this.attributes[name] = String(value); },
    removeAttribute(name) { delete this.attributes[name]; },
    appendChild(child) { this.childNodes.push(child); },
    removeChild(child) { this.childNodes = this.childNodes.filter((c) => c !== child); },
    get textContent() { return this.childNodes.map((c) => (c.nodeType === 3 ? c.nodeValue : c.textContent)).join(''); },
    set textContent(value) { this.childNodes = [textNode(String(value))]; },
    set innerHTML(_) { throw new Error('innerHTML must never be used for API data'); },
  };
  return item;
}
function statusTile(kind) {
  const source = node('source', { type: 'image/webp', srcset: `/landing-assets/${kind}-400.webp 400w` });
  const image = node('img', { src: `/landing-assets/${kind}-600.jpg`, srcset: `/landing-assets/${kind}-400.jpg 400w`, sizes: '620px', alt: 'Demo cat; demo data' });
  const picture = node('picture', {}, [source, image]);
  image.parentNode = picture;
  picture.querySelectorAll = () => picture.childNodes.filter((c) => c.tag === 'source');
  const title = node('h3', {}, [textNode('Рыжик')]);
  const text = node('p', {}, [textNode('Очень ласковый.')]);
  const place = node('b', {}, [node('svg'), textNode('Чиланзар')]);
  const link = node('a', { href: kind === 'lost' ? '/map' : '/feed' }, [node('svg'), textNode('Смотреть')]);
  const card = node('div', { class: `post post-${kind}` });
  const parts = { '.post': card, '.photo img': image, '.post-body h3': title, '.post-body > p': text,
                  '.post-seen b': kind === 'lost' ? place : null, '.post-body a': link };
  const tile = node('li');
  tile.querySelector = (selector) => parts[selector] || null;
  const snapshot = () => JSON.stringify([picture.childNodes.map((c) => c.attributes), title.textContent, text.textContent,
                                         place.textContent, link.attributes, link.textContent]);
  return { tile, image, picture, title, text, place, link, card, snapshot };
}

const DISTRICTS = { attribution: 'test', districts: [
  { ru: 'Тестовый район', uz: 'Test tumani', en: 'Test district', rings: [[41.2, 69.1, 41.2, 69.4, 41.4, 69.4, 41.4, 69.1]] },
] };
const ids = { lost: '5f7eac93-16c3-4b69-afdf-0a8237543d38', help: '987dd45e-9822-42ce-b0ff-298103c87ad6', home: '0fdbbf98-56c9-493d-b779-9c2d85fa8e24' };
const author = { id: 'cbeb2f0c-927b-4fda-8575-bb59f4855501', name: 'Бобур' };
function ok(items) { return { success: true, data: { items, limit: 10 } }; }
const goodResponses = () => ({
  '/landing-assets/districts.test.json': DISTRICTS,
  '/api/v1/lost-pets?limit=10': ok([
    // Skipped: resolved, outside every district, no photo, an id that is not a UUID.
    { item_type: 'lost_pet', id: '11111111-1111-1111-1111-111111111111', pet_name: 'Found', is_resolved: true,
      photo_url: '/media/a.jpg', last_seen_location: { latitude: 41.3, longitude: 69.25 } },
    { item_type: 'lost_pet', id: '22222222-2222-2222-2222-222222222222', pet_name: 'Far away',
      photo_url: '/media/b.jpg', last_seen_location: { latitude: 40.1, longitude: 65.0 } },
    { item_type: 'lost_pet', id: '33333333-3333-3333-3333-333333333333', pet_name: 'No photo', photo_url: '',
      last_seen_location: { latitude: 41.3, longitude: 69.25 } },
    { item_type: 'lost_pet', id: '../../profile', pet_name: 'Bad id', photo_url: '/media/c.jpg',
      last_seen_location: { latitude: 41.3, longitude: 69.25 } },
    { item_type: 'lost_pet', id: '77777777-7777-7777-7777-777777777777', pet_name: 'Contact in text',
      photo_url: '/media/d.jpg', additional_info: 'Звоните +998 90 123-45-67 или @owner_tg',
      last_seen_location: { latitude: 41.3, longitude: 69.25 } },
    { item_type: 'lost_pet', id: ids.lost, author, pet_name: 'Барсик', owner_phone_number: '+998901234567',
      owner_telegram_username: 'owner_tg', contact_available: true,
      photo_url: '/media/lost/original.jpg', thumb_url: '/media/lost/thumb.jpg', photo_urls: ['/media/lost/original.jpg'],
      last_seen_location: { latitude: 41.32, longitude: 69.25 },
      additional_info: 'Серый,   пушистый, боится громких звуков. '.repeat(6), is_resolved: false },
  ]),
  '/api/v1/feed?filter=needs_help&limit=10': ok([
    { item_type: 'observation', kind: 'needs_help', id: ids.help, author, cat: { id: ids.lost, name: null },
      photo_url: 'https://media.example.test/posts/original.jpg', thumb_url: 'https://media.example.test/posts/thumb.jpg',
      description: 'Хромает на переднюю лапу, нужен ветеринар.', location: { latitude: 41.305, longitude: 69.283 } },
  ]),
  '/api/v1/adoption-posts?limit=10': ok([
    { item_type: 'adoption', id: ids.home, author, pet_name: 'Персик', photo_url: '/media/home/original.jpg',
      thumb_url: null, additional_info: 'Котёнок, 3 месяца.', is_resolved: false },
  ]),
});

async function runLive({ responses = goodResponses(), lang = 'ru', search = '', failImages = [], observer = null } = {}) {
  const tiles = { lost: statusTile('lost'), help: statusTile('help'), home: statusTile('home') };
  const grid = node('ul', { class: 'status-grid', 'data-live-open': 'Открыть пост', 'data-live-unnamed': 'Кошка без имени',
                            'data-live-districts': '/landing-assets/districts.test.json' });
  grid.querySelector = (selector) => ({ '.status-lost': tiles.lost.tile, '.status-help': tiles.help.tile,
                                        '.status-home': tiles.home.tile })[selector] || null;
  const requests = [];
  const images = [];
  class FakeImage {
    set src(value) {
      images.push({ src: value, srcset: this.srcset, sizes: this.sizes });
      setTimeout(() => (failImages.includes(value) ? this.onerror(new Error('404')) : this.onload()), 0);
    }
  }
  const context = {
    document: {
      documentElement: { dataset: { theme: 'auto' }, lang },
      querySelector(selector) { return selector === '.status-grid' ? grid : null; },
      querySelectorAll() { return []; },
      getElementById() { return null; },
      createTextNode: textNode,
      referrer: '',
    },
    localStorage: { getItem() { return null; }, setItem() {} },
    matchMedia() { return { matches: false }; },
    location: { hostname: '127.0.0.1', origin: 'http://127.0.0.1:18480', href: `http://127.0.0.1:18480/${search}`, pathname: '/', search },
    navigator: { doNotTrack: null },
    URL, URLSearchParams, AbortController, Image: FakeImage, clearTimeout,
    // The 3 s budget runs a hundred times faster here.
    setTimeout(fn, ms) { return setTimeout(fn, ms / 100); },
    fetch(url, options) {
      requests.push({ url, options });
      const answer = responses[url];
      if (answer === 'reject') return Promise.reject(new TypeError('Failed to fetch'));
      if (answer === 'hang') return new Promise(() => {});
      if (typeof answer === 'number') return Promise.resolve({ ok: false, status: answer, json: async () => ({}) });
      if (answer === undefined) return Promise.resolve({ ok: false, status: 404, json: async () => ({}) });
      return Promise.resolve({ ok: true, status: 200, json: async () => JSON.parse(JSON.stringify(answer)) });
    },
  };
  if (observer) context.IntersectionObserver = observer;
  const before = Object.fromEntries(Object.entries(tiles).map(([kind, t]) => [kind, t.snapshot()]));
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'src/site.js'), 'utf8'), context);
  const settle = () => new Promise((resolve) => setTimeout(resolve, 80));
  await settle();
  return { tiles, before, requests, images, settle };
}

function assertDemo(run, kind, message) {
  assert.equal(run.tiles[kind].snapshot(), run.before[kind], message || `${kind} keeps its demo post`);
  assert.equal(run.tiles[kind].card.classList.contains('is-live'), false);
}

(async () => {
  // Success: the newest suitable post of each kind, in the same elements.
  const good = await runLive();
  const { lost, help, home } = good.tiles;
  assert.deepEqual(good.requests.map((r) => r.url).sort(), [
    '/api/v1/adoption-posts?limit=10', '/api/v1/feed?filter=needs_help&limit=10',
    '/api/v1/lost-pets?limit=10', '/landing-assets/districts.test.json']);
  for (const { options } of good.requests) {
    assert.equal(options.credentials, 'omit', 'anonymous: no cookies');
    assert.equal(options.method, undefined, 'GET only');
  }
  assert.equal(lost.title.textContent, 'Барсик');
  assert.equal(lost.place.textContent, 'Тестовый район');
  assert.equal(lost.place.childNodes[0].tag, 'svg', 'the place icon stays');
  assert.equal(lost.link.getAttribute('href'), `/lost-pets/${ids.lost}`);
  assert.equal(lost.link.textContent, 'Открыть пост');
  assert.equal(lost.link.childNodes[0].tag, 'svg', 'the button icon stays');
  assert.ok(lost.text.textContent.endsWith('…'), 'long text is shortened');
  assert.ok(Array.from(lost.text.textContent).length <= 100);
  assert.ok(!lost.text.textContent.includes('  '), 'whitespace is collapsed');
  assert.equal(lost.picture.childNodes.filter((c) => c.tag === 'source').length, 0, 'the demo WebP source is gone');
  assert.equal(lost.image.getAttribute('src'), 'http://127.0.0.1:18480/media/lost/original.jpg');
  assert.equal(lost.image.getAttribute('srcset'),
               'http://127.0.0.1:18480/media/lost/thumb.jpg 480w, http://127.0.0.1:18480/media/lost/original.jpg 1920w');
  assert.equal(lost.image.getAttribute('sizes'), '620px', 'reserved size unchanged');
  assert.equal(lost.image.getAttribute('alt'), 'Барсик');
  assert.equal(lost.card.classList.contains('is-live'), true);
  assert.equal(help.title.textContent, 'Кошка без имени', 'a nameless cat gets the app wording');
  assert.equal(help.text.textContent, 'Хромает на переднюю лапу, нужен ветеринар.');
  assert.equal(help.image.getAttribute('src'), 'https://media.example.test/posts/thumb.jpg', 'small card: the thumbnail');
  assert.equal(help.image.getAttribute('srcset'), null);
  assert.equal(help.link.getAttribute('href'), `/posts/${ids.help}`);
  assert.equal(help.place.textContent, 'Чиланзар', 'help tile has no place line to change');
  assert.equal(home.title.textContent, 'Персик');
  assert.equal(home.image.getAttribute('src'), 'http://127.0.0.1:18480/media/home/original.jpg', 'no thumbnail: the photo');
  assert.equal(home.link.getAttribute('href'), `/adoption-posts/${ids.home}`);
  // Never the author, contacts or coordinates.
  const shown = Object.values(good.tiles).map((t) => t.snapshot() + t.image.getAttribute('alt')).join(' ');
  for (const secret of ['Бобур', '+998', 'owner_tg', '41.32', '69.25', '41.305', author.id]) {
    assert.ok(!shown.includes(secret), `live cards must not show ${secret}`);
  }
  // The photo is loaded before the card changes, with the same size hint as the card.
  assert.deepEqual(good.images.find((i) => i.src.endsWith('/media/lost/original.jpg')).sizes, '620px');
  console.log('Live posts: success passed.');

  // Failure, HTTP error, timeout and empty answers keep every demo post untouched.
  const failing = (answer) => Object.fromEntries(Object.keys(goodResponses()).map((url) => [url, answer]));
  for (const [label, responses] of [['network failure', failing('reject')], ['HTTP 500', failing(500)],
                                    ['timeout', failing('hang')], ['no API at all', {}],
                                    ['empty lists', { ...failing(ok([])), '/landing-assets/districts.test.json': DISTRICTS }],
                                    ['unexpected shape', failing({ success: false, error: { code: 'X' } })]]) {
    const run = await runLive({ responses });
    for (const kind of ['lost', 'help', 'home']) assertDemo(run, kind, `${label}: ${kind} keeps its demo post`);
  }
  // One kind failing does not stop the others; a lost pet without district data stays demo.
  const partial = await runLive({ responses: { ...goodResponses(), '/landing-assets/districts.test.json': 'reject',
                                               '/api/v1/adoption-posts?limit=10': 500 } });
  assertDemo(partial, 'lost', 'no district data: the lost post stays demo');
  assertDemo(partial, 'home');
  assert.equal(partial.tiles.help.card.classList.contains('is-live'), true);
  // A photo that does not load keeps the demo post.
  const broken = await runLive({ failImages: ['http://127.0.0.1:18480/media/home/original.jpg'] });
  assertDemo(broken, 'home', 'a broken photo keeps the demo post');
  assert.equal(broken.tiles.lost.card.classList.contains('is-live'), true);
  console.log('Live posts: failure, timeout and empty answers passed.');

  // Malicious text stays text; unsafe photo URLs and ids are never used.
  const evil = '<img src=x onerror="alert(1)"><script>alert(2)</script>';
  const responses = goodResponses();
  responses['/api/v1/adoption-posts?limit=10'] = ok([
    { item_type: 'adoption', id: '44444444-4444-4444-4444-444444444444', pet_name: 'JS', photo_url: 'javascript:alert(1)' },
    { item_type: 'adoption', id: '55555555-5555-5555-5555-555555555555', pet_name: 'Data', photo_url: 'data:image/svg+xml,<svg onload=alert(1)>' },
    { item_type: 'adoption', id: '66666666-6666-6666-6666-666666666666', pet_name: 'Plain', photo_url: 'http://insecure.example/a.jpg' },
    { item_type: 'adoption', id: '88888888-8888-8888-8888-888888888888', pet_name: 'Link', photo_url: '/media/e.jpg',
      additional_info: 'Пишите в t.me/someone' },
    { item_type: 'adoption', id: ids.home, pet_name: evil, photo_url: '/media/home/original.jpg', additional_info: evil },
  ]);
  const hostile = await runLive({ responses });
  for (const element of [hostile.tiles.home.title, hostile.tiles.home.text]) {
    assert.equal(element.childNodes.length, 1);
    assert.equal(element.childNodes[0].nodeType, 3, 'text node, not markup');
  }
  assert.equal(hostile.tiles.home.title.textContent, Array.from(evil).slice(0, 39).join('').replace(/[\s.,;:!?…-]+$/, '') + '…');
  assert.ok(hostile.tiles.home.text.textContent.startsWith('<img src=x onerror="alert(1)">'));
  assert.equal(hostile.tiles.home.link.getAttribute('href'), `/adoption-posts/${ids.home}`);
  assert.ok(!hostile.images.some((i) => /^(javascript|data):|insecure\.example/.test(i.src)), 'unsafe photo URLs are skipped');
  const script = fs.readFileSync(path.join(__dirname, 'src/site.js'), 'utf8');
  for (const sink of ['innerHTML', 'outerHTML', 'insertAdjacentHTML', 'document.write', 'eval(']) {
    assert.ok(!script.includes(sink), `site.js must not use ${sink}`);
  }
  console.log('Live posts: hostile text and URLs passed.');

  // Language, campaign source and waiting until the section is near the screen.
  const uz = await runLive({ lang: 'uz', search: '?src=expo' });
  assert.equal(uz.tiles.lost.place.textContent, 'Test tumani');
  assert.equal(uz.tiles.lost.link.getAttribute('href'), `/lost-pets/${ids.lost}?src=expo`);
  let watched = null;
  class FakeObserver {
    constructor(callback, options) { this.callback = callback; this.options = options; watched = this; }
    observe(target) { this.target = target; }
    disconnect() { this.disconnected = true; }
  }
  const deferred = await runLive({ observer: FakeObserver });
  assert.equal(deferred.requests.length, 0, 'nothing is fetched before the section comes near');
  assert.equal(watched.options.rootMargin, '800px 0px');
  watched.callback([{ isIntersecting: true }]);
  await deferred.settle();
  assert.equal(watched.disconnected, true);
  assert.equal(deferred.requests.length, 4);
  assert.equal(deferred.tiles.lost.card.classList.contains('is-live'), true);
  console.log('Live posts: language, attribution and deferred start passed.');
})().catch((error) => { console.error(error); process.exit(1); });
