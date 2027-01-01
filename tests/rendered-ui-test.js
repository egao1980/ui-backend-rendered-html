// The page half of js/rendered-ui.js under Node.js, with as much of a DOM as it uses.
// Run: node tests/rendered-ui-test.js   (the Rove suite does, when node is there)
'use strict';
const assert = require('node:assert/strict');
const path = require('node:path');
const renderedUi = require(process.env.RENDERED_UI || path.join(__dirname, '..', 'js', 'rendered-ui.js'));

// ---- a DOM ----

class Element {
  constructor(tag, document) {
    this.tagName = tag.toUpperCase(); this.ownerDocument = document;
    this.style = { setProperty(name, value) { this[name] = value; } };
    this.attributes = {}; this.children = []; this.parentNode = null; this.listeners = [];
    this.value = ''; this.selectionStart = 0; this.selectionEnd = 0; this.captured = null;
  }
  setAttribute(name, value) { this.attributes[name] = String(value); }
  getAttribute(name) { return this.attributes[name] ?? null; }
  hasAttribute(name) { return name in this.attributes; }
  removeAttribute(name) { delete this.attributes[name]; }
  get isConnected() { return this === this.ownerDocument.body || !!this.parentNode?.isConnected; }
  append(...nodes) { for (const node of nodes) this.appendChild(node); }
  appendChild(node) { node.remove(); node.parentNode = this; this.children.push(node); return node; }
  insertBefore(node) { return this.appendChild(node); }
  remove() {
    if (!this.parentNode) return;
    if (this.contains(this.ownerDocument.activeElement)) this.ownerDocument.move(this.ownerDocument.body);
    this.parentNode.children = this.parentNode.children.filter((n) => n !== this);
    this.parentNode = null;
  }
  removeChild(node) { node.remove(); return node; }
  contains(node) { for (let n = node; n; n = n.parentNode) if (n === this) return true; return false; }
  addEventListener(type, listener, options) {
    this.listeners.push({ type, listener, options, signal: options?.signal });
  }
  removeEventListener(type, listener) {
    this.listeners = this.listeners.filter((l) => l.type !== type || l.listener !== listener);
  }
  // FIELDS are the event's; it bubbles. -> whether its default is still to be done
  fire(type, fields = {}) {
    const event = {
      type, target: this, defaultPrevented: false, stopped: false, button: 0, detail: 0, pointerId: 1,
      pointerType: 'mouse', isPrimary: true, shiftKey: false, ctrlKey: false, altKey: false, metaKey: false,
      deltaMode: 0, deltaX: 0, deltaY: 0, clientX: 0, clientY: 0, repeat: false, isComposing: false,
      getModifierState: () => false, cancelable: true,
      preventDefault() { this.defaultPrevented = true; },
      stopPropagation() { this.stopped = true; }, ...fields,
    };
    for (let node = this; node && !event.stopped; node = node.parentNode) {
      event.currentTarget = node;
      for (const l of [...node.listeners]) {
        if (l.type === type && !l.signal?.aborted) {
          typeof l.listener === 'function' ? l.listener.call(node, event) : l.listener.handleEvent(event);
        }
      }
    }
    return !event.defaultPrevented;
  }
  focus() { this.ownerDocument.move(this); }
  blur() { if (this.ownerDocument.activeElement === this) this.ownerDocument.move(this.ownerDocument.body); }
  getBoundingClientRect() { return { left: 10, top: 20, x: 10, y: 20, width: 400, height: 300, right: 410, bottom: 320 }; }
  get clientWidth() { return 400; }
  get clientHeight() { return 300; }
  setPointerCapture(id) { this.captured = id; }
  releasePointerCapture() { this.captured = null; }
  hasPointerCapture(id) { return this.captured === id; }
  setSelectionRange(start, end) { this.selectionStart = start; this.selectionEnd = end; }
}

