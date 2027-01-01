(in-package #:ui-backend-rendered-html/tests)

;;; The JavaScript half: registered, and tested under Node.js by tests/rendered-ui-test.js.

(deftest the-module-is-registered
  (let ((module (bridge:find-js-module "rendered-ui")))
    (ok module)
    (ok (probe-file (bridge:js-module-pathname module)))
    (ok (equal '("ui.note") (coerce (bridge:js-module-provides module) 'list)))))

(defun node-there-p ()
  (ignore-errors (zerop (nth-value 2 (uiop:run-program '("node" "--version")
                                                       :ignore-error-status t)))))

(deftest the-page-half-under-node
  (if (node-there-p)
      (multiple-value-bind (output errors status)
          (uiop:run-program
           (list "node" (uiop:native-namestring
                         (asdf:system-relative-pathname "ui-backend-rendered-html"
                                                        "tests/rendered-ui-test.js")))
           :output :string :error-output :string :ignore-error-status t)
        (ok (zerop status) (format nil "~a~a" output errors)))
      (skip "no Node.js here")))
