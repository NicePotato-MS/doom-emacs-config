;;; rst-mode.el --- who needs a standard anyways? -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(markup-inherit-outline "rst-level-%d")
(markup-inherit-faces 'link 'rst-reference)

(defvar rst-default-indent)
(defvar rst-preferred-adornments)

(setq rst-default-indent 0
      rst-preferred-adornments ;; https://devguide.python.org/documentation/markup/#sections
      '((?# over-and-under 0)
        (?* over-and-under 0)
        (?= simple 0)
        (?- simple 0)
        (?^ simple 0)
        (?\" simple 0)))

(defvar rst-adornment-faces-alist)

(defun rst-mode-config--fontify (end)
  "Style adornments and standalone links through END."
  (when (memq (alist-get nil rst-adornment-faces-alist)
              (markup-display-faces (point)))
    (let ((titles (cl-loop for (key . face) in rst-adornment-faces-alist
                           when (numberp key) collect face)))
      (cl-loop for offset in '(-1 1)
               for level = (save-excursion
                             (when (zerop (forward-line offset))
                               (markup-display-find-face
                                (point) (line-end-position) titles)))
               when level return
               (put-text-property (point) end 'face
                                  (list 'markup-display-marker level)))))
  (while (re-search-forward (rx (or "http" "https" "ftp") "://" (+ (not space)))
                            end t)
    (when (memq 'rst-definition (markup-display-faces (match-beginning 0)))
      (add-face-text-property (match-beginning 0) (match-end 0)
                              'link)))
  (beginning-of-line)
  (markup-display-native-list '(rst-block)))

(defvar rst-adornment-chars)
(defvar rst-adjust-hook)
(declare-function rst-ttl-at-point "rst" ())
(declare-function rst-Ttl-hdr "rst" (title))
(declare-function rst-Ttl-get-title-beginning "rst" (title))
(declare-function rst-reset-section-caches "rst" ())
(declare-function rst-hdr-hierarchy "rst" (&optional ignore-position))
(declare-function rst-Hdr-member-ado "rst" (header headers))
(declare-function rst-new-preferred-hdr "rst" (seen previous))
(declare-function rst-update-section "rst" (header))

(declare-function rst-all-ttls "rst" ())
(declare-function rst-Hdr-ado "rst" (header))
(declare-function rst-Ttl-get-beginning "rst" (title))
(declare-function rst-Hdr-indent "rst" (header))
(declare-function rst-Hdr-get-char "rst" (header))
(declare-function rst-Hdr-is-over-and-under "rst" (header))
(declare-function rst-adjust "rst" (prefix))
(declare-function rst-forward-section "rst" (offset))
(declare-function rst-backward-section "rst" (offset))
(declare-function rst-display-hdr-hierarchy "rst" ())
(declare-function evil-visual-select "evil-states" (beg end &optional type dir message))

(defvar rst-mode-config--inhibit-resize nil
  "Non-nil while a command is rebuilding whole section headers.")

(defvar-local rst-mode-config--editing-title nil
  "Adornment character and overline flag for a pending title edit.")

(defun rst-mode-config--rule (offset)
  "Return the repeated punctuation character on line OFFSET, or nil."
  (save-excursion
    (when (and (zerop (forward-line offset))
               (memq (char-after) rst-adornment-chars)
               (looking-at (rx (group nonl) (* (backref 1)) (* blank) eol)))
      (char-after))))

(defun rst-mode-config--title-rules ()
  "Return (CHAR . PAIRED) for an existing title at the start of this line."
  (when-let* ((rule (rst-mode-config--rule 1))
              ;; Short runs can be ordinary punctuation, e.g. an empty
              ;; comment.  Only accept them under equally short titles.
              ((>= (- (line-end-position 2) (line-beginning-position 2))
                   (min 3 (- (line-end-position) (point)))))
              ((not (looking-at-p (rx (or (seq (* blank) eol) (seq ".." blank))))))
              ((not (rst-mode-config--rule 0))))
    (let ((over (rst-mode-config--rule -1)))
      (cond
       ;; Paired titles may be padded.  Both rules must agree.
       (over (and (eq over rule) (cons rule t)))
       ;; A simple title begins at column zero after a blank line.
       ((and (not (looking-at-p (rx blank)))
             (or (bobp)
                 (save-excursion
                   (forward-line -1)
                   (looking-at-p (rx (* blank) eol)))))
        (cons rule nil))))))

(defun rst-mode-config--before-change (beg end)
  "Remember a single-line title edit between BEG and END."
  (setq rst-mode-config--editing-title
        (unless (or undo-in-progress inhibit-read-only rst-mode-config--inhibit-resize)
          (save-match-data
            (save-excursion
              (goto-char beg)
              (beginning-of-line)
              (when (<= end (line-end-position))
                (rst-mode-config--title-rules)))))))

(defun rst-mode-config--resize-rule (offset char width)
  "Resize the run of CHAR on line OFFSET to WIDTH, keeping trailing spaces."
  (save-excursion
    (forward-line offset)
    (let ((start (point)))
      (while (eq (char-after) char) (forward-char))
      (let ((delta (- width (- (point) start))))
        (cond ((> delta 0) (insert (make-string delta char)))
              ((< delta 0) (delete-region (+ (point) delta) (point))))))))

(defun rst-mode-config--fit (rules)
  "Resize RULES around the current title, allowing for symmetric padding."
  (end-of-line)
  (skip-chars-backward " \t" (line-beginning-position))
  (unless (bolp)
    (let ((width (max 3 (+ (current-column) (current-indentation)))))
      (rst-mode-config--resize-rule 1 (car rules) width)
      (when (cdr rules)
        (rst-mode-config--resize-rule -1 (car rules) width)))))

(defun rst-mode-config--after-change (beg end _old-length)
  "Fit existing rules to the title edited between BEG and END."
  (when-let* ((edit rst-mode-config--editing-title))
    (setq rst-mode-config--editing-title nil)
    (save-excursion
      (goto-char beg)
      (when (and (<= end (line-end-position)) (not undo-in-progress))
        (rst-mode-config--fit edit)
        (rst-reset-section-caches)))))

(defvar-local rst-mode-config--last-levels nil
  "Modification tick and style order after the last level change.
Keep a unique style available for the inverse command until another edit.")

(defun rst-mode-config--levels ()
  "Keep the style order stable across consecutive adjustment commands."
  (if (eq (car rst-mode-config--last-levels) (buffer-chars-modified-tick))
      (cdr rst-mode-config--last-levels)
    (rst-hdr-hierarchy)))

(defun rst-mode-config--context ()
  "Return (TREE PARENT END) at point, using the document's level order."
  (rst-reset-section-caches)
  (let ((rest (rst-all-ttls))
        (styles (mapcar #'rst-Hdr-ado (rst-mode-config--levels)))
        previous tree)
    (while (and rest (<= (rst-Ttl-get-beginning (car rest)) (point)))
      (push (pop rest) previous))
    (unless previous (user-error "No section at point"))
    (cl-flet ((level (title)
                (cl-position (rst-Hdr-ado (rst-Ttl-hdr title)) styles :test #'equal)))
      (let ((depth (level (car previous))))
        (push (pop previous) tree)
        (while (and rest (> (level (car rest)) depth))
          (push (pop rest) tree))
        (list (nreverse tree)
              (cl-find-if (lambda (title) (< (level title) depth)) previous)
              (if rest (rst-Ttl-get-beginning (car rest)) (point-max)))))))

(defun rst-mode-config-parent ()
  "Jump to the closest enclosing parent heading."
  (interactive)
  (let ((parent (cadr (rst-mode-config--context))))
    (unless parent (user-error "Already at the top level"))
    (goto-char (rst-Ttl-get-title-beginning parent))))

(defun rst-mode-config-select ()
  "Select the section and its descendants as whole lines."
  (interactive)
  (pcase-let* ((`(,tree ,_ ,end) (rst-mode-config--context))
               (beg (rst-Ttl-get-beginning (car tree))))
    (if (bound-and-true-p evil-local-mode)
        (evil-visual-select beg end 'line)
      (goto-char beg)
      (push-mark end t t))))

(defun rst-mode-config--sibling (above text)
  "Insert TEXT as a sibling above the section if ABOVE, otherwise below."
  (setq text (string-trim text))
  (when (or (string-empty-p text) (string-match-p "[\n\r]" text))
    (user-error "Enter a single nonempty title"))
  (let* ((rst-mode-config--inhibit-resize t)
         (context (rst-mode-config--context))
         (header (rst-Ttl-hdr (caar context)))
         (pad (make-string (rst-Hdr-indent header) ?\s))
         (rule (make-string (max 3 (+ (string-width text) (* 2 (length pad))))
                            (rst-Hdr-get-char header))))
    (atomic-change-group
      (goto-char (if above (rst-Ttl-get-beginning (caar context)) (nth 2 context)))
      (unless (bolp) (insert "\n"))
      (unless (or (bobp) (eq (char-before (1- (point))) ?\n)) (insert "\n"))
      (when (rst-Hdr-is-over-and-under header) (insert rule "\n"))
      (insert pad text)
      (save-excursion
        (insert "\n" rule "\n")
        (unless (eobp) (insert "\n"))))
    (rst-reset-section-caches)
    (run-hooks 'rst-adjust-hook)))

(defun rst-mode-config-open-below (text)
  "Insert a sibling titled TEXT after the current subtree."
  (interactive "sSibling title: ")
  (rst-mode-config--sibling nil text))

(defun rst-mode-config-open-above (text)
  "Insert a sibling titled TEXT before the current section."
  (interactive "sSibling title: ")
  (rst-mode-config--sibling t text))

(defun rst-mode-config-toggle-overline ()
  "Toggle the overline on an existing heading."
  (interactive)
  (unless (when-let* ((title (rst-ttl-at-point))) (rst-Ttl-hdr title))
    (user-error "Place point on a section title or its rule"))
  (let ((rst-mode-config--inhibit-resize t))
    (atomic-change-group (rst-adjust '(4)))))

(defun rst-mode-config-normalize ()
  "Fit every recognized section's rules without changing its style."
  (interactive)
  (rst-reset-section-caches)
  (save-excursion
    (atomic-change-group
      (dolist (title (reverse (rst-all-ttls)))
        (goto-char (rst-Ttl-get-title-beginning title))
        (when-let* ((rules (rst-mode-config--title-rules)))
          (rst-mode-config--fit rules)))))
  (rst-reset-section-caches)
  (run-hooks 'rst-adjust-hook))

(defun rst-mode-config--shift (down &optional subtree)
  "Shift the heading or SUBTREE one level up, or DOWN when non-nil."
  (rst-reset-section-caches)
  (let* ((rst-mode-config--inhibit-resize t)
         (titles (if subtree (car (rst-mode-config--context))
                   (list (rst-ttl-at-point))))
         (column (current-column))
         (levels (rst-mode-config--levels)))
    ;; Work backwards so all original title positions remain valid.
    (atomic-change-group
      (dolist (title (reverse titles))
        (unless (and title (rst-Ttl-hdr title))
          (user-error "Place point on a section title or its rule"))
        (let* ((header (rst-Ttl-hdr title))
               (order (if down levels (reverse levels)))
               (target (cadr (rst-Hdr-member-ado header order))))
          (when (and down (not target))
            (setq target (rst-new-preferred-hdr levels header))
            (when target (setq levels (append levels (list target)))))
          (unless target (user-error "No further section level in this direction"))
          (goto-char (rst-Ttl-get-title-beginning title))
          (rst-update-section target))))
    (move-to-column column)
    (setq rst-mode-config--last-levels (cons (buffer-chars-modified-tick) levels))
    (rst-reset-section-caches)
    (run-hooks 'rst-adjust-hook)))

(defun rst-mode-config-demote-tree ()
  "Demote the current section and all its descendants."
  (interactive)
  (rst-mode-config--shift t t))

(defun rst-mode-config-promote-tree ()
  "Promote the current section and all its descendants."
  (interactive)
  (rst-mode-config--shift nil t))

(defun rst-mode-config-demote ()
  "Move the current section one level deeper."
  (interactive)
  (rst-mode-config--shift t))

(defun rst-mode-config-promote ()
  "Move the current section one level higher."
  (interactive)
  (rst-mode-config--shift nil))

(defun rst-mode-config--bind-keys ()
  "Extend the adjust prefix once Doom has installed its bindings."
  (map! :localleader :map rst-mode-map
        :desc "Sibling below" "o" #'rst-mode-config-open-below
        :desc "Sibling above" "O" #'rst-mode-config-open-above
        :desc "Section hierarchy" "h" #'rst-display-hdr-hierarchy
        :desc "Next heading" "j" #'rst-forward-section
        :desc "Previous heading" "k" #'rst-backward-section
        :desc "Parent heading" "u" #'rst-mode-config-parent
        :desc "Select section" "v" #'rst-mode-config-select
        :prefix "a"
        :desc "Demote subtree" "J" #'rst-mode-config-demote-tree
        :desc "Promote subtree" "K" #'rst-mode-config-promote-tree
        :desc "Toggle overline" "l" #'rst-mode-config-toggle-overline
        :desc "Fit all heading widths" "=" #'rst-mode-config-normalize
        :desc "Demote section" "j" #'rst-mode-config-demote
        :desc "Promote section" "k" #'rst-mode-config-promote)
  (remove-hook 'rst-mode-hook #'rst-mode-config--bind-keys))

(add-hook 'rst-mode-hook #'rst-mode-config--bind-keys)

(defun rst-mode-config--scan ()
  "Index native RST titles in adornment order."
  (rst-reset-section-caches)
  (let* ((levels (rst-mode-config--levels))
         (styles (mapcar #'rst-Hdr-ado levels)))
    (cl-loop for title in (rst-all-ttls)
             for header = (rst-Ttl-hdr title)
             for depth = (cl-position (rst-Hdr-ado header) styles :test #'equal)
             when depth collect
             (markup-node
              :level (1+ depth) :limit nil :start (rst-Ttl-get-beginning title)
              :title (rst-Ttl-get-title-beginning title)
              :body (save-excursion
                      (goto-char (rst-Ttl-get-title-beginning title))
                      (line-beginning-position 3))
              :render (lambda (level text)
                        (let* ((style (or (nth (1- level) levels)
                                          (rst-new-preferred-hdr levels (car (last levels)))
                                          (user-error "No deeper adornment")))
                               (pad (make-string (rst-Hdr-indent style) ?\s))
                               (rule (make-string (max 3 (+ (string-width text) (* 2 (length pad))))
                                                  (rst-Hdr-get-char style))))
                          (concat (when (rst-Hdr-is-over-and-under style) (concat rule "\n"))
                                  pad text "\n" rule)))))))

(defun rst-mode-config--special (action)
  "Use existing RST adjustment commands for ACTION on a title."
  (when (and (memq action '(left right tree-left tree-right)) (markup-evil--at))
    (alist-get action '((left . rst-mode-config-promote) (right . rst-mode-config-demote)
                        (tree-left . rst-mode-config-promote-tree) (tree-right . rst-mode-config-demote-tree)))))

(defun rst-mode-config-setup ()
  "Enable live section resizing and shared markup styling."
  (markup-evil-install #'rst-mode-config--scan #'rst-mode-config--special)
  (add-hook 'before-change-functions #'rst-mode-config--before-change nil t)
  (add-hook 'after-change-functions #'rst-mode-config--after-change nil t)
  (markup-display-install #'rst-mode-config--fontify))

(add-hook! 'rst-mode-hook :depth 90 #'rst-mode-config-setup)

;;; rst-mode.el ends here