function makeDom({ platform = 'Win32', dark = false } = {}) {
  const document = {
    move(element) {
      const old = this.activeElement;
      if (old === element) return;
      this.activeElement = element;
      if (old && old !== this.body) {
        old.fire('blur', { relatedTarget: element === this.body ? null : element });
        old.fire('focusout', { relatedTarget: element === this.body ? null : element });
      }
      if (element !== this.body) {
        element.fire('focus', { relatedTarget: old === this.body ? null : old });
        element.fire('focusin', { relatedTarget: old === this.body ? null : old });
      }
    },
    createElement: (tag) => new Element(tag, document),
    hasFocus: () => true,
    listeners: [],
    addEventListener: Element.prototype.addEventListener,
    removeEventListener: Element.prototype.removeEventListener,
  };
  document.body = new Element('body', document);
  document.documentElement = document.body;
  document.activeElement = document.body;
  const window = {
    document, devicePixelRatio: 2, frames: [], observers: [], copied: [], media: [],
    navigator: { platform, userAgentData: undefined, userAgent: platform === 'MacIntel' ? 'Macintosh' : 'Windows',
      clipboard: { writeText: async (text) => { window.copied.push(text); } } },
    requestAnimationFrame(f) { this.frames.push(f); return this.frames.length; },
    cancelAnimationFrame() {},
    matchMedia(query) {
      const list = { matches: query.includes('dark') && dark, media: query, listeners: [],
        addEventListener: Element.prototype.addEventListener,
        removeEventListener: Element.prototype.removeEventListener };
      this.media.push(list); return list;
    },
    ResizeObserver: class {
      constructor(f) { this.f = f; window.observers.push(this); }
      observe(element) { this.element = element; }
      unobserve() { this.element = null; }
      disconnect() { this.element = null; }
    },
    AbortController, setTimeout, clearTimeout, listeners: [],
    addEventListener: Element.prototype.addEventListener,
    removeEventListener: Element.prototype.removeEventListener,
    getComputedStyle: () => ({}),
  };
  document.defaultView = window;
  return { window, document };
}

const tick = () => new Promise((done) => setImmediate(done));

// A page with a stage. CALLS are the calls of Lisp; each waits for answer() unless AUTO.
async function makePage({ auto = true, ...options } = {}) {
  const dom = makeDom(options);
  const { window, document } = dom;
  const stage = document.createElement('div');
  const canvas = document.createElement('canvas');
  const outside = document.createElement('button');
  stage.append(canvas); document.body.append(stage, outside);
  const calls = []; const waiting = []; const errors = []; const ends = [];
  const ui = renderedUi.attach({
    stage, canvas, name: 'main',
    call(operation, args) {
      calls.push({ operation, args });
      return new Promise((resolve, reject) => {
        if (auto) resolve(true); else waiting.push({ resolve, reject });
      });
    },
    onError: (error) => errors.push(error),
    onEnded: (error) => ends.push(error),
    ...options.attach,
  });
  await tick();
  return {
    ...dom, stage, canvas, outside, calls, errors, ends, ui,
    events: () => calls.filter((c) => c.operation === 'ui.input').flatMap((c) => c.args.events),
    async frame() { const due = window.frames.splice(0); for (const f of due) f(16); await tick(); },
    async answer() { waiting.shift().resolve(true); await tick(); },
    async fail() { waiting.shift().reject(new Error('no')); await tick(); },
    field: () => document.activeElement,
    async type(kind) { stage.focus(); ui.note({ canvas: 'main', input: kind, caret: [6400, 640, 64, 1280] }); await tick(); },
  };
}

const TEXT = { type: 'text', multiline: false };
const tests = [];
const test = (name, run) => tests.push({ name, run });
const at = (x, y, more = {}) => ({ clientX: x + 10, clientY: y + 20, ...more });
const types = (events) => events.map((e) => e.type);

// ---- what the page says of itself ----

test('opens once with its size, its pixels and its look', async () => {
  const page = await makePage({ dark: true, platform: 'MacIntel' });
  assert.equal(page.calls.length, 1);
  const { operation, args } = page.calls[0];
  assert.equal(operation, 'ui.open');
  assert.deepEqual(args, { canvas: 'main', width: 25600, height: 19200, pixelWidth: 800, pixelHeight: 600,
    ratio: 2048, appearance: 'dark', platform: 'apple', focused: false });
});

