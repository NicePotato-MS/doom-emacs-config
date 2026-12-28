;;; perl-mode.el --- maybe too retro -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(defface perl-mode-config-data '((t :inherit default))
  "Face for data paragraphs inside POD."
  :group 'markup-display)

(defconst perl-mode-config--data
  (rx bol "=begin" (+ blank) (group (not (any ": \t\n")) (* (not space)))
      (* nonl) "\n" (*? anything) bol "=end" (+ blank) (backref 1) (* blank) eol)
  "Unparsed data blocks defined by perlpodspec.")

(defun perl-mode-config--pod-start ()
  "Return the start of a POD comment containing the current line."
  (let* ((state (save-excursion (syntax-ppss (1+ (point)))))
         (start (nth 8 state)))
    (when (and (nth 4 state) start (eq (char-after start) ?=))
      start)))

(defun perl-mode-config--match-data-block (limit)
  "Match the next data block inside a POD comment before LIMIT."
  (let (found)
    (while (and (not found) (re-search-forward perl-mode-config--data limit t))
      (setq found (save-match-data
                    (save-excursion
                      (goto-char (match-beginning 0))
                      (perl-mode-config--pod-start)))))
    found))

(defun perl-mode-config--fontify (end)
  "Apply POD paragraph rules to the line ending at END."
  (when-let* ((block (perl-mode-config--pod-start))
              (line (point)))
    (unless (memq 'perl-mode-config-data (markup-display-faces line))
      (put-text-property line end 'face 'default)
      (goto-char (markup-display-paragraph-start block))
      (cond
       ((looking-at (rx "=head" (group (any "1-6")) (or blank eol)))
        (markup-display-heading (string-to-number (match-string 1)) line end))
       ((and (= line (point))
             (looking-at (rx "=item" (+ blank) (or "*" (+ digit)) blank)))
        (markup-display-list-marker line (1- (match-end 0))))
       ((and (= line (point))
             (looking-at (rx "=" (+ alpha) (* digit) (or blank eol))))
        (put-text-property line (match-end 0) 'face 'markup-display-marker)))
      (unless (looking-at (rx (or blank "=for ")))
        (goto-char line)
        (markup-display-links (rx "L<" (+ (not (any "<>\n"))) ">") end)))))

(defun perl-mode-config--scan ()
  "Index POD paragraphs, ending each tree before Perl resumes."
  (let ((case-fold-search nil) data)
    (markup-evil-lines
     (lambda ()
       (when (and (eq (char-after) ?=) (perl-mode-config--pod-start))
         (cond
          ((looking-at-p (rx "=cut" (or blank eol)))
           (setq data nil)
           (markup-node :start (point) :level 0))
          ((looking-at-p (rx "=begin" blank)) (push t data) nil)
          ((looking-at-p (rx "=end" blank)) (pop data) nil)
          ((and (not data) (looking-at (rx "=head" (any "1-6") blank))
                (or (= (point) (perl-mode-config--pod-start))
                    (save-excursion (forward-line -1) (looking-at-p (rx (* blank) eol)))))
           (let ((pos (+ 5 (point))))
             (markup-evil-line
              (- (char-after pos) ?0)
              (lambda (level) (markup-evil-replace pos (1+ pos) (number-to-string level)))
              (lambda (level text) (format "=head%d %s" level text))
              (save-excursion
                (if (re-search-forward (rx bol (or (seq (* blank) eol) "=cut")) nil t)
                    (line-beginning-position) (point-max))))))))))))

(defun perl-mode-config-setup ()
  "Extend Perl mode in standalone and embedded POD blocks."
  (markup-evil-install #'perl-mode-config--scan)
  (setq-local font-lock-multiline t)
  (font-lock-add-keywords
   nil '((perl-mode-config--match-data-block 0 'perl-mode-config-data t))
   'append)
  (markup-display-install #'perl-mode-config--fontify))

(add-to-list 'auto-mode-alist '("\\.pod\\'" . perl-mode))
(add-hook! 'perl-mode-hook :depth 90 #'perl-mode-config-setup)

;;; perl-mode.el ends here
