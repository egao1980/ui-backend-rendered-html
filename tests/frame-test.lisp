(in-package #:ui-backend-rendered-html/tests)

;;; Frames, timers and turns.

(deftest the-first-picture
  (let ((numbers '()))
    (multiple-value-bind (page run backend)
        (make-session :frame-hook (lambda (number) (push number numbers)))
      (ok (= 1 (length (page-frames page))) "one frame is asked for")
      (ok (null (calls page "canvas.draw")) "nothing is drawn before it comes")
      (ok (= 1 (grant-frame page)))
      (ok (null (calls page "canvas.draw")) "the callback does not draw")
      (ok (turn run))
      (let ((draws (calls page "canvas.draw")))
        (ok (= 1 (length draws)))
        (ok (equal (page-canvas page) (gethash "canvas" (first draws)))))
      (ok (equal '(1) numbers))
      (ok (= 1 (getf (html-frame-statistics backend) :frames)))
      (ok (= 1 (getf (html-frame-statistics backend) :requested)))
      (ok (plusp (getf (html-frame-statistics backend) :turns)))
      (ok (equal '(1) (noted page "frame")))
      (ok (null (core:rendered-damage run)))
      (settle run)
      (ok (null (page-frames page)) "and nothing more is asked for"))))

(deftest the-canvas-has-its-size-before-the-picture
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (let* ((names (mapcar #'first (bridge:loopback-calls (page-bridge page))))
           (resize (position "canvas.resize" names :test #'string=))
           (draw (position "canvas.draw" names :test #'string=)))
      (ok (and resize draw (< resize draw)))
      (let ((resize (first (calls page "canvas.resize"))))
        (ok (= 800 (gethash "width" resize)))
        (ok (= 600 (gethash "height" resize))))
      (click page run "go")
      (ok (= 1 (length (calls page "canvas.resize"))) "and only when it changes"))))

(deftest many-changes-one-picture
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (click page run "name")
    (let ((draws (length (calls page "canvas.draw"))))
      (loop for character across "hello"
            do (send page (event "text" "text" (string character)))
               (settle run))
      (ok (= 1 (length (page-frames page))) "one frame at most is on its way")
      (ok (= draws (length (calls page "canvas.draw"))))
      (show page run)
      (ok (= (1+ draws) (length (calls page "canvas.draw"))))
      (ok (equal "hello" (getf (model run) :name))))))

(deftest a-timer-of-the-core
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (let ((fired nil))
      (ui:backend-schedule (ui:ui-run-backend run) 2 (lambda () (setf fired t)))
      (ok (= 2 (core:rendered-next-timer run)))
      (ng (turn run 1))
      (ng fired)
      (ok (turn run 5))
      (ok fired))))

(deftest nothing-to-do
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (ng (turn run))
    (ng (turn run 1))))

(deftest a-message-from-outside
  (multiple-value-bind (page run) (make-session)
    (show page run)
    (ui:ui-send '(:name "sent") run)
    (ok (turn run))
    (show page run)
    (ok (equal "sent" (getf (model run) :name)))))
