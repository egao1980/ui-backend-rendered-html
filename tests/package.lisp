(defpackage #:ui-backend-rendered-html/tests
  (:use #:cl #:rove #:ui-backend-rendered-html)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:core #:ui-backend-rendered)
                    (#:bridge #:js-bridge-protocol)
                    (#:json #:json-protocol)
                    (#:threads #:concurrency-protocol)))
