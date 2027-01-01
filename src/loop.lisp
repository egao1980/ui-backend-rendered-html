(in-package #:ui-backend-rendered-html)

;;; A run, from its start to its end, and one turn of its loop. All of it but BACKEND-WAKE belongs to
;;; the thread that started the run.

(defun open-p (backend run)
  "False once the run ended or the backend was stopped, which whatever calls the program may do."
  (and (ui:ui-run-live-p run) (not (backend-ended-p backend))))

;;; ---- notes ----

(defun edges (run)
  "Whether the focus is on the first and on the last node that Tab reaches. Both when there is none, so
that Tab leaves the canvas."
  (let ((order (core:rendered-focus-order run)) (focus (core:rendered-focus run)))
    (flet ((at-p (path) (or (null order) (equal focus path))))
      (vector (at-p (first order)) (at-p (first (last order)))))))

(defun news-p (session)
  "True when the page does not know all yet."
  (and (or (session-news session)
           (not (equalp (session-told session) (session-standing session))))
       t))

(defun tell (backend)
  "Tell the page what is new, in one call, or in none when nothing is."
  (let* ((session (backend-session backend))
         (note (object "canvas" (html-backend-canvas backend))))
    (flet ((add (key value) (setf (gethash (string-downcase key) note) value)))
      (loop for (key value) on (session-standing session) by #'cddr
            unless (equalp value (getf (session-told session) key 'nothing))
              do (add key value))
      (loop for (key value) on (session-news session) by #'cddr
            do (add key value)))
    (when (> (hash-table-count note) 1)
      (bridge:js-call "ui.note" note :bridge (backend-bridge backend))
      (setf (session-told session) (copy-list (session-standing session))
            (session-news session) '()))))

;;; ---- the start and the end ----

(defmethod ui:backend-start ((backend html-backend) run)
  "Waits until a page has opened the canvas."
  (let ((session (make-session)) (host (core:rendered-backend-host backend)))
    (setf (host-session host) session
          (backend-run backend) run
          (backend-failure backend) nil
          (backend-ended-p backend) nil)
    (let ((facts (attach-session (html-backend-canvas backend) session)))
      (setf (host-facts host) facts)
      (when (getf facts :width)
        (reinitialize-instance backend :width (getf facts :width) :height (getf facts :height)))
      (unless (getf facts :focused)
        ;; the core takes a new window as focused
        (threads:with-lock (*lock*)
          (push (make-page-event :core (list (list :window-focus :focused nil)))
                (session-events session))))
      (call-next-method))))

(defun call-noting-failure (backend function)
  "Call FUNCTION. A serious condition is noted for the page and goes on as without this."
  (handler-bind ((serious-condition
                   (lambda (condition) (setf (backend-failure backend) condition))))
    (funcall function)))

(defun end-error (backend)
  "What `ended` says: the class of the condition that ended the run, or null."
  (let ((state (and (html-backend-run backend) (ui:ui-run-state (html-backend-run backend))))
        (failure (backend-failure backend)))
    (cond ((eq state :done) :null)
          (failure (string-downcase (class-name (class-of failure))))
          ;; nobody here saw the condition
          ((eq state :aborted) "serious-condition")
          (t :null))))

(defun finish (backend)
  "The run is over: take back the frame asked for and tell the page, once."
  (unless (backend-ended-p backend)
    (setf (backend-ended-p backend) t)
    (let* ((host (core:rendered-backend-host backend)) (session (host-session host))
           (frame (shiftf (session-frame session) nil)) (end (end-error backend)))
      (setf (backend-run backend) nil)
      (flet ((clean-up (function)
               ;; what ended the run is the error to hear of, and not that JavaScript failed after it
               (block nil
                 (handler-bind ((bridge:js-bridge-error
                                  (lambda (condition)
                                    (declare (ignore condition))
                                    (when (stringp end) (return)))))
                   (funcall function)))))
        (unwind-protect
             (when frame
               (clean-up (lambda ()
                           (bridge:cancel-js-call frame :bridge (backend-bridge backend)))))
          ;; the page of a canvas that another run has by now must not take this for its end
          (when (detach-session (html-backend-canvas backend) session)
            (add-news host :ended (object "error" end))
            (clean-up (lambda () (tell backend)))))))))

(defmethod ui:backend-stop ((backend html-backend))
  (unwind-protect (call-next-method)
    (finish backend)))

;;; ---- the turn ----

(defmethod ui:backend-wake ((backend html-backend) run)
  (declare (ignore run))
  (threads:with-lock (*lock*) (wake (backend-session backend))))

;; on fibers the thread that ends the run need not be the run's (ui-protocol#140): its loop
;; would wait for ever
(defmethod ui:backend-quit :after ((backend html-backend))
  (ui:backend-wake backend (html-backend-run backend)))

(defun forget-page (backend run)
  "Another page has the canvas: it knows nothing, and what was composed went with the old one."
  (let ((session (backend-session backend)))
    (when (session-composing session)
      (setf (session-composing session) nil)
      (core:rendered-input run '(:composition :text "")))
    (setf (session-told session) '()
          (session-canvas-size session) nil
          (session-cancelled session) nil)))

(defun give (backend run event)
  "Give EVENT, a PAGE-EVENT, to the core."
  (let* ((host (core:rendered-backend-host backend)) (session (host-session host))
         (number (page-event-composition event)))
    (when (page-event-opened event) (forget-page backend run))
    (setf (host-facts host) (later-facts (host-facts host) event))
    (when (or (page-event-opened event) (page-event-pixels event))
      (setf (session-owed session) t))
    (when (page-event-clipboard event)
      (setf (slot-value host 'text) (page-event-clipboard event)))
    ;; only now: an event of the same message may have made the core end the composition
    (unless (and number (eql number (session-cancelled session)))
      (when number (setf (session-composing session) number))
      (loop for (name . arguments) in (page-event-core event)
            while (open-p backend run)
            unless (or (and (eq name :appearance) (backend-scheme-given-p backend))
                       (and (eq name :scale)
                            (= (getf arguments :scale) (core:rendered-backend-scale backend))))
              do (core:rendered-input run (cons name arguments)))
      (when (page-event-last-p event) (setf (session-composing session) nil)))))

(defun work (backend run events fire-one)
  "Give EVENTS to the core, fire the timers that are due and step the run -> true when there was
anything of it. FIRE-ONE fires the first timer, which is due, while nothing is queued."
  (let ((worked-p (and events t)))
    (loop for event in events
          while (open-p backend run)
          do (give backend run event))
    (loop while (open-p backend run)
          do (cond ((ui:ui-run-wait run 0) (ui:ui-run-step run))
                   ((eql 0 (core:rendered-next-timer run)) (funcall fire-one))
                   (t (return)))
             (setf worked-p t))
    worked-p))

(defun picture-owed-p (backend run)
  "True when the page shows an old picture and has a place for a new one."
  (let ((host (core:rendered-backend-host backend)))
    (when (core:rendered-damage run) (setf (session-owed (host-session host)) t))
    (and (session-owed (host-session host)) (getf (host-facts host) :pixels) t)))

(defun ask-for-frame (backend)
  (let ((session (backend-session backend)))
    (unless (session-frame session)
      (setf (session-frame session)
            (html:request-frame (lambda (time)
                                  (declare (ignore time))
                                  (grant-frame session))
                                :bridge (backend-bridge backend)))
      (incf (session-requested session)))))

(defun draw (backend run)
  "Put the whole window on the canvas."
  (let* ((host (core:rendered-backend-host backend)) (session (host-session host))
         (pixels (getf (host-facts host) :pixels)) (canvas (html-backend-canvas backend)))
    (unless (equal pixels (session-canvas-size session))
      (html:resize-canvas canvas (first pixels) (second pixels) :bridge (backend-bridge backend))
      (setf (session-canvas-size session) pixels))
    (let ((picture (core:rendered-draw-list run)))
      (core:rendered-damage run)        ; all of it is in this picture
      (canvas:render-draw-list (html-backend-renderer backend) picture canvas
                               :scale (core:rendered-backend-scale backend)))
    (setf (session-owed session) nil)
    (let ((number (incf (session-frames session))))
      (add-news host :frame number)
      (when (backend-frame-hook backend)
        (funcall (backend-frame-hook backend) number)))))

(defun least (&rest seconds)
  "The least of SECONDS that is not NIL, or NIL."
  (let ((seconds (remove nil seconds)))
    (and seconds (reduce #'min seconds))))

(defun turn (backend run seconds core-wait)
  "One turn, which waits at most SECONDS -> true when anything was taken. CORE-WAIT is the core's
BACKEND-WAIT: it fires a timer, and moves the virtual clock."
  (let* ((session (backend-session backend))
         ;; the caller may have stepped the run himself
         (taken-p (news-p session))
         (limit (least seconds (core:rendered-next-timer run)))
         (virtual-p (and limit (backend-virtual-p backend)))
         (fire-one (lambda () (funcall core-wait 0))))
    (incf (session-turns session))
    (when (picture-owed-p backend run) (ask-for-frame backend))
    (multiple-value-bind (events granted-p)
        ;; a wake after this look at the queue leaves a permit
        (take session (if (or taken-p virtual-p (ui:ui-run-wait run 0)) 0 limit))
      (when (or granted-p
                (and virtual-p (not taken-p) (null events) (funcall core-wait limit)))
        (setf taken-p t))
      (when (work backend run events fire-one) (setf taken-p t))
      (when granted-p
        (setf (session-frame session) nil)
        ;; what a person did meanwhile is about the last picture: before this one
        (when (open-p backend run) (work backend run (take session 0) fire-one))
        (when (and (open-p backend run) (picture-owed-p backend run))
          ;; in a step, where the restart ABORT-RUN is
          (ui:ui-run-enqueue-call run (lambda () (draw backend run)))
          (ui:ui-run-step run))))
    (when (open-p backend run)
      (set-standing (core:rendered-backend-host backend) :edges (edges run))
      (tell backend))
    taken-p))

(defmethod ui:backend-wait ((backend html-backend) run seconds)
  (flet ((core-wait (seconds) (call-next-method backend run seconds)))
    (prog1 (and (open-p backend run)
                (call-noting-failure backend
                                     (lambda () (turn backend run seconds #'core-wait))))
      (unless (ui:ui-run-live-p run) (finish backend)))))

(defmethod ui:backend-run-loop ((backend html-backend) run)
  (loop while (ui:ui-run-live-p run)
        do (ui:backend-wait backend run nil)))

;;; ---- a run in a thread of its own ----

(defun start-html-ui (program &rest options &key backend &allow-other-keys)
  "Run PROGRAM with STACK-UI:RUN-UI in a new thread of concurrency-protocol, which waits for the page.
OPTIONS are RUN-UI's; BACKEND is an HTML-BACKEND, by default a new one on the canvas \"main\".
Values: the backend and the thread, whose value is the last model. The page hears of the end, and
JOIN-THREAD has the condition of a run that failed."
  (let ((backend (or backend (make-html-backend))))
    (check-type backend html-backend)
    (setf (backend-failure backend) nil
          (backend-ended-p backend) nil)
    (values backend
            (threads:make-thread
             (lambda ()
               (unwind-protect
                    (call-noting-failure
                     backend (lambda () (apply #'ui:run-ui program :backend backend options)))
                 ;; a run that could not even be made stopped no backend
                 (finish backend)))
             :name (format nil "html-ui ~a" (html-backend-canvas backend))
             :initial-bindings (list (cons 'bridge:*js-bridge* (backend-bridge backend)))))))