test('tells a new size, the last one only', async () => {
  const page = await makePage({ auto: false });
  const observer = page.window.observers.find((o) => o.element);
  const size = (width, height) => [{ target: observer.element, contentRect: { width, height },
    contentBoxSize: [{ inlineSize: width, blockSize: height }],
    devicePixelContentBoxSize: [{ inlineSize: width * 2, blockSize: height * 2 }] }];
  observer.f(size(500, 300), observer);
  observer.f(size(510.5, 300), observer);
  await page.frame(); await page.answer(); await page.frame();
  assert.deepEqual(page.events(), [{ type: 'resize', width: 32672, height: 19200, pixelWidth: 1021,
    pixelHeight: 600, ratio: 2048 }]);
});

// ---- the pointer ----

test('another ratio with the same size is told, and the next one too', async () => {
  const page = await makePage();
  const ratio = async (value) => {
    page.window.devicePixelRatio = value;
    const list = page.window.media.filter((m) => m.media.includes('resolution')).at(-1);
    for (const l of list.listeners) l.listener({ type: 'change' });
    await tick();
  };
  await ratio(1);
  await ratio(3);
  assert.deepEqual(page.events(), [
    { type: 'resize', width: 25600, height: 19200, pixelWidth: 400, pixelHeight: 300, ratio: 1024 },
    { type: 'resize', width: 25600, height: 19200, pixelWidth: 1200, pixelHeight: 900, ratio: 3072 }]);
});

test('moves are merged and wait for a frame; a press takes them along', async () => {
  const page = await makePage();
  page.canvas.fire('pointermove', at(1, 1));
  page.canvas.fire('pointermove', at(2, 1.5));
  await tick();
  assert.deepEqual(page.events(), []);
  await page.frame();
  assert.deepEqual(page.events(), [{ type: 'move', x: 128, y: 96, mods: [] }]);
  page.canvas.fire('pointermove', at(3, 3));
  page.canvas.fire('pointerdown', at(3, 3, { button: 0, detail: 2, shiftKey: true }));
  await tick();
  assert.deepEqual(page.events().slice(1).map((e) => [e.type, e.x]), [['move', 192], ['down', 192]]);
  assert.deepEqual(page.events().at(-1).mods, ['shift']);
});

test('a double click counts two, a third press elsewhere one', async () => {
  const page = await makePage();
  const press = (x, timeStamp) => {
    page.canvas.fire('pointerdown', at(x, 5, { timeStamp }));
    page.canvas.fire('pointerup', at(x, 5, { timeStamp: timeStamp + 20 }));
  };
  press(5, 1000); press(5, 1150); press(200, 1300); press(200, 5000);
  await tick();
  assert.deepEqual(page.events().filter((e) => e.type === 'down').map((e) => e.clicks), [1, 2, 1, 1]);
});

test('the pointer is captured while a button is down, a cancel clicks nothing', async () => {
  const page = await makePage();
  page.canvas.fire('pointerdown', at(5, 5));
  assert.ok(page.stage.captured !== null || page.canvas.captured !== null);
  page.canvas.fire('pointercancel', at(5, 5));
  await tick(); await page.frame();
  const events = page.events();
  assert.deepEqual(types(events).slice(-2), ['up', 'leave']);
  const up = events.at(-2);
  assert.ok(up.x < 0 || up.y < 0);
});

test('a finger leaves when it is lifted, a mouse does not', async () => {
  const page = await makePage();
  const touch = { pointerType: 'touch' };
  page.canvas.fire('pointerdown', at(5, 5, touch)); page.canvas.fire('pointerup', at(5, 5, touch));
  await tick(); await page.frame();
  assert.deepEqual(types(page.events()).filter((t) => t !== 'move').slice(-3), ['down', 'up', 'leave']);
  page.canvas.fire('pointerdown', at(5, 5)); page.canvas.fire('pointerup', at(5, 5));
  await tick(); await page.frame();
  assert.equal(types(page.events()).at(-1), 'up');
});

test('the wheel is in units, added up, and does not scroll the page', async () => {
  const page = await makePage();
  const listener = [...page.stage.listeners, ...page.canvas.listeners].find((l) => l.type === 'wheel');
  assert.equal(listener.options.passive, false);
  assert.equal(page.canvas.fire('wheel', at(5, 5, { deltaY: 10 })), false);
  page.canvas.fire('wheel', at(5, 5, { deltaY: 5, deltaX: 1 }));
  page.canvas.fire('wheel', at(5, 5, { deltaY: 1, deltaMode: 1 }));
  await page.frame();
  const [wheel, ...more] = page.events().filter((e) => e.type === 'wheel');
  assert.equal(more.length, 0);
  assert.equal(wheel.dx, 64);
  assert.ok(wheel.dy > 15 * 64 && Number.isInteger(wheel.dy));
  assert.equal(page.canvas.fire('wheel', at(5, 5, { deltaY: 10, ctrlKey: true })), true, 'zoom is the browser\'s');
});

