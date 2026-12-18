;;; lia-mode.el --- Major mode for Lia (Lisp on Julia) -*- lexical-binding: t; -*-

;; Package-Requires: ((emacs "27.1"))
;; Keywords: languages, lisp

;;; Commentary:

;; `lia-mode' is derived from `lisp-mode'.  It provides font-lock and
;; indentation for the Lia special forms, a comint REPL (`lia-repl') and
;; LaTeX->Unicode substitution (\alpha TAB => α) reusing the table of
;; `julia-mode' (`julia-mode-latexsubs').  julia-mode is optional: without it
;; TAB only indents, and `lia-latexsub-fallback-function' can supply another
;; completion source.

;;; Code:

(require 'lisp-mode)
(require 'inf-lisp)
(require 'comint)
(require 'ansi-color)
(require 'subr-x)
(require 'julia-mode-latexsubs nil t)

(defvar julia-mode-latexsubs)

(defgroup lia nil "Lia, a Lisp on Julia." :group 'lisp)

(defcustom lia-program "lia"
  "Executável do REPL do Lia (bin/lia no PATH, ou caminho completo)."
  :type 'string :group 'lia)

(defconst lia-repl-buffer-name "*Lia*")

(defcustom lia-repl-history-file
  (expand-file-name "lia-history" user-emacs-directory)
  "Arquivo onde o histórico de entrada do REPL é persistido."
  :type 'file :group 'lia)

(defcustom lia-repl-prompt-regexp "^lia> "
  "Regexp do prompt do REPL do Lia."
  :type 'regexp :group 'lia)

(defcustom lia-mode-handle-lisp-files nil
  "Se não-nil, arquivos .lisp também abrem em `lia-mode'."
  :type 'boolean :group 'lia
  :set (lambda (sym val)
         (set-default sym val)
         (if val
             (add-to-list 'auto-mode-alist '("\\.lisp\\'" . lia-mode))
           (setq auto-mode-alist
                 (delete '("\\.lisp\\'" . lia-mode) auto-mode-alist)))))

(defcustom lia-latexsub-fallback-function nil
  "Função chamada (sem argumentos) quando não há tabela LaTeX do julia-mode.
Deve tentar completar o \\nome antes do ponto e retornar não-nil se agiu."
  :type '(choice (const nil) function) :group 'lia)

;;;; LaTeX -> Unicode

(defconst lia--latex-re "\\\\[^][(){}\"';,` \t\n\\]+"
  "Regexp de um \\nome LaTeX; o fim fica no ponto.")

(defun lia--latex-before-point ()
  "Retorna (BEG . NOME) do \\nome LaTeX que termina no ponto, ou nil."
  (save-excursion
    (let ((end (point)))
      (when (re-search-backward "\\\\" (line-beginning-position) t)
        (let ((name (buffer-substring-no-properties (point) end)))
          (when (string-match-p (concat "\\`" lia--latex-re "\\'") name)
            (cons (point) name)))))))

(defun lia-latexsub ()
  "Substitui o \\nome LaTeX antes do ponto pelo caractere Unicode.
Retorna não-nil se substituiu.  Com vários candidatos, pergunta."
  (interactive)
  (when (and (boundp 'julia-mode-latexsubs) (hash-table-p julia-mode-latexsubs))
    (when-let* ((hit (lia--latex-before-point))
                (beg (car hit))
                (name (cdr hit)))
      (let ((exact (gethash name julia-mode-latexsubs))
            (cands nil))
        (unless exact
          (maphash (lambda (k _v) (when (string-prefix-p name k) (push k cands)))
                   julia-mode-latexsubs)
          (setq cands (sort cands #'string<)))
        (cond
         (exact (delete-region beg (point)) (insert exact) t)
         ((null cands) nil)
         (t (let ((pick (if (cdr cands)
                            (completing-read "LaTeX: " cands nil t name)
                          (car cands))))
              (delete-region beg (point))
              (insert (gethash pick julia-mode-latexsubs))
              t)))))))

(defun lia-latexsub-or-indent (&optional arg)
  "Faz a substituição LaTeX->Unicode antes do ponto; senão, indenta."
  (interactive "P")
  (unless (or (lia-latexsub)
              (and lia-latexsub-fallback-function
                   (lia--latex-before-point)
                   (funcall lia-latexsub-fallback-function)))
    (lisp-indent-line arg)))

(defun lia-latex-capf ()
  "`completion-at-point' para \\nomes LaTeX."
  (when (and (boundp 'julia-mode-latexsubs) (hash-table-p julia-mode-latexsubs))
    (when-let* ((hit (lia--latex-before-point)))
      (list (car hit) (point) julia-mode-latexsubs
            :exclusive 'no
            :annotation-function
            (lambda (s) (concat " " (gethash s julia-mode-latexsubs)))
            :exit-function
            (lambda (s status)
              (when (memq status '(finished sole))
                (when-let* ((u (gethash s julia-mode-latexsubs)))
                  (delete-region (- (point) (length s)) (point))
                  (insert u))))))))

;;;; Indentação e font-lock

(dolist (spec '((defn . defun) (defgeneric . 2) (defmethod . 2) (defstruct . 1)
                (declaim . 0) (defsetf . 2) (define-setf-expander . 2)
                (dotimes . 1) (dolist . 1) (while . 1) (multiple-value-bind . 2)
                (with-open-file . 1) (block . 1) (case . 1) (ecase . 1)
                (using . 0) (julia-type . 0)))
  (put (car spec) 'lisp-indent-function
       (if (symbolp (cdr spec)) (get (cdr spec) 'lisp-indent-function) (cdr spec))))
(put 'defn 'lisp-indent-function 2)

(defconst lia-font-lock-keywords
  `((,(concat "(\\(" (regexp-opt '("defn" "defgeneric" "defmethod" "defstruct"
                                  "declaim" "defsetf" "define-setf-expander"
                                  "defmacro" "defun" "defvar" "defparameter") t)
              "\\)\\_>[ \t]+\\(\\(?:\\sw\\|\\s_\\)+\\)")
     (1 font-lock-keyword-face) (2 font-lock-function-name-face))
    (,(concat "(" (regexp-opt '("while" "using" "import-julia" "julia-type"
                                "mapv" "multiple-value-call" "multiple-value-list"
                                "nth-value" "with-open-file" "return" "->" "->>")
                              t)
              "\\_>")
     1 font-lock-keyword-face)
    ("\\\\[[:alpha:]][[:alnum:]_^]*" 0 font-lock-constant-face)
    ("\\_<\\(?:true\\|false\\|nil\\)\\_>" 0 font-lock-constant-face))
  "Realces extras do Lia, sobre os de `lisp-mode'.")

;;;; REPL

(defvar lia-repl-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map inferior-lisp-mode-map)
    (define-key map (kbd "C-l") #'lia-repl-clear)
    (define-key map (kbd "C-c C-l") #'comint-clear-buffer)
    (define-key map (kbd "<up>") #'comint-previous-input)
    (define-key map (kbd "<down>") #'comint-next-input)
    (define-key map (kbd "M-p") #'comint-previous-matching-input-from-input)
    (define-key map (kbd "M-n") #'comint-next-matching-input-from-input)
    (define-key map (kbd "C-c C-r") #'comint-history-isearch-backward-regexp)
    (define-key map (kbd "TAB") #'lia-latexsub-or-indent)
    map))

(define-derived-mode lia-repl-mode inferior-lisp-mode "Lia-REPL"
  "REPL do Lia sobre comint."
  (setq-local comint-prompt-regexp lia-repl-prompt-regexp
              comint-prompt-read-only t
              comint-process-echoes nil
              comint-scroll-to-bottom-on-input t
              comint-scroll-to-bottom-on-output t
              comint-scroll-show-maximum-output t
              comint-move-point-for-output 'others
              comint-input-ignoredups t
              comint-buffer-maximum-size 10000
              comint-input-ring-size 1000
              comint-input-ring-file-name lia-repl-history-file
              inferior-lisp-buffer lia-repl-buffer-name
              scroll-conservatively 101
              truncate-lines nil
              word-wrap t)
  (ansi-color-for-comint-mode-on)
  (add-hook 'comint-output-filter-functions #'comint-truncate-buffer nil t)
  (when (fboundp 'comint-osc-process-output)
    (add-hook 'comint-output-filter-functions #'comint-osc-process-output nil t))
  (add-hook 'completion-at-point-functions #'lia-latex-capf nil t)
  (comint-read-input-ring t)
  (add-hook 'kill-buffer-hook #'comint-write-input-ring nil t)
  (add-hook 'kill-emacs-hook #'lia--write-history)
  (when-let* ((proc (get-buffer-process (current-buffer))))
    (set-process-query-on-exit-flag proc nil)))

(defun lia--write-history ()
  (when-let* ((buf (get-buffer lia-repl-buffer-name)))
    (with-current-buffer buf (comint-write-input-ring))))

(defun lia-repl-clear ()
  "Limpa o REPL mantendo o prompt."
  (interactive)
  (let ((comint-buffer-maximum-size 0))
    (comint-truncate-buffer))
  (goto-char (point-max)))

;;;###autoload
(defun lia-repl ()
  "Abre (ou mostra) o REPL do Lia."
  (interactive)
  (unless (comint-check-proc lia-repl-buffer-name)
    (let ((buf (get-buffer-create lia-repl-buffer-name)))
      (with-current-buffer buf
        (unless (derived-mode-p 'lia-repl-mode)
          ;; Sem pty o Lia não ativa o editor de linha (que redesenha o
          ;; prompt com \r e CSI), e o comint recebe texto simples.
          (let ((process-connection-type nil))
            (message "Iniciando Lia (pode levar alguns segundos)...")
            (apply #'make-comint-in-buffer "Lia" buf lia-program nil nil)
            (lia-repl-mode))))))
  (pop-to-buffer lia-repl-buffer-name))

(defun lia--ensure-repl ()
  (unless (comint-check-proc lia-repl-buffer-name)
    (save-window-excursion (lia-repl))))

(defun lia-eval-last-sexp ()
  "Avalia a forma antes do ponto no REPL."
  (interactive) (lia--ensure-repl) (lisp-eval-last-sexp))
(defun lia-eval-defun ()
  "Avalia a forma de topo atual no REPL."
  (interactive) (lia--ensure-repl) (lisp-eval-defun))
(defun lia-eval-region (beg end)
  "Avalia a região BEG..END no REPL."
  (interactive "r") (lia--ensure-repl) (lisp-eval-region beg end))
(defun lia-eval-buffer ()
  "Avalia o buffer inteiro no REPL."
  (interactive) (lia-eval-region (point-min) (point-max)))
(defun lia-load-file ()
  "Carrega o arquivo do buffer atual no REPL, uma forma de topo por vez."
  (interactive)
  (save-buffer) (lia--ensure-repl) (lisp-load-file (buffer-file-name)))

(defun lia-compile-to-julia ()
  "Run `lia compile' on the current buffer's file."
  (interactive)
  (unless buffer-file-name (user-error "Buffer not associated to a file"))
  (save-buffer)
  (compile (format "%s compile %s" lia-program
                   (shell-quote-argument buffer-file-name))))

;;;; Keymap

(defvar lia-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map lisp-mode-shared-map)
    (define-key map (kbd "TAB") #'lia-latexsub-or-indent)
    (define-key map (kbd "C-c C-z") #'lia-repl)
    (define-key map (kbd "C-x C-e") #'lia-eval-last-sexp)
    (define-key map (kbd "C-M-x")   #'lia-eval-defun)
    (define-key map (kbd "C-c C-r") #'lia-eval-region)
    (define-key map (kbd "C-c C-b") #'lia-eval-buffer)
    (define-key map (kbd "C-c C-l") #'lia-load-file)
    (define-key map (kbd "C-c C-j") #'lia-compile-to-julia)
    map))

;;;; Major mode

(defvar lia-mode-syntax-table
  (let ((table (make-syntax-table lisp-mode-syntax-table)))
    ;; [..] são vetores e listas de parâmetros: delimitadores balanceados.
    (modify-syntax-entry ?\[ "(]" table)
    (modify-syntax-entry ?\] ")[" table)
    (modify-syntax-entry ?\{ "(}" table)
    (modify-syntax-entry ?\} "){" table)
    table)
  "Tabela de sintaxe do `lia-mode'.")

;;;###autoload
(define-derived-mode lia-mode lisp-mode "Lia"
  "Modo para código Lia."
  (setq-local inferior-lisp-buffer lia-repl-buffer-name)
  (setq-local comment-start ";")
  (setq-local lisp-indent-function #'lisp-indent-function)
  (font-lock-add-keywords nil lia-font-lock-keywords)
  (add-hook 'completion-at-point-functions #'lia-latex-capf nil t))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.lia\\'" . lia-mode))

(provide 'lia-mode)
;;; lia-mode.el ends here
