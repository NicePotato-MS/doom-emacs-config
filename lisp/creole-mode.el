;;; creole-mode.el --- so retro -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(defvar generic-font-lock-keywords)

(defun creole-mode-config-compat (mode &rest args)
  "Call MODE with ARGS despite the obsolete Org dependency in Creole 0.0.5."
  (if (fboundp 'orgstruct-mode)
      (apply mode args)
    (cl-letf (((symbol-function 'orgstruct-mode) #'ignore))
      (apply mode args))))

(defconst creole-mode-config--keywords
  `((,(rx bol "{{{" (* blank) "\n" (*? anything) bol "}}}" (* blank) eol)
     0 'font-lock-string-face)
    (,(rx "{{{" (+? nonl) "}}}") 0 'font-lock-string-face)
    (,(rx (or (seq "[[" (+ (not (any "]\n"))) "]]")
              (seq "http" (? "s") "://" (+ (not space)))))
     0 (unless (eq (char-before (match-beginning 0)) ?~) 'link))
    (,(rx "**" (+? nonl) "**") 0 'bold)
    (,(rx "//" (+? nonl) "//") 0 'italic))
  "Inline and literal rules based on Creoleparser's elements.py.")

(defun creole-mode-config--fontify (end)
  "Style Creole headings and list markers up to END."
  (back-to-indentation)
  (unless (memq 'font-lock-string-face (markup-display-faces (point)))
    (cond
     ((looking-at (rx (** 1 6 "=")))
      (let ((start (point)) (left (match-end 0)))
        (goto-char left)
        (markup-display-heading
         (- left start) start end left
         (when (re-search-forward (rx (+ "=") (* blank) eol) end t)
           (match-beginning 0)))))
     ((looking-at (rx (any "*#") blank))
      (markup-display-list-marker (point) (1+ (point)))))))

(defun creole-mode-config--scan ()
  "Collect Creole titles outside literal blocks."
  (markup-evil-lines
   (lambda ()
     (back-to-indentation)
     (cond
      ((looking-at-p (rx "{{{" (* blank) eol))
       (markup-evil-skip (rx bol "}}}" (* blank) eol)))
      ((looking-at (rx (group (** 1 6 "=")) (not (any "=\n"))))
       (let ((left (cons (point) (match-end 1))))
         (save-excursion
           (goto-char (cdr left))
           (markup-evil-delimited
            ?= left (when (re-search-forward (rx (group (+ "=")) (* blank) eol)
                                            (line-end-position) t)
                      (cons (match-beginning 1) (match-end 1)))))))))))

(defun creole-mode-config-setup ()
  "Correct Creole 0.0.5 heading levels and bracket syntax."
  (markup-evil-install #'creole-mode-config--scan)
  ;; The generic mode compiles its keywords before running its mode hook.
  (font-lock-remove-keywords nil generic-font-lock-keywords)
  (setq-local generic-font-lock-keywords creole-mode-config--keywords
              font-lock-multiline t)
  (font-lock-add-keywords nil creole-mode-config--keywords 'append)
  (markup-display-install #'creole-mode-config--fontify))

(autoload 'creole-mode "creole-mode" nil t)
(add-to-list 'auto-mode-alist '("\\.creole\\'" . creole-mode))

(after! creole-mode
  (advice-add 'creole-mode :around #'creole-mode-config-compat))
(add-hook! 'creole-mode-hook :depth 90 #'creole-mode-config-setup)

;;; creole-mode.el ends here