test('the context menu is the program\'s', async () => {
  const page = await makePage();
  assert.equal(page.canvas.fire('contextmenu'), false);
});

// ---- one message at a time ----

test('one message is under way, the rest waits in order', async () => {
  const page = await makePage({ auto: false });
  await page.answer();
  page.stage.focus(); await tick(); await page.answer();
  const before = page.calls.length;
  page.stage.fire('keydown', { key: 'Enter' });
  page.canvas.fire('pointermove', at(1, 1)); page.canvas.fire('pointermove', at(2, 2));
  page.stage.fire('keydown', { key: 'Escape' });
  page.canvas.fire('pointermove', at(3, 3)); page.canvas.fire('pointermove', at(4, 4));
  await page.frame(); await tick();
  assert.equal(page.calls.length, before + 1);
  await page.answer(); await page.frame();
  assert.equal(page.calls.length, before + 2);
  assert.deepEqual(page.calls.at(-1).args.events.map((e) => e.key ?? e.x), [128, 'Escape', 256]);
});

test('a failed call is told and the next goes on', async () => {
  const page = await makePage({ auto: false });
  await page.answer();
  page.stage.fire('keydown', { key: 'Enter' }); await tick();
  await page.fail();
  assert.equal(page.errors.length, 1);
  page.stage.fire('keydown', { key: 'Escape' }); await tick();
  assert.equal(page.events().at(-1).key, 'Escape');
});

// ---- keys ----

test('keys are the program\'s, but the browser keeps its own', async () => {
  const page = await makePage();
  page.stage.focus(); await tick();
  const count = () => page.events().filter((e) => e.type === 'key').length;
  assert.equal(page.stage.fire('keydown', { key: 's', ctrlKey: true }), false);
  assert.equal(page.stage.fire('keydown', { key: 'a' }), false, 'no field: a character is a key');
  await tick();
  assert.deepEqual(page.events().filter((e) => e.type === 'key'), [
    { type: 'key', key: 's', mods: ['control'], repeat: false, altGraph: false },
    { type: 'key', key: 'a', mods: [], repeat: false, altGraph: false }]);
  for (const own of [{ key: 'F5' }, { key: 'F12' }, { key: 'r', ctrlKey: true }, { key: 't', ctrlKey: true },
    { key: 'w', ctrlKey: true }, { key: '0', ctrlKey: true }, { key: '3', ctrlKey: true }]) {
    assert.equal(page.stage.fire('keydown', own), true, JSON.stringify(own));
  }
  await tick();
  assert.equal(count(), 2);
});

test('the command key of a Mac', async () => {
  const page = await makePage({ platform: 'MacIntel' });
  page.stage.focus();
  assert.equal(page.stage.fire('keydown', { key: 'r', metaKey: true }), true);
  assert.equal(page.stage.fire('keydown', { key: 'r', ctrlKey: true }), false);
});

test('browserKey replaces the list', async () => {
  const page = await makePage({ attach: { browserKey: (event) => event.key === 'F1' } });
  page.stage.focus();
  assert.equal(page.stage.fire('keydown', { key: 'F1' }), true);
  assert.equal(page.stage.fire('keydown', { key: 'F5' }), false);
});

test('Tab leaves at the edges', async () => {
  const page = await makePage();
  page.stage.focus();
  page.ui.note({ canvas: 'main', edges: [true, false] });
  assert.equal(page.stage.fire('keydown', { key: 'Tab' }), false);
  assert.equal(page.stage.fire('keydown', { key: 'Tab', shiftKey: true }), true);
  page.ui.note({ canvas: 'main', edges: [false, true] });
  assert.equal(page.stage.fire('keydown', { key: 'Tab' }), true);
  assert.equal(page.stage.fire('keydown', { key: 'Tab', shiftKey: true }), false);
});

// ---- the focus ----

