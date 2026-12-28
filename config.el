;;; $DOOMDIR/config.el --- Config -*- lexical-binding: t; -*-

;;; Commentary:

;;; Code:

;; reload with SPC h r r

;; meow :3
(setopt doom-theme 'doom-dark+)
(custom-set-faces!
  `(outline-1 :foreground ,(doom-color 'magenta))
  `(outline-2 :foreground ,(doom-darken 'magenta 0.1))
  `(outline-3 :foreground ,(doom-darken 'magenta 0.175))
  `(outline-4 :foreground ,(doom-darken 'magenta 0.25))
  `(outline-5 :foreground ,(doom-darken 'magenta 0.325))
  `(outline-6 :foreground ,(doom-darken 'magenta 0.4))
  `(outline-7 :foreground ,(doom-blend (doom-color 'base7) (doom-darken 'magenta 0.4) 0.3))
  `(outline-8 :foreground ,(doom-blend (doom-color 'base7) (doom-darken 'magenta 0.4) 0.6)))

(setopt display-line-numbers-type 'relative) ;; nil: off, t: linear, relative: 'relative

(setq-default tab-width 4
              evil-shift-width 4
              indent-tabs-mode nil) ;; no more icky tab characters 🤢

(defconst +evil-count-limit 10000)

(add-hook 'pre-command-hook
          (defun +cap-prefix-arg-h ()
            (when (integerp prefix-arg)
              (setq prefix-arg (min prefix-arg +evil-count-limit)))))

(advice-add 'evil-motion-range :filter-args
            (defun +cap-evil-motion-count-a (args)
              (when (integerp (cadr args))
                (setcar (cdr args) (min (cadr args) +evil-count-limit)))
              args))

;; don't lose important bimsness work !!!!
(setq auto-save-visited-interval 0.5)
(auto-save-visited-mode +1)

;; don't lose other peoples important bimsness work !!!!
(global-auto-revert-mode 1)
(setopt global-auto-revert-non-file-buffers t)

;; don't forget how big you were
(defadvice! save-workspace-layout-first-a (name)
  :before #'+workspace-save
  (persp-save-state (persp-get-by-name name)))

(after! persp-mode
  (persp-def-buffer-save/load
   :tag-symbol 'def-zoomed-buffer
   :predicate (lambda (buffer)
                (with-current-buffer buffer
                  (and (bound-and-true-p text-scale-mode)
                       buffer-file-name
                       (not (file-remote-p buffer-file-name)))))
   :save-vars '(buffer-file-name major-mode text-scale-mode-amount)
   :load-function (lambda (savelist load &rest _)
                    (when-let* ((buffer (funcall load savelist)))
                      (require 'face-remap)
                      (with-current-buffer buffer
                        (text-scale-mode 1))
                      buffer))))

;; look at me and make me big
(defun +raise-and-focus-frame-h (&optional frame)
  (when (display-graphic-p frame)
    (with-selected-frame (or frame (selected-frame))
      (doom-big-font-mode 1)
      ;; (set-frame-parameter nil 'fullscreen 'maximized)
      (raise-frame)
      (select-frame-set-input-focus (selected-frame)))))

(add-hook 'doom-init-ui-hook #'+raise-and-focus-frame-h)
(add-hook 'server-after-make-frame-hook #'+raise-and-focus-frame-h)

;; i don't want your free symbol handouts
(remove-hook 'doom-first-buffer-hook #'smartparens-global-mode)

;; crush the cursor's hopes and dreams
(use-package! centered-cursor-mode
  :hook (prog-mode text-mode conf-mode)
  :config
  (setq ccm-recenter-at-end-of-file t))

;; i don't want to keep pressing backspace twice
(setopt +electric-continue-comments nil)

;; do not hide the facts !!!!
(add-hook! 'compilation-mode-hook #'+word-wrap-mode)

;; to replace M-d M-d
(use-package! auto-rename-tag
  :hook ((web-mode nxml-mode mhtml-mode) . auto-rename-tag-mode))

;; for your own selfish desires
(load! "local")


;; programming languages meow


;; woadin
(when-let* ((ols (executable-find "ols")))
  (setq lsp-odin-ols-binary-path ols))

(defun +odin-ols-check-on-open-h ()
  (when (derived-mode-p 'odin-mode 'odin-ts-mode)
    (lsp--text-document-did-save)))

;; (add-hook 'eglot-managed-mode-hook #'+odin-ols-check-on-open-h)
(add-hook 'lsp-after-open-hook #'+odin-ols-check-on-open-h)


;; EW PYTHON I HATE PYTHON SCREW YOU PYTHON EWWWW
(setq python-shell-interpreter (expand-file-name "~/.venv/bin/python"))

(after! lsp-pyright
  (setq lsp-pyright-python-executable-cmd (expand-file-name "~/.venv/bin/python")
        lsp-pyright-python-search-functions
        '(lsp-pyright--locate-python-python)))

(after! pyvenv
  (when (file-executable-p (expand-file-name "~/.venv/bin/python"))
    (pyvenv-activate (expand-file-name "~/.venv"))))

(setq lsp-pyright-langserver-command "basedpyright"
      lsp-pyright-multi-root nil
      lsp-ruff-multi-root nil)

(after! lsp-mode
  (let* ((session (lsp-session))
         (folders (lsp-session-server-id->folders session))
         (changed nil))
    (dolist (server-id '(ruff pyright pyright-remote))
      (when (gethash server-id folders)
        (remhash server-id folders)
        (setq changed t)))
    (when changed
      (lsp--persist-session session))))

;; (after! eglot
;;   (add-to-list 'eglot-server-programs
;;                '((python-mode python-ts-mode)
;;                  . ("basedpyright-langserver" "--stdio"))))

(after! lsp-mode
  (dolist (re '("[/\\\\]\\.venv\\'"
                "[/\\\\]venv\\'"
                "[/\\\\]\\.mypy_cache\\'"
                "[/\\\\]\\.ruff_cache\\'"))
    (add-to-list 'lsp-file-watch-ignored-directories re)))

(after! apheleia
  (setf (alist-get 'python-mode apheleia-mode-alist) '(ruff-isort ruff))
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(ruff-isort ruff)))

(after! project
  (add-to-list 'project-vc-ignores "**/.venv/")
  (add-to-list 'project-vc-ignores "**/venv/")
  (add-to-list 'project-vc-ignores "**/__pycache__/")
  (add-to-list 'project-vc-ignores "**/.mypy_cache/"))


;; give a standing ovation, for every rustacean !!!

;; why is automatic import sorting a nightly feature
(after! lsp-rust
  (setq lsp-rust-analyzer-rustfmt-extra-args ["+nightly"]))

(after! apheleia
  (setf (alist-get 'rustfmt apheleia-formatters)
        '("rustfmt" "+nightly" "--quiet" "--emit" "stdout")))


;; Markup languages wow so crazy
 
;; Shared rules for org, markdown, adoc, reStructuredText, textile, and LaTeX
(custom-set-faces!
  '((org-level-1 org-document-title markdown-header-face-1
     adoc-title-0-face rst-level-1 textile-h1-face
     font-latex-sectioning-0-face)
    :inherit outline-1 :height 2.0 :weight bold)
  '((org-level-2 markdown-header-face-2
     adoc-title-1-face rst-level-2 textile-h2-face
     font-latex-sectioning-1-face)
    :inherit outline-2 :height 1.8 :weight bold)
  '((org-level-3 markdown-header-face-3
     adoc-title-2-face rst-level-3 textile-h3-face
     font-latex-sectioning-2-face)
    :inherit outline-3 :height 1.6 :weight bold)
  '((org-level-4 markdown-header-face-4
     adoc-title-3-face rst-level-4 textile-h4-face
     font-latex-sectioning-3-face)
    :inherit outline-4 :height 1.4 :weight bold)
  '((org-level-5 markdown-header-face-5
     adoc-title-4-face rst-level-5 textile-h5-face
     font-latex-sectioning-4-face)
    :inherit outline-5 :height 1.2 :weight bold)
  '((org-level-6 markdown-header-face-6
     adoc-title-5-face rst-level-6 textile-h6-face
     font-latex-sectioning-5-face)
    :inherit outline-6 :height 1.0 :weight bold)
  '(org-level-7 :inherit outline-7 :height 1.0 :weight bold)
  '(org-level-8 :inherit outline-8 :height 1.0 :weight bold)
  '(markdown-header-delimiter-face :inherit markdown-markup-face))

;; Org (.org) - emacs hood classic
(after! org
  (setq org-src-fontify-natively t
        org-fontify-whole-heading-line nil
        org-cycle-level-faces nil))

;; AsciiDoc (.adoc) - how professional!
(after! adoc-mode
  (setq adoc-fontify-code-blocks-natively t))

;; markdown (.md) - how original
(after! markdown-mode
  (setq markdown-fontify-code-blocks-natively t
        markdown-fontify-whole-heading-line nil))

;; reStructuredText (.rst) - who needs a standard anyways?
(setq rst-default-indent 0
      rst-preferred-adornments ;; https://devguide.python.org/documentation/markup/#sections
      '((?# over-and-under 0)
        (?* over-and-under 0)
        (?= simple 0)
        (?- simple 0)
        (?^ simple 0)
        (?\" simple 0)))

;; RubyDocs (.rdoc) - ruby !!! so shiny !!!
(use-package! rdoc-mode
  :mode "\\.rdoc\\'")

;;; config.el ends here
