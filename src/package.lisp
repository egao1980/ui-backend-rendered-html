(defpackage #:ui-backend-rendered-html
  (:documentation "The host of ui-backend-rendered in a browser. The contract is in cl-stack's
docs/capabilities/ui-backend-rendered-html.md.")
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:core #:ui-backend-rendered)
                    (#:canvas #:canvas-protocol)
                    (#:html #:canvas-backend-html)
                    (#:bridge #:js-bridge-protocol)
                    (#:threads #:concurrency-protocol))
  (:export
   ;; the backend and its host
   #:html-backend #:make-html-backend #:html-backend-canvas #:html-backend-renderer
   #:html-backend-run #:html-host
   #:start-html-ui #:html-frame-statistics
   ;; the page's events as data
   #:html-events #:html-chord
   ;; conditions
   #:html-ui-error
   #:malformed-page-event #:malformed-page-event-type
   #:page-not-open #:page-not-open-canvas
   #:html-host-unsupported #:html-host-unsupported-operation))