test('the focus is told at the edge of the stage only', async () => {
  const page = await makePage();
  page.stage.focus(); await tick();
  assert.deepEqual(page.events(), [{ type: 'focus', focused: true }]);
  page.ui.note({ canvas: 'main', input: TEXT }); await tick();
  assert.notEqual(page.field(), page.stage);
  assert.ok(page.stage.contains(page.field()));
  page.ui.note({ canvas: 'main', input: null }); await tick();
  assert.ok(page.stage.contains(page.field()), 'the focus stays inside');
  assert.equal(page.events().length, 1);
  page.outside.focus(); await tick();
  assert.deepEqual(page.events().at(-1), { type: 'focus', focused: false });
});

test('a note takes no focus that is elsewhere', async () => {
  const page = await makePage();
  page.outside.focus();
  page.ui.note({ canvas: 'main', input: TEXT }); await tick();
  assert.equal(page.document.activeElement, page.outside);
});

// ---- text ----

test('the focus given to the stage goes on to the field', async () => {
  const page = await makePage();
  await page.type(TEXT);
  const field = page.field();
  page.stage.focus(); await tick();
  assert.equal(page.field(), field, 'from the field');
  page.outside.focus(); page.stage.focus(); await tick();
  assert.equal(page.field(), field, 'from outside');
  assert.deepEqual(page.events(), [{ type: 'focus', focused: true }, { type: 'focus', focused: false },
    { type: 'focus', focused: true }]);
});

test('the field: a textarea, a password field for a secret, over the caret', async () => {
  const page = await makePage();
  await page.type(TEXT);
  assert.equal(page.field().tagName, 'TEXTAREA');
  assert.match(String(page.field().style.left), /^100(\.0+)?px$/);
  assert.match(String(page.field().style.top), /^10(\.0+)?px$/);
  page.ui.note({ canvas: 'main', input: { type: 'password', multiline: false } }); await tick();
  assert.equal(page.field().tagName, 'INPUT');
  assert.equal(page.field().type ?? page.field().getAttribute('type'), 'password');
});

test('typed characters come from beforeinput and leave nothing behind', async () => {
  const page = await makePage();
  await page.type(TEXT);
  const before = page.events().length;
  assert.equal(page.field().fire('keydown', { key: 'a' }), true, 'the field will deliver it');
  assert.equal(page.field().fire('beforeinput', { inputType: 'insertText', data: 'a' }), false);
  assert.equal(page.field().fire('keydown', { key: '@', ctrlKey: true, altKey: true,
    getModifierState: (k) => k === 'AltGraph' }), true, 'AltGr makes a character');
  page.field().fire('beforeinput', { inputType: 'insertText', data: '@' });
  await tick();
  assert.deepEqual(page.events().slice(before), [{ type: 'text', text: 'a' }, { type: 'text', text: '@' }]);
  assert.equal(page.field().value, '');
  assert.equal(page.field().fire('keydown', { key: 'Enter' }), false);
  assert.equal(page.field().fire('keydown', { key: 'a', ctrlKey: true }), false);
  await tick();
  assert.deepEqual(page.events().slice(-2).map((e) => e.key), ['Enter', 'a']);
});

test('deleting on a keyboard without keys', async () => {
  const page = await makePage();
  await page.type(TEXT);
  page.field().fire('keydown', { key: 'Unidentified', keyCode: 229 });
  assert.equal(page.field().fire('beforeinput', { inputType: 'deleteContentBackward', data: null }), false);
  page.field().fire('beforeinput', { inputType: 'insertLineBreak', data: null });
  await tick();
  assert.deepEqual(page.events().filter((e) => e.type === 'key').map((e) => e.key), ['Backspace', 'Enter']);
});

