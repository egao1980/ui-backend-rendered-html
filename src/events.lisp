(in-package #:ui-backend-rendered-html)

;;; An event of the page, a JSON object, as events of the core. Pure: no run, no page.

(defparameter +modifiers+
  '(("control" . :control) ("shift" . :shift) ("alt" . :alt) ("meta" . :meta))
  "The words of `mods` and the core's.")

(defun refuse (type)
  (error 'malformed-page-event :type (and (stringp type) type)))

(defun value (object type key test &optional (default nil optional-p))
  "What OBJECT, an event of TYPE, has for KEY. It passes TEST, or the event is malformed."
  (multiple-value-bind (value there-p) (gethash key object)
    (cond ((and (not there-p) optional-p) default)
          ((and there-p (funcall test value)) value)
          (t (refuse type)))))

(defun natural-p (value) (typep value '(integer 0)))
(defun index-p (value) (or (eq value :null) (natural-p value)))
(defun truth-p (value) (typep value 'boolean))
(defun array-p (value) (and (vectorp value) (not (stringp value))))

(defun word (object type key words)
  "The keyword that WORDS, an alist, has for what is at KEY."
  (cdr (assoc (value object type key (lambda (value) (assoc value words :test #'equal)))
              words :test #'equal)))

(defun units (length)
  "LENGTH, in 1/64 of a CSS pixel, in units of the core."
  (/ length 64))

(defun size-events (object type)
  "Values: the :RESIZE of OBJECT or NIL for a page that is not shown, its :SCALE, and its pixels
as (WIDTH HEIGHT) or NIL when there are none."
  (flet ((size (key) (value object type key #'natural-p)))
    (let ((width (size "width")) (height (size "height"))
          (pixels (list (size "pixelWidth") (size "pixelHeight")))
          (ratio (value object type "ratio" (lambda (value) (typep value '(integer 1))))))
      (values (when (and (plusp width) (plusp height))
                (list :resize :width (units width) :height (units height)))
              (list :scale :scale (/ ratio 1024))
              (when (every #'plusp pixels) pixels)))))

(defun appearance-event (object type)
  (list :appearance :appearance
        (word object type "appearance" '(("light" . :light) ("dark" . :dark)))))

(defun focus-event (object type)
  (list :window-focus :focused (value object type "focused" #'truth-p)))

(defun named-key-p (key)
  "True for the name of a key, such as ArrowLeft, and false for a character."
  (and (> (length key) 1)
       (every (lambda (character) (and (alphanumericp character) (< (char-code character) 128)))
              key)))

(defun html-chord (key modifiers &key alt-graph (platform :other))
  "The chord for KEY, the `key` of a KeyboardEvent, with MODIFIERS, a list of :CONTROL :SHIFT :ALT
:META, or NIL when it has none: a modifier alone, a dead key, a key of an input method, a
character made with AltGr (ALT-GRAPH true) or, on the PLATFORM :APPLE, with Option."
  (unless (or alt-graph
              (and (eq platform :apple) (member :alt modifiers) (not (named-key-p key))))
    (flet ((held-p (modifier) (and (member modifier modifiers) t)))
      (canvas:key-event-chord key :ctrl (held-p :control) :alt (held-p :alt)
                                  :shift (held-p :shift) :meta (held-p :meta)))))

(defun html-events (object &key (platform :other))
  "The core's events for OBJECT, one event of the page as decoded JSON: a fresh list, empty for one
that says nothing to the core. PLATFORM, :APPLE or :OTHER, decides the chord of Paste. Signals
MALFORMED-PAGE-EVENT."
  (let ((type (and (hash-table-p object) (gethash "type" object))))
    (labels ((get-value (key test &rest default)
               (apply #'value object type key test default))
             (place ()
               (list :x (units (get-value "x" #'integerp)) :y (units (get-value "y" #'integerp))))
             (modifiers ()
               (map 'list (lambda (word)
                            (or (cdr (assoc word +modifiers+ :test #'equal)) (refuse type)))
                    (get-value "mods" #'array-p #())))
             (text () (get-value "text" #'stringp))
             (button-event (name)
               (let ((place (place))
                     (button (case (get-value "button" #'integerp)
                               (0 :left) (1 :middle) (2 :right)))
                     (clicks (get-value "clicks" #'integerp 1))
                     (modifiers (modifiers)))
                 (when button
                   `((,name ,@place :button ,button :modifiers ,modifiers
                            :clicks ,(max 1 (min 3 clicks)))))))
             (key-event (chord &optional repeat-p)
               (when chord
                 (list (list :key :chord chord :action (if repeat-p :repeat :press)))))
             (index (key)
               (let ((index (get-value key #'index-p :null)))
                 (if (eq index :null) nil index)))
             (text-event (text)
               (unless (string= text "") (list (list :text :text text))))
             (type-p (name) (equal type name)))
      (cond ((type-p "down") (button-event :pointer-down))
            ((type-p "up") (button-event :pointer-up))
            ((type-p "move") `((:pointer-move ,@(place) :modifiers ,(modifiers))))
            ((type-p "leave") (list (list :pointer-leave)))
            ((type-p "wheel")
             `((:wheel ,@(place) :dx ,(units (get-value "dx" #'integerp))
                                 :dy ,(units (get-value "dy" #'integerp)) :modifiers ,(modifiers))))
            ((type-p "key")
             (let ((repeat-p (get-value "repeat" #'truth-p nil)))
               (key-event (html-chord (get-value "key" #'stringp) (modifiers)
                                      :alt-graph (get-value "altGraph" #'truth-p nil)
                                      :platform platform)
                          repeat-p)))
            ((type-p "text") (text-event (text)))
            ((type-p "composition")
             (get-value "id" #'integerp)
             (list (list :composition :text (text) :start (index "start") :length (index "length"))))
            ((type-p "commit")
             (get-value "id" #'integerp)
             (cons (list :composition :text "" :start nil :length nil) (text-event (text))))
            ((type-p "paste")
             (text)
             (key-event (html-chord "v" (if (eq platform :apple) '(:meta) '(:control)))))
            ((type-p "focus") (list (focus-event object type)))
            ((type-p "resize")
             (multiple-value-bind (resize scale) (size-events object type)
               (when resize (list resize scale))))
            ((type-p "appearance") (list (appearance-event object type)))
            (t (refuse type))))))
