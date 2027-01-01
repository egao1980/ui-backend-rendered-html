# ui-backend-rendered-html

The drawn widgets of [`ui-backend-rendered`](https://github.com/egao1980/ui-backend-rendered) in a browser. A Lisp image in a web worker runs a [`ui-protocol`](https://github.com/egao1980/ui-protocol) program, draws it on a canvas of the page with [`canvas-backend-html`](https://github.com/egao1980/canvas-backend-html), and takes the page's pointer, keys, text and input methods.

It has two halves: Lisp under `src/`, and `js/rendered-ui.js`, one file for the worker and for the page. The contract, with every message, is in [cl-stack `docs/capabilities/ui-backend-rendered-html.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui-backend-rendered-html.md).

**A drawn UI in a browser is not accessible yet.** A screen reader finds one canvas with nothing in it. The design for it is in the contract ([cl-stack#1515](https://github.com/egao1980/cl-stack/issues/1515)). If a page does not need the drawn look, `ui-wire`'s DOM view is the better choice today.

## An application

### Lisp

```lisp
(asdf:load-system "ui-backend-rendered-html")

(defclass counter () ())
(defmethod stack-ui:ui-init ((program counter)) 0)
(defmethod stack-ui:ui-update ((program counter) model message)
  (if (eq message :more) (1+ model) model))
(defmethod stack-ui:ui-view ((program counter) model)
  (stack-ui:window (list (stack-ui:text (format nil "~D" model) :key "count")
                         (stack-ui:button "More" :key "more" :on-click :more))
                   :key "main" :title "Counter"))

;; once, when the worker starts; the bridge is js-bridge-protocol:*js-bridge*
(ui-backend-rendered-html:start-html-ui (make-instance 'counter))
```

`start-html-ui` returns the backend and a thread of [`concurrency-protocol`](https://github.com/egao1980/concurrency-protocol), which waits until the page opens the canvas. So it does not matter which side is first. On a VM without threads it is a fiber, and the application has to drive it: [`cl-stack-web-worker`](https://github.com/egao1980/cl-stack-web-worker) does that with `serve-message`.

- The thread's value is the last model. `join-thread` signals when the run failed.
- Its other arguments are those of `stack-ui:run-ui`.
- From elsewhere use `stack-ui:ui-send`, `ui-call` and `ui-stop` on `(html-backend-run backend)`.
- A loop of your own works too: `make-ui-run`, `ui-run-start`, then `backend-wait` again and again, all on one thread. Call `backend-stop` when you leave the loop before the run has ended.

### The worker

```js
// after the VM's script: js-bridge.js, html-canvas.js, rendered-ui.js
renderedUi.install(jsBridge, (note) => postMessage({ note }));
// when the page sent its OffscreenCanvas:
htmlCanvas.attach('main', canvas);
```

The files are registered as JavaScript modules (`js-bridge-protocol:js-modules`), so the build of a site can copy them.

### The page

```html
<div id="stage" tabindex="0" style="position: relative">
  <canvas id="main" style="display: block; width: 100%; height: 400px"></canvas>
</div>
```

```js
const ui = renderedUi.attach({
  stage: document.getElementById('stage'),
  canvas: document.getElementById('main'),
  name: 'main',
  call: (operation, args) => callLisp(operation, args), // your call of a Lisp operation, a promise
});
worker.addEventListener('message', ({ data }) => { if (data.note) ui.note(data.note); });
```

The canvas needs its size from CSS, and the stage a `position`: the text field is placed in it. `ui.detach()` takes everything away again.

To show another program on the same canvas, end the first run and wait for its `ended` before you attach again. A note says which canvas it is for, and not which run.

## Options

`(make-html-backend &key …)`, for `start-html-ui`'s `:backend`:

| | |
|---|---|
| `:canvas` | The name JavaScript knows the canvas by, `"main"` |
| `:bridge` | The bridge, by default `js-bridge-protocol:*js-bridge*` |
| `:renderer` | By default a new `html-renderer` on that bridge. Its measurer lays out the text |
| `:scheme` | `:light` or `:dark`. By default it follows the page |
| `:frame-hook` | A function of the number of each frame drawn, called on the run's thread |
| `:theme` `:images` `:rules` `:clock` | As for `ui-backend-rendered:make-rendered-backend` |

`(html-frame-statistics backend)` gives `:frames` drawn, `:requested` frames asked for and `:turns` of the loop.

`renderedUi.attach({ … })`:

| | |
|---|---|
| `browserKey(event)` | True for a key that stays the browser's. By default `F5`, `F11`, `F12`, and with the command key `R` `L` `T` `N` `W` `+` `-` and the digits. Yours replaces that list |
| `onFrame(number)` | A frame was drawn |
| `onEnded(error)` | The run ended: `null`, or the class of the condition |
| `onError(error)` | A call or a copy failed. By default `console.error`. The next message goes on |

## Conditions

All are `html-ui-error`. None has a text that a person typed.

| | |
|---|---|
| `malformed-page-event` | A message is not what the contract says. Nothing of it was done, and the page's call fails |
| `page-not-open` | Events for a canvas that no page has opened |
| `html-host-unsupported` | What a browser cannot do. Restart `continue`: go on without |

`ended` says `serious-condition` when a run was aborted and this system did not see why: `run-ui` called directly with a program whose `ui-init` fails, for example. `start-html-ui` sees it.

## Limits

- Not accessible yet, see above.
- **iOS** opens its keyboard only for a focus given inside the event of the person. Lisp answers later, so the keyboard may stay closed.
- **Android** keyboards send no event for Backspace in an empty field.
- A finger does not scroll by dragging.
- Copying needs HTTPS or localhost, and a recent press. Lisp cannot read the system's clipboard: without a text field, paste gives the text last copied or pasted here.
- No window title, no drops of files, no capture for agents.
- Right-to-left text is refused by `canvas-backend-html`.
- `ui-stop` on a run that still waits for its page takes effect when the page opens.
- In a web worker a program's `:task` commands do not work yet: ui-protocol starts a thread of bordeaux-threads for them ([ui-protocol#140](https://github.com/egao1980/ui-protocol/issues/140)).
- A program that schedules something for right now, again and again, keeps the thread in one turn.
- One run has a canvas at a time. A second one takes it over, and the first gets no more input.

## Tests

```sh
cl-repo test --system ui-backend-rendered-html
node tests/rendered-ui-test.js
```

The Lisp tests play the browser with the loopback bridge of `js-bridge-protocol`. The page's half is tested under Node.js with a small DOM; the Lisp tests run that file too, and skip it where there is no `node`.

## Licence

MIT.
