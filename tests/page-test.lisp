(in-package #:ui-backend-rendered-html/tests)

;;; The operations of the page, and what they do to a run.

(deftest what-the-page-says-of-itself
  (let ((page (make-page)))
    (ok (open-page page "appearance" "dark" "platform" "apple" "ratio" 1536))
    (let* ((backend (make-html-backend :canvas (page-canvas page) :bridge (page-bridge page)
                                       :clock :virtual))
           (run (ui:make-ui-run (make-instance 'form) backend)))
      (ui:ui-run-start run)
      (settle run)
      (ok (equal (page-canvas page) (html-backend-canvas backend)))
      (ok (eq run (html-backend-run backend)))
      (ok (= 3/2 (core:rendered-backend-scale backend)))
      (ok (eq :dark (core:rendered-backend-scheme backend)))
      (ok (eq :apple (core:host-platform (core:rendered-backend-host backend))))
      (ok (= 400 (core:rendered-backend-width backend)))
      (ok (= 300 (core:rendered-backend-height backend))))))

(deftest what-the-host-can-do
  (multiple-value-bind (page run backend) (make-session)
    (declare (ignore page run))
    (let ((host (core:rendered-backend-host backend)))
      (ok (typep host 'html-host))
      (ok (null (set-exclusive-or '(:redraw :cursor :clipboard :input-method :appearance)
                                  (core:host-capabilities host))))
      (ng (getf (ui:backend-capabilities backend) :tray))
      (dolist (call (list (lambda () (core:host-activate-window host '("main")))
                          (lambda () (core:host-trays-changed host))))
        (ok (signals (funcall call) 'html-host-unsupported))
        (ok (handler-bind ((html-host-unsupported
                             (lambda (c)
                               (when (html-host-unsupported-operation c)
                                 (invoke-restart (find-restart 'continue c))))))
              (funcall call)
              t))))))

(deftest a-canvas-no-page-has-opened
  (let ((page (make-page)))
    (multiple-value-bind (done name) (send page (event "leave"))
      (ng done)
      (ok (search "PAGE-NOT-OPEN" (string-upcase name))))))

(deftest-parametrize a-page-that-says-nonsense
    ((more) :ids ("ratio" "platform" "appearance" "width")
     ('("ratio" 0))
     ('("platform" "amiga"))
     ('("appearance" "blue"))
     ('("width" -5)))
  (multiple-value-bind (done name) (apply #'open-page (make-page) more)
    (ng done)
    (ok (search "MALFORMED-PAGE-EVENT" (string-upcase name)))))

(deftest a-click-presses-the-button
  (multiple-value-bind (page run backend program) (make-session)
    (declare (ignore backend))
    (show page run)
    (click page run "go")
    (ok (= 1 (getf (model run) :count)))
    (ok (equal '((:count)) (form-log program)))))

(deftest events-stay-in-order
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (click page run "name")
    (send page (event "text" "text" "ab") (event "key" "key" "ArrowLeft")
          (event "text" "text" "c"))
    (send page (event "key" "key" "Backspace") (event "text" "text" "d"))
    (show page run)
    (ok (equal "adb" (getf (model run) :name)))))

(deftest an-operation-only-puts-down-what-came
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (click page run "name")
    (ok (send page (event "text" "text" "a")))
    (ok (equal "" (getf (model run) :name)) "the thread of the run has the work")
    (ok (turn run) "and is told that there is some")
    (settle run)
    (ok (equal "a" (getf (model run) :name)))))

(deftest a-malformed-event-drops-its-message
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (click page run "name")
    (multiple-value-bind (done name)
        (send page (event "text" "text" "a") (event "jump") (event "text" "text" "b"))
      (ng done)
      (ok (search "MALFORMED-PAGE-EVENT" (string-upcase name))))
    (show page run)
    (ok (equal "" (getf (model run) :name)))
    (ok (send page (event "text" "text" "c")))
    (show page run)
    (ok (equal "c" (getf (model run) :name)))))

(deftest a-resize
  (multiple-value-bind (page run backend) (make-session)
    (show page run)
    (send page (event "resize" "width" (* 64 500) "height" (* 64 320) "pixelWidth" 500
                               "pixelHeight" 320 "ratio" 1024))
    (show page run)
    (ok (= 500 (core:rendered-backend-width backend)))
    (ok (= 1 (core:rendered-backend-scale backend)))
    (let ((resize (first (last (calls page "canvas.resize")))))
      (ok (equal (page-canvas page) (gethash "canvas" resize)))
      (ok (= 500 (gethash "width" resize)))
      (ok (= 320 (gethash "height" resize))))))

(deftest the-look-follows-the-page
  (multiple-value-bind (page run backend) (make-session)
    (send page (event "appearance" "appearance" "dark"))
    (show page run)
    (ok (eq :dark (core:rendered-backend-scheme backend))))
  (multiple-value-bind (page run backend) (make-session :scheme :light)
    (send page (event "appearance" "appearance" "dark"))
    (show page run)
    (ok (eq :light (core:rendered-backend-scheme backend)) "but not when it was given")))

(deftest another-look-measures-nothing
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (flet ((work ()
             (list (getf (core:rendered-counts run) :layouts)
                   (length (calls page "canvas.measure")))))
      (let ((before (work)) (drawn (length (calls page "canvas.draw"))))
        (dolist (look '("dark" "light"))
          (send page (event "appearance" "appearance" look))
          (show page run))
        (ok (equal before (work)) "no layout and no text")
        (ok (= 2 (- (length (calls page "canvas.draw")) drawn)) "and a frame each")))))

(deftest what-came-before-a-run
  (let ((page (make-page)) (program (make-instance 'form)))
    (open-page page)
    (ok (send page (event "text" "text" "x")
              (event "resize" "width" (* 64 200) "height" (* 64 100) "pixelWidth" 200
                              "pixelHeight" 100 "ratio" 1024)))
    (let* ((backend (make-html-backend :canvas (page-canvas page) :bridge (page-bridge page)
                                       :clock :virtual))
           (run (ui:make-ui-run program backend)))
      (ui:ui-run-start run)
      (show page run)
      (ok (= 200 (core:rendered-backend-width backend)) "the size counts")
      (ok (null (form-log program)) "the typing does not"))))

(deftest pasting
  (multiple-value-bind (page run backend) (make-session)
    (show page run)
    (click page run "name")
    (send page (event "paste" "text" "from elsewhere"))
    (show page run)
    (ok (equal "from elsewhere" (getf (model run) :name)))
    (ok (equal "from elsewhere"
               (core:host-clipboard-text (core:rendered-backend-host backend))))))
