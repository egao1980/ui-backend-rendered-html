---
system: ui-backend-rendered-html
test-system: ui-backend-rendered-html/tests
brief: ../cl-stack/docs/capabilities/ui-backend-rendered-html.md
---

# The browser host of ui-backend-rendered

Implement the section "Contract" of the brief: the Lisp half under `src/` and the JavaScript half `js/rendered-ui.js`. The accessibility section is a design for later: build none of it, and leave the room it asks for ("What the host leaves room for").

- The package and its exports are in `src/package.lisp`. The `.asd` lists only that file: add yours to it, and the JavaScript file as a static file of a `js` module, as `canvas-backend-html.asd` does.
- Register the JavaScript module `rendered-ui` (file `js/rendered-ui.js`, provides `ui.note`) with `js-bridge-protocol:register-js-module`.
- Write `README.md`: what it is, an application in Lisp and in JavaScript (worker and page), the options, the limits, how to test.
- Lisp is edited with the MCP server `lisp-code` only. Use only exported names of other systems.
- The code also runs on a Lisp without threads, where threads of `concurrency-protocol` are fibers: no lock of another library, no `sleep`, no wait in a callback of `js-call-async`.
- No dependency besides those in the `.asd`.

Where the sources of the other systems are and how to run the tests here: `.team-solve/local.md`, next to this file (not committed).