test('a composition: one number, its text, then a commit', async () => {
  const page = await makePage();
  await page.type(TEXT);
  const field = page.field(); const before = page.events().length;
  assert.equal(field.fire('keydown', { key: 'Process', keyCode: 229, isComposing: true }), true);
  field.fire('compositionstart', { data: '' });
  field.value = '\u{1F600}に'; field.setSelectionRange(3, 3);
  assert.equal(field.fire('beforeinput', { inputType: 'insertCompositionText', data: '\u{1F600}に', isComposing: true }), true);
  field.fire('compositionupdate', { data: '\u{1F600}に' });
  field.fire('input', { inputType: 'insertCompositionText', data: '\u{1F600}に', isComposing: true });
  await tick();
  const shown = page.events().slice(before).filter((e) => e.type === 'composition').at(-1);
  assert.equal(shown.text, '\u{1F600}に');
  assert.ok(Number.isInteger(shown.id));
  assert.ok(shown.start === null || shown.start === 2, 'characters, not UTF-16 units');
  field.fire('compositionend', { data: '二' }); await tick();
  assert.deepEqual(page.events().at(-1), { type: 'commit', id: shown.id, text: '二' });
  assert.equal(field.value, '');
  assert.ok(!types(page.events().slice(before)).includes('text'), 'it is told once');
  field.fire('compositionstart', { data: '' }); field.value = 'x'; field.fire('compositionupdate', { data: 'x' });
  field.fire('input', { inputType: 'insertCompositionText', data: 'x', isComposing: true });
  await tick();
  assert.notEqual(page.events().at(-1).id, shown.id);
});

test('a composition that Lisp ended', async () => {
  const page = await makePage();
  await page.type(TEXT);
  const field = page.field();
  field.fire('compositionstart', { data: '' }); field.value = 'n'; field.fire('compositionupdate', { data: 'n' });
  field.fire('input', { inputType: 'insertCompositionText', data: 'n', isComposing: true }); await tick();
  const { id } = page.events().at(-1);
  page.ui.note({ canvas: 'main', cancel: id }); await tick();
  assert.equal(page.field().value, '');
  assert.ok(page.stage.contains(page.document.activeElement));
  assert.deepEqual(page.events().filter((e) => e.type === 'focus'), [{ type: 'focus', focused: true }]);
  page.field().fire('beforeinput', { inputType: 'insertText', data: 'z' }); await tick();
  assert.deepEqual(page.events().at(-1), { type: 'text', text: 'z' }, 'and typing goes on');
});

test('paste and copy', async () => {
  const page = await makePage();
  await page.type(TEXT);
  assert.equal(page.field().fire('keydown', { key: 'v', ctrlKey: true }), true, 'the browser pastes');
  assert.equal(page.field().fire('paste', { clipboardData: { getData: () => 'from elsewhere' } }), false);
  await tick();
  assert.deepEqual(page.events().at(-1), { type: 'paste', text: 'from elsewhere' });
  page.ui.note({ canvas: 'main', clipboard: 'copied' }); await tick();
  assert.deepEqual(page.window.copied, ['copied']);
});

// ---- notes and the end ----

test('the cursor', async () => {
  const page = await makePage();
  page.ui.note({ canvas: 'main', cursor: 'ew-resize' });
  assert.ok([page.stage.style.cursor, page.canvas.style.cursor].includes('ew-resize'));
});

test('the end of the run', async () => {
  const page = await makePage();
  page.ui.note({ canvas: 'main', ended: { error: 'simple-error' } }); await tick();
  assert.deepEqual(page.ends, ['simple-error']);
  const before = page.calls.length;
  page.stage.fire('keydown', { key: 'Enter' }); await tick();
  assert.equal(page.calls.length, before, 'nobody is there to listen');
});

test('detach leaves the page as it was', async () => {
  const page = await makePage();
  await page.type(TEXT);
  page.ui.detach();
  const before = page.calls.length;
  page.canvas.fire('pointerdown', at(1, 1)); page.stage.fire('keydown', { key: 'Enter' });
  await tick(); await page.frame();
  assert.equal(page.calls.length, before);
  assert.deepEqual(page.stage.children, [page.canvas]);
  assert.ok(page.window.observers.every((o) => !o.element));
});

test('the worker half hands a note to the page', async () => {
  const functions = {}; const posted = [];
  renderedUi.install({ register(name, f) { functions[name] = f; } }, (note) => posted.push(note));
  assert.equal(functions['ui.note']({ canvas: 'main', frame: 1 }), null);
  assert.deepEqual(posted, [{ canvas: 'main', frame: 1 }]);
});

(async () => {
  let failed = 0;
  for (const { name, run } of tests) {
    try { await run(); } catch (error) {
      failed += 1;
      console.error(`FAILED ${name}\n  ${String(error.stack || error).split('\n').slice(0, 12).join('\n  ')}`);
    }
  }
  console.log(`${tests.length - failed} of ${tests.length} passed`);
  process.exit(failed ? 1 : 0);
})();
