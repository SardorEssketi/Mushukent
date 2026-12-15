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
  hrefs: [play, '/feed', '/map', '/privacy'],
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
