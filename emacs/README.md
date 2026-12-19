# lia-mode (Emacs)

`lia-mode.el`: major mode derived from `lisp-mode` for `.lia` files.

```elisp
(add-to-list 'load-path "/path/to/lia.jl/emacs")
(require 'lia-mode)
```

- Font-lock, indentation (`defn`, `defmethod`, `defgeneric`, `defstruct`, `declaim`, ...)
  and `[..]` as balanced brackets.
- Evaluation through the client of `lia --server` (`lia-repl.el`, `lia-client.el`):
  `C-c C-z` shows `*lia-repl*` (starting the server if needed), `C-x C-e`, `C-M-x`,
  `C-c C-r`, `C-c C-b`, `C-c C-l` (`load-file`) send code to it; `C-c C-j` runs `lia compile`.
- LaTeX to Unicode (`lia-common.el`): `\alpha<TAB>` becomes `α` in `lia-mode` and in
  `*lia-repl*`, and as `completion-at-point`. It uses the table of `julia-mode`
  (`julia-mode-latexsubs`), which is optional; without it TAB only indents
  (see `lia-latexsub-fallback-function`).
- Completion (`lia-complete.el`), in `lia-mode` and in `*lia-repl*`: `completion-at-point`
  (`C-M-i`, or TAB when it has nothing to indent) offers, in this order, LaTeX names
  (`\alp` → `\alpha`), Lia symbols and Julia functions, then `dabbrev-capf` (words of the buffer).
  Lia symbols come from the op `complete` of the server (`sqr` → `sqrt`, plus what you defined in
  the session). In the name, `-`, `!`, `?` and `.` are part of the symbol, and names come in Lia
  spelling (`zzq-foo`, not `zzq_foo`). Each candidate is annotated with its kind (function,
  macro, special-form, variable, type, module), which `company` also shows as an icon.
  Answers are cached by prefix, and the cache is dropped when an eval or `load-file` ends, so a
  new `defn` is offered right away. Without a connection only LaTeX and buffer words are offered:
  completion never starts the server nor waits for it.
  Settings: `lia-complete-timeout` (seconds waited for the server, default 0.3) and
  `lia-complete-limit` (candidates asked, default 200).
  TAB in `lia-mode` first tries `\name` → Unicode, then `indent-for-tab-command`, so
  `tab-always-indent` (`complete`) makes it complete when the line is already indented.
- `.lisp` files stay out of `lia-mode` unless `lia-mode-handle-lisp-files` is set.

Tests: `emacs -Q --batch -L emacs -L <julia-mode dir> -l emacs/lia-mode-test.el -l emacs/lia-repl-test.el -l emacs/lia-complete-test.el -f ert-run-tests-batch-and-exit`

Against a real server (needs julia): `emacs -Q --batch -L emacs -L <julia-mode dir> -l emacs/lia-complete-real-test.el -f ert-run-tests-batch-and-exit`
