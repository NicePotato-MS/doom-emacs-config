;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

; reload with SPC r r

(setq org-directory "~/org/")

;; meow :3
(setq doom-theme 'doom-dark+)
(setq display-line-numbers-type 'relative) ; nil: off, t: linear, relative: 'relative

(setq-default tab-width 4
              evil-shift-width 4
              indent-tabs-mode nil) ;; no more icky tab characters 🤢

(setq auto-save-visited-interval 0.5) ;; don't lose important bimsness work !!!!
(auto-save-visited-mode +1)

;; don't lose other peoples important bimsness work !!!!
(global-auto-revert-mode 1) 
(setq global-auto-revert-non-file-buffers t)

; look at me and make me big
(defun +raise-and-focus-frame-h (&optional frame)
  (when (display-graphic-p frame)
    (with-selected-frame (or frame (selected-frame))
      (doom-big-font-mode 1)
      ;; (set-frame-parameter nil 'fullscreen 'maximized)
      (raise-frame)
      (select-frame-set-input-focus (selected-frame)))))

(add-hook 'doom-init-ui-hook #'+raise-and-focus-frame-h)
(add-hook 'server-after-make-frame-hook #'+raise-and-focus-frame-h)

; i don't want your free symbol handouts
(remove-hook 'doom-first-buffer-hook #'smartparens-global-mode)

; crush the cursor's hopes and dreams
(use-package! centered-cursor-mode
  :hook ((prog-mode text-mode conf-mode) . centered-cursor-mode)
  :config
  (setq ccm-recenter-at-end-of-file t))

; i don't want to keep pressing backspace twice
(setq +electric-continue-comments nil)

; do not hide the facts !!!!
(add-hook! 'compilation-mode-hook #'+word-wrap-mode)

; to replace M-d M-d
(use-package! auto-rename-tag
  :hook ((web-mode nxml-mode mhtml-mode) . auto-rename-tag-mode))

; for your own selfish desires
(load! "local")


; programming languages meow


; woadin
(use-package! odin-ts-mode
  :mode "\\.odin\\'")
  ;; :hook (odin-ts-mode . eglot-ensure))

(add-hook 'odin-ts-mode-local-vars-hook #'lsp! 'append)

(when-let* ((ols (executable-find "ols")))
  (setq lsp-odin-ols-binary-path ols))

(after! treesit
  (add-to-list 'treesit-language-source-alist
               '(odin "https://github.com/tree-sitter-grammars/tree-sitter-odin"))
  (add-to-list 'treesit-language-source-alist
               '(python "https://github.com/tree-sitter/tree-sitter-python"))
  (unless (treesit-language-available-p 'odin)
    (treesit-install-language-grammar 'odin))
  (unless (treesit-language-available-p 'python)
    (treesit-install-language-grammar 'python)))

;; (after! eglot
;;   (add-to-list 'eglot-server-programs
;;                '((odin-ts-mode) . ("ols"))))

(defun +odin-ols-check-on-open-h () ;; dear god
  (when (eq major-mode 'odin-ts-mode)
    (run-with-timer 0.2 nil (lambda (buf)
      (when (buffer-live-p buf)
        (with-current-buffer buf
          (set-buffer-modified-p t)
          (save-buffer)))) (current-buffer))))

;; (add-hook 'eglot-managed-mode-hook #'+odin-ols-check-on-open-h)
(add-hook 'lsp-after-open-hook #'+odin-ols-check-on-open-h)


; EW PYTHON I HATE PYTHON SCREW YOU PYTHON EWWWW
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
 

;; markdown how original

(after! markdown-mode
  (setopt markdown-header-scaling t
          markdown-header-scaling-values '(2.0 1.8 1.6 1.4 1.2 1.0)) ; match asciidoc
  (setq markdown-fontify-code-blocks-natively t)
  (setq markdown-fontify-whole-heading-line nil)
  (custom-set-faces! '(markdown-header-delimiter-face :inherit markdown-markup-face)))

;; rdoc ruby docs !!! so shiny !!!

(use-package! rdoc-mode
  :mode "\\.rdoc\\'")
