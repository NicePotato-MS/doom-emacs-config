;;; mediawiki-mode.el --- for those who enjoy typing the same character over and over -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

(require 'markup)
(require 'markup-evil)

(defface mediawiki-mode-config-literal '((t :inherit default))
  "Face for unparsed MediaWiki text."
  :group 'markup-display)

(defconst mediawiki-mode-config--literal
  (rx (or (seq "<!--" (*? anything) "-->")
          (seq "<" (group (or "nowiki" "pre" "syntaxhighlight" "source"))
               (? (+ blank) (* (not (any ">")))) ">"
               (*? anything) "</" (backref 1) ">")))
  "Comments and literal elements exempt from wiki markup.")

(defun mediawiki-mode-config--fontify (end)
  "Style parsed wiki text up to END."
  (unless (memq 'mediawiki-mode-config-literal (markup-display-faces (point)))
    (markup-display-links
     (rx (or (seq "[http" (? "s") "://" (+ (not (any "]\n"))) "]")
             (seq "[[" (+ (not (any "]\n"))) "]]")
             (seq "http" (? "s") "://" (+ (not (any space "]"))))))
     end 'mediawiki-mode-config-literal)
    ;; Parser::handleHeadings tries paired delimiters from six down to one.
    (cond
     ((looking-at (rx (group (** 1 6 "=")) (+ nonl) (backref 1) (* blank) eol))
      (let ((level (- (match-end 1) (point)))
            (stop (save-excursion
                    (goto-char end)
                    (skip-chars-backward " \t")
                    (point))))
        (markup-display-heading level (point) stop (match-end 1) (- stop level))))
     ((looking-at (rx (+ (any "*#:;")) blank))
      (markup-display-list-marker (point) (1- (match-end 0)))))))

(defun mediawiki-mode-config--scan ()
  "Collect paired wiki titles outside comments and raw elements."
  (markup-evil-lines
   (lambda ()
     (cond
      ((looking-at (rx (group (** 1 6 "=")) (not (any "=\n")) (*? nonl)
                       (group (backref 1)) (* blank) eol))
       (unless (eq (char-before (match-beginning 2)) ?=)
         (markup-evil-delimited ?= (cons (point) (match-end 1))
                                (cons (match-beginning 2) (match-end 2)))))
      ((re-search-forward (rx (or "<!--" (seq "<" (group (or "nowiki" "pre" "source"
                                                              "syntaxhighlight"))
                                              symbol-end (* (not (any ">\n"))) ">")))
                          (line-end-position) t)
       (unless (search-forward (if (match-beginning 1)
                                   (concat "</" (match-string 1) ">") "-->") nil t)
         (goto-char (point-max)))
       nil)))))

(defun mediawiki-mode-config--special (action)
  "Keep the native page ACTION on wiki links."
  (when (and (eq action 'below)
             (thing-at-point-looking-at (rx "[[" (+ (not (any "]\n"))) "]]")))
    'mediawiki-open-page-at-point))

(defun mediawiki-mode-config-setup ()
  "Extend MediaWiki fontification in the current buffer."
  (markup-evil-install #'mediawiki-mode-config--scan #'mediawiki-mode-config--special)
  (setq-local font-lock-multiline t)
  (font-lock-add-keywords
   nil `((,mediawiki-mode-config--literal 0 'mediawiki-mode-config-literal t)) 'append)
  (markup-display-install #'mediawiki-mode-config--fontify))

(autoload 'mediawiki-file-mode "mediawiki" nil t)
(add-to-list 'auto-mode-alist '("\\.mediawiki\\'" . mediawiki-file-mode))
(add-hook! 'mediawiki-mode-hook :depth 90 #'mediawiki-mode-config-setup)

;;; mediawiki-mode.el ends here
