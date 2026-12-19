;;; lia-complete.el --- Completion of Lia symbols and Julia functions -*- lexical-binding: t; -*-

;; `lia-symbol-capf' asks the server (op `complete', docs/server.md) for the
;; names that start with the symbol before point: special forms, macros,
;; names defined in the session, Lia core and Julia functions.  The request is
;; synchronous with a short timeout; the answers are cached by prefix and the
;; cache is dropped when an eval or load-file ends (`lia-complete-invalidate').
;; Without a live connection it does nothing (it never starts a server), so
;; only `lia-latex-capf' and `dabbrev-capf' (words of the buffer) are left.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'lia-common)
(require 'lia-client)

(defvar lia-repl--conn)

(defcustom lia-complete-timeout 0.3
  "Seconds to wait for the server's answer to a `complete' request."
  :type 'number :group 'lia)

(defcustom lia-complete-limit 200
  "Maximum number of candidates asked of the server."
  :type 'integer :group 'lia)

(defvar lia-complete--cache nil
  "Cons (CONN . TABLE): TABLE maps a prefix to its candidates (strings).")

(defun lia-complete-invalidate (&rest _)
  "Forgets the cached candidates (names may have been defined)."
  (setq lia-complete--cache nil))

(defun lia-complete--conn ()
  "The live connection for this buffer, or nil."
  (let ((c (or (and (boundp 'lia-repl--conn) lia-repl--conn) lia-client-current)))
    (and (lia-client-live-p c) c)))

(defun lia-complete--bounds ()
  "(BEG . END) of the Lia symbol before point, or nil.
-, !, ? and . are part of the name; a \\ token is left to `lia-latex-capf'."
  (let ((end (point))
        (beg (save-excursion (skip-chars-backward "^][ \t\n(){}\"'`,;") (point))))
    (and (< beg end)
         (not (string-match-p "\\\\" (buffer-substring-no-properties beg end)))
         (cons beg end))))

(defun lia-complete--candidates (conn prefix)
  "Candidates for PREFIX from CONN (cached); nil if the server does not answer."
  (unless (and lia-complete--cache (eq (car lia-complete--cache) conn))
    (setq lia-complete--cache (cons conn (make-hash-table :test #'equal))))
  (let ((table (cdr lia-complete--cache)))
    (pcase (gethash prefix table 'miss)
      ('miss
       (condition-case nil
           (let* ((resp (lia-client-request-sync
                         conn `((op . "complete") (prefix . ,prefix)
                                (limit . ,lia-complete-limit))
                         lia-complete-timeout))
                  (items (cl-some (lambda (r) (alist-get 'completions r)) resp))
                  (cands (mapcar (lambda (it)
                                   (propertize (alist-get 'candidate it)
                                               'lia-type (alist-get 'type it)))
                                 items)))
             (puthash prefix cands table)
             cands)
         (error nil)))
      (cands cands))))

(defun lia-complete--annotation (cand)
  (when-let* ((type (get-text-property 0 'lia-type cand)))
    (concat " " type)))

(defun lia-complete--kind (cand)
  (pcase (get-text-property 0 'lia-type cand)
    ("function" 'function)
    ("macro" 'macro)
    ("special-form" 'keyword)
    ("variable" 'variable)
    ("type" 'class)
    ("module" 'module)
    (_ nil)))

(defun lia-symbol-capf ()
  "`completion-at-point' function for Lia symbols and Julia functions."
  (when-let* ((conn (lia-complete--conn))
              (b (lia-complete--bounds))
              (cands (lia-complete--candidates
                      conn (buffer-substring-no-properties (car b) (cdr b)))))
    (list (car b) (cdr b) cands
          :exclusive 'no
          :annotation-function #'lia-complete--annotation
          :company-kind #'lia-complete--kind)))

(defun lia-complete-setup ()
  "Sets `completion-at-point-functions' (buffer-locally): LaTeX, symbols, dabbrev."
  (when (fboundp 'dabbrev-capf)
    (add-hook 'completion-at-point-functions #'dabbrev-capf 90 t))
  (add-hook 'completion-at-point-functions #'lia-symbol-capf 50 t)
  (add-hook 'completion-at-point-functions #'lia-latex-capf 10 t))

(provide 'lia-complete)
;;; lia-complete.el ends here
