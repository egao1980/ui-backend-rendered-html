(defsystem "ui-backend-rendered-html"
  :version "0.1.0"
  :description "The drawn widgets of ui-backend-rendered in a browser: a Lisp image in a web worker runs a ui-protocol program, draws it on a canvas of the page and takes the page's pointer, keys, text and input methods"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.23.0")
               (:version "ui-backend-rendered" "0.1.3")
               (:version "canvas-protocol" "0.22.0")
               (:version "canvas-backend-html" "0.2.0")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "concurrency-protocol" "0.5.0"))
  :serial t
  :components ((:module "src"
                :serial t
                :components ((:file "package")
                             (:file "conditions")
                             (:file "events")
                             (:file "display")
                             (:file "backend")
                             (:file "loop")
                             (:file "modules")))
               ;; The file of the registered JavaScript module.
               (:module "js"
                :components ((:static-file "rendered-ui.js"))))
  :in-order-to ((test-op (test-op "ui-backend-rendered-html/tests"))))

(defsystem "ui-backend-rendered-html/tests"
  :depends-on ("ui-backend-rendered-html"
               (:version "json-protocol" "0.22.1")
               (:version "cl-stack-unicode" "0.1.3")
               (:version "rove" "0.16.4"))
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "support")
               (:file "chord-test")
               (:file "event-test")
               (:file "page-test")
               (:file "note-test")
               (:file "frame-test")
               (:file "thread-test")
               (:file "script-test"))
  :perform (test-op (o c)
                    (unless (symbol-call :rove :run c)
                      (error "tests failed for ~A" (component-name c)))))
