;;; lia-common.el --- Shared by lia-mode, lia-repl and lia-client -*- lexical-binding: t; -*-

;; The `lia' group, `lia-program' and LaTeX->Unicode (\alpha<TAB> -> α) with
;; the table of julia-mode (`julia-mode-latexsubs').  julia-mode is optional:
;; without it TAB only indents, and `lia-latexsub-fallback-function' can
;; supply another completion source.

;;; Code:

(require 'subr-x)
(require 'julia-mode-latexsubs nil t)

(defvar julia-mode-latexsubs)

(defgroup lia nil
  "Lia, a Lisp on Julia."
  :group 'languages)

(defcustom lia-program "lia"
  "The `lia' executable (bin/lia on the PATH, or a full path)."
  :type 'string :group 'lia)

(defcustom lia-latexsub-fallback-function nil
  "Function called (no arguments) when there is no julia-mode LaTeX table.
It should try to complete the \\name before point and return non-nil if it did."
  :type '(choice (const nil) function) :group 'lia)

(defun lia-latex-table ()
  "The table \\name -> symbol of julia-mode, or nil without julia-mode."
  (and (boundp 'julia-mode-latexsubs) (hash-table-p julia-mode-latexsubs)
       julia-mode-latexsubs))

(defun lia-latex-start (&optional limit)
  "Start of the \\... token that ends at point (not before LIMIT), or nil.
The token is as in `latex_completions' of src/repl.jl."
  (save-excursion
    (when (re-search-backward "\\\\[^][ \t\n(){}\"'`,;\\]*\\=" limit t)
      (match-beginning 0))))

(defun lia-latexsub (&optional limit complete-name)
  "Replaces the \\name before point by its symbol.
An exact name (\\alpha) or a prefix with one completion is replaced; a prefix
with several completions offers them (`completion-in-region').  Without the
julia-mode table, calls `lia-latexsub-fallback-function'.  Returns non-nil if
there was a \\ token and something was done.
With COMPLETE-NAME, a prefix with one completion only completes the name
(\\varepsilo -> \\varepsilon; another call gives ε), as the terminal REPL does."
  (interactive)
  (let ((table (lia-latex-table))
        (beg (lia-latex-start limit)))
    (cond
     ((null beg) nil)
     ((null table)
      (and lia-latexsub-fallback-function (funcall lia-latexsub-fallback-function)))
     (t
      (let* ((tok (buffer-substring-no-properties beg (point)))
             (sym (gethash tok table))
             (cands (and (not sym) (all-completions tok table))))
        (cond (sym (delete-region beg (point)) (insert sym) t)
              ((null cands) nil)
              ((null (cdr cands))
               (delete-region beg (point))
               (insert (if complete-name (car cands) (gethash (car cands) table)))
               t)
              (t (let ((completion-extra-properties
                        (list :annotation-function
                              (lambda (s) (concat " " (gethash s table))))))
                   (completion-in-region beg (point) table))
                 t)))))))

(defun lia-latex-capf ()
  "`completion-at-point' function for LaTeX \\names."
  (when-let* ((table (lia-latex-table))
              (beg (lia-latex-start (line-beginning-position))))
    (list beg (point) table
          :exclusive 'no
          :annotation-function (lambda (s) (concat " " (gethash s table)))
          :exit-function
          (lambda (s status)
            (when (memq status '(finished sole))
              (when-let* ((u (gethash s table)))
                (delete-region (- (point) (length s)) (point))
                (insert u)))))))

(provide 'lia-common)
;;; lia-common.el ends here
