;;; markup-evil.el --- Local structural editing -*- lexical-binding: t; -*-

;;; Commentary:

;; Adapters supply a scanner and optional native actions.  Positions are
;; valid for one character modification tick.  Edit from the bottom up.

;;; Code:

(require 'markup)
(defvar evil-state)
(declare-function evil-define-minor-mode-key "evil-core" (state mode key def &rest bindings))

(cl-defstruct (markup-node (:constructor markup-node))
  start title body level (limit 6) shift render)

(defvar-local markup-evil--scan nil)
(defvar-local markup-evil--special nil)
(defvar-local markup-evil--cache nil)

(define-minor-mode markup-evil-mode
  "Enable contextual Evil keys in a markup buffer."
  :group 'markup-display
  (setq markup-evil--cache nil))

(defun markup-evil-install (scan &optional special)
  "Use SCAN for headings and SPECIAL for contextual exceptions."
  (setq-local markup-evil--scan scan markup-evil--special special)
  (markup-evil-mode 1))

(defun markup-evil-lines (reader)
  "Collect nodes from READER, which may advance over literal blocks."
  (goto-char (point-min))
  (let (nodes)
    (while (not (eobp))
      (when-let* ((node (funcall reader))) (push node nodes))
      (forward-line 1))
    (nreverse nodes)))

(defun markup-evil-skip (end)
  "Skip through END or the rest of an unterminated block."
  (forward-line 1)
  (unless (re-search-forward end nil t) (goto-char (point-max)))
  nil)

(defun markup-evil-replace (beg end text)
  "Change the marker between BEG and END to TEXT."
  (goto-char beg)
  (delete-region beg end)
  (insert text))

(defun markup-evil-line (level shift render &optional body start)
  "Describe a LEVEL title with SHIFT and RENDER and optional BODY and START."
  (markup-node :level level :shift shift :render render
               :title (line-beginning-position) :start (or start (line-beginning-position))
               :body (or body (line-beginning-position 2))))

(defun markup-evil-delimited (char left right &optional start)
  "Describe repeated CHAR delimiters in LEFT and optional RIGHT spans.
Include metadata from START."
  (let ((depth (- (cdr left) (car left))))
    (markup-evil-line
     depth
     (lambda (level)
       (let ((marker (make-string level char)))
         (when right (markup-evil-replace (car right) (cdr right) marker))
         (markup-evil-replace (car left) (cdr left) marker)))
     (lambda (level text)
       (let ((marker (make-string level char)))
         (concat marker " " text (when right (concat " " marker)))))
     nil start)))

(defun markup-evil--nodes ()
  "Return the current accessible heading index."
  (let ((key (list (buffer-chars-modified-tick) (point-min) (point-max))))
    (unless (equal key (car markup-evil--cache))
      (setq markup-evil--cache
            (cons key (save-match-data (save-excursion (funcall markup-evil--scan))))))
    (cdr markup-evil--cache)))

(defun markup-evil--at ()
  "Return the title at point, excluding prose and boundary sentinels."
  (cl-find-if (lambda (node)
                (and (> (markup-node-level node) 0)
                     (<= (markup-node-title node) (point))
                     (< (point) (markup-node-body node))))
              (markup-evil--nodes)))

(defun markup-evil--end (node)
  "Find the first position outside NODE."
  (or (cl-loop for next in (cdr (memq node (markup-evil--nodes)))
               when (<= (markup-node-level next) (markup-node-level node))
               return (markup-node-start next))
      (point-max)))

(defun markup-evil--relative (node direction)
  "Find NODE's relative in DIRECTION without crossing parent boundaries."
  (let* ((nodes (markup-evil--nodes))
         (depth (markup-node-level node))
         (rest (if (memq direction '(up parent))
                   (cdr (memq node (reverse nodes)))
                 (cdr (memq node nodes))))
         (next (if (eq direction 'child) (car rest)
                 (cl-find-if (lambda (n) (if (eq direction 'parent)
                                            (< (markup-node-level n) depth)
                                          (<= (markup-node-level n) depth))) rest))))
    (when (and next (> (markup-node-level next) 0)
               (pcase direction
                 ('parent t)
                 ('child (> (markup-node-level next) depth))
                 (_ (= (markup-node-level next) depth))))
      next)))

(defun markup-evil--target (node direction count)
  "Move COUNT times from NODE in DIRECTION."
  (dotimes (_ count)
    (setq node (or (markup-evil--relative node direction)
                   (user-error "No heading in that direction"))))
  node)

(defun markup-evil--restore-folds (now later)
  "Restore folds NOW and queue LATER for the inverse change."
  (pcase-dolist (`(,overlay ,beg ,end) now)
    (when (eq (overlay-buffer overlay) (current-buffer))
      (move-overlay overlay beg end)))
  (when (and (or now later) (listp buffer-undo-list))
    (push (list 'apply #'markup-evil--restore-folds later now) buffer-undo-list)))

(defun markup-evil--transpose (a b c d)
  "Swap A through B with C through D, carrying nested folds."
  ;; Emacs transposes text properties but leaves overlays at fixed positions.
  ;; Bracket the text undo records so positions are restored after text.
  (let (before after)
    (dolist (overlay (overlays-in a d))
      (when (overlay-get overlay 'invisible)
        (let* ((beg (overlay-start overlay)) (end (overlay-end overlay))
               (offset (cond ((<= a beg end b) (- d b))
                             ((<= c beg end d) (- a c)))))
          (when offset
            (push (list overlay beg end) before)
            (push (list overlay (+ beg offset) (+ end offset)) after)))))
    (markup-evil--restore-folds nil before)
    (transpose-regions a b c d)
    (markup-evil--restore-folds after nil)))

(defun markup-evil--move (node target)
  "Exchange NODE's subtree with the intervening siblings through TARGET."
  (let* ((a (markup-node-start node))
         (b (markup-node-start target))
         (down (< a b))
         (middle (if down (markup-evil--end node) a))
         (end (markup-evil--end (if down target node)))
         (offset (- (markup-node-title node) a))
         ;; Leave separator lines and the final newline in their slots.
         (first-end (save-excursion (goto-char middle) (skip-chars-backward "\n") (point)))
         (second-end (save-excursion (goto-char end) (skip-chars-backward "\n") (point))))
    (markup-evil--transpose (min a b) first-end middle second-end)
    (goto-char (+ offset (if down (+ a (- second-end first-end)) b)))))

(defun markup-evil--level (node delta)
  "Check NODE's new depth after DELTA."
  (let ((level (+ (markup-node-level node) delta)))
    (when (< level 1) (user-error "Already at the top level"))
    (when (and (markup-node-limit node) (> level (markup-node-limit node)))
      (user-error "No deeper heading level"))
    level))

(defun markup-evil--insert (node action)
  "Prompt for a heading near NODE according to ACTION."
  (let* ((child (eq action 'insert-child))
         (level (markup-evil--level node (if child 1 0)))
         (title (string-trim (read-string "Heading: ")))
         (missing (not (eq (char-before (point-max)) ?\n))))
    (when (or (string-empty-p title) (string-match-p "[\n\r]" title))
      (user-error "Enter a single nonempty title"))
    (goto-char (if (eq action 'above) (markup-node-start node) (markup-evil--end node)))
    (unless (bolp) (insert "\n"))
    (unless (or (bobp) (eq (char-before (1- (point))) ?\n)) (insert "\n"))
    (save-excursion
      (insert (funcall (markup-node-render node) level title))
      (unless (and missing (eobp)) (insert (if (eobp) "\n" "\n\n"))))))

(defun markup-evil--run (action count)
  "Perform ACTION with COUNT on a recognized title."
  (let* ((node (markup-evil--at))
         (column (current-column))
         (count (max 1 count)))
    (unless node (user-error "Place point on a heading"))
    (atomic-change-group
      (pcase action
        ((or 'parent 'child 'up 'down)
         (goto-char (markup-node-title (markup-evil--target node action count))))
        ((or 'move-up 'move-down)
         (markup-evil--move node (markup-evil--target
                                  node (if (eq action 'move-up) 'up 'down) count)))
        ((or 'above 'below 'insert-child) (markup-evil--insert node action))
        (_
         (let ((delta (if (memq action '(left tree-left)) (- count) count))
               (end (if (memq action '(tree-left tree-right))
                        (markup-evil--end node) (markup-node-body node))))
           (dolist (n (reverse (memq node (markup-evil--nodes))))
             (when (< (markup-node-start n) end)
               (funcall (markup-node-shift n) (markup-evil--level n delta))))
           (goto-char (markup-node-title node)))))
      (move-to-column column))))

(defun markup-evil--range (inner count)
  "Return the INNER or complete subtree, ascending COUNT minus one times."
  (let ((node (markup-evil--at)))
    (dotimes (_ (1- (or count 1)))
      (setq node (or (markup-evil--relative node 'parent) node)))
    (let ((beg (if inner (markup-node-body node) (markup-node-start node)))
          (end (markup-evil--end node)))
      (unless (< beg end) (user-error "Empty subtree"))
      (list beg end))))

(defun markup-evil--binding (action command)
  "Resolve ACTION to COMMAND or a native override at point."
  (when (and markup-evil-mode markup-evil--scan
             (pcase action
               ((or 'outer 'inner) (memq evil-state '(visual operator)))
               ((or 'up 'down 'parent 'child) (memq evil-state '(visual normal)))
               (_ (eq evil-state 'normal))))
    (save-match-data
      (save-excursion
        (let ((special (and markup-evil--special (funcall markup-evil--special action))))
          (cond ((eq special 'pass) nil)
                (special special)
                ((markup-evil--at) command)))))))

(with-eval-after-load 'evil
  ;; Expand the text object macros only once Evil is available.
  (eval
   '(progn
      (evil-define-text-object markup-evil-outer (count &optional beg end type)
        :type line (markup-evil--range nil count))
      (evil-define-text-object markup-evil-inner (count &optional beg end type)
        :type line (markup-evil--range t count))) t)
  (dolist (entry '(("M-h" left) ("M-l" right) ("M-H" tree-left) ("M-L" tree-right)
                   ("M-j" move-down) ("M-k" move-up)
                   ("C-<return>" below) ("C-S-<return>" above)
                   ("C-M-<return>" insert-child)
                   ("]h" down) ("[h" up) ("gh" parent) ("gl" child)
                   ("aR" outer markup-evil-outer) ("iR" inner markup-evil-inner)))
    (let* ((action (cadr entry))
           (object (nth 2 entry))
           (command (or object (intern (format "markup-evil-%s" action)))))
      (unless object
        (defalias command (lambda (count) (interactive "p") (markup-evil--run action count))))
      (evil-define-minor-mode-key
        (cond (object '(visual operator))
              ((memq action '(parent child up down)) '(normal visual))
              (t 'normal))
        'markup-evil-mode (kbd (car entry))
        (list 'menu-item "" nil :filter
              (lambda (&optional _) (markup-evil--binding action command)))))))

(provide 'markup-evil)
;;; markup-evil.el ends here
