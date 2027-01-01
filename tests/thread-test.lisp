(in-package #:ui-backend-rendered-html/tests)

;;; A run in a thread of its own, as an application starts it.

(defun eventually (function &optional (seconds 10))
  "FUNCTION's first true value within SECONDS, or NIL."
  (loop repeat (* 100 seconds)
        do (let ((value (funcall function)))
             (when value (return value)))
           (threads:thread-sleep 1/100)))

(defun next-frame (page semaphore)
  "Wait until a frame is asked for, grant it, and wait until it is drawn."
  (and (eventually (lambda () (page-frames page)))
       (grant-frame page)
       (threads:wait-on-semaphore semaphore :timeout 10)))

(defun start-session ()
  "Values: a page that is not open, the backend, the thread, the semaphore of its frames."
  (let* ((page (make-page)) (drawn (threads:make-semaphore))
         (backend (make-html-backend :canvas (page-canvas page) :bridge (page-bridge page)
                                     :frame-hook (lambda (number)
                                                   (declare (ignore number))
                                                   (threads:signal-semaphore drawn)))))
    (multiple-value-bind (same thread) (start-html-ui (make-instance 'form) :backend backend :name (page-canvas page))
      (assert (eq same backend))
      (values page backend thread drawn))))

(deftest a-run-in-its-own-thread
  (multiple-value-bind (page backend thread drawn) (start-session)
    (threads:thread-sleep 1/20)
    (ok (null (page-frames page)) "it waits for the page")
    (ok (open-page page))
    (ok (next-frame page drawn))
    (let ((run (html-backend-run backend)))
      (ui:ui-send '(:name "sent") run)
      (ok (next-frame page drawn) "a message wakes it")
      (send page (event "key" "key" "Tab"))
      (ok (next-frame page drawn) "an event of the page does, too")
      (ui:ui-stop run)
      (let ((model (threads:join-thread thread :timeout 10)))
        (ok (equal "sent" (getf model :name)) "the thread gives the last model"))
      (ok (eventually (lambda () (noted page "ended"))))
      (let ((ended (last-noted page "ended")))
        (ok (hash-table-p ended))
        (ok (eq :null (gethash "error" ended)))))))

(deftest the-end-of-a-run-wakes-its-loop
  ;; where threads are fibers ui-protocol takes each for the run's, so UI-STOP ends the run in
  ;; the thread that calls it and queues nothing (ui-protocol#140)
  (multiple-value-bind (page backend thread drawn) (start-session)
    (open-page page)
    (ok (next-frame page drawn))
    (threads:thread-sleep 1/10)
    (flet ((turns () (getf (html-frame-statistics backend) :turns)))
      (let ((before (turns)))
        (ui:backend-quit backend)
        (ok (eventually (lambda () (> (turns) before)) 2))))
    (ui:ui-stop (html-backend-run backend))
    (ok (threads:join-thread thread :timeout 10))))

(deftest a-run-that-fails
  (multiple-value-bind (page backend thread drawn) (start-session)
    (open-page page)
    (ok (next-frame page drawn))
    (ui:ui-send '(:break) (html-backend-run backend))
    (let ((ended (and (eventually (lambda () (noted page "ended"))) (last-noted page "ended"))))
      (ok (hash-table-p ended))
      (let ((error (and ended (gethash "error" ended))))
        (ok (stringp error) "the page hears the class of the condition")
        (ng (search "broke" (if (stringp error) error "")) "and not its report")))
    (ok (signals (threads:join-thread thread :timeout 10)))))

(deftest two-canvases
  (multiple-value-bind (one first-backend first-thread first-drawn) (start-session)
    (multiple-value-bind (two second-backend second-thread second-drawn) (start-session)
      (open-page one)
      (open-page two)
      (ok (next-frame one first-drawn))
      (ok (next-frame two second-drawn))
      (ui:ui-stop (html-backend-run first-backend))
      (ok (threads:join-thread first-thread :timeout 10))
      (ok (ui:ui-run-live-p (html-backend-run second-backend)))
      (ui:ui-stop (html-backend-run second-backend))
      (ok (threads:join-thread second-thread :timeout 10)))))
