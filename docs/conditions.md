# Conditions and restarts

Lia has a condition system in the style of Common Lisp's. A **condition** is a
Julia exception: `error`, `warn` and `signal` raise them, `handler-case` and
`handler-bind` catch them, and restarts let a handler pick how the program
goes on.

## Signalling

```lisp
(error "bad value: ~a" 42)                 ; a format string, as in format
(error 'negative-input :value -3)          ; a condition type, with slot values
(warn "careful")                           ; a warning; returns nil if not handled
(signal 'negative-input :value 1)          ; handlers run; returns nil if none unwinds
```

An unhandled `error` ends the form (in the REPL, it prints the message and the
restarts that were available). An unhandled `warn` prints the warning.

## handler-case

`(handler-case body (type (var) forms...)...)` runs `body`; if a condition of
one of the types is raised, the stack unwinds to the `handler-case` and the
first matching clause runs. `(var)` can be `()` when the condition is unused.

```lisp
(handler-case (error "bad value: ~a" 42)
  (error (e) (format nil "caught: ~a" e)))      ;=> "caught: bad value: 42"
(handler-case (div 1 0) (division-by-zero () :div0))   ;=> :div0
(handler-case (aref #(1 2) 5) (index-error () :oob))   ;=> :oob
```

A clause type is a condition name, `(or type...)`, `t`, or the name of a Julia
exception (`DivideError`). Julia's errors map to the Common Lisp names:

| Julia | Condition |
|-------|-----------|
| `error("...")`, `(error "...")` | `simple-error` (an `error`) |
| `MethodError`, `TypeError` | `type-error` |
| `DivideError` | `division-by-zero` (an `arithmetic-error`) |
| `OverflowError`, `DomainError`, `InexactError` | `arithmetic-error` |
| `BoundsError` | `index-error` |
| `KeyError` | `cell-error` |
| undefined symbol | `unbound-variable` |
| `CompileError` | `program-error` |
| `StackOverflowError`, `OutOfMemoryError` | `storage-condition` |
| `SystemError`, `IOError` | `file-error` |

The types also include `condition`, `serious-condition`, `warning`,
`simple-warning`, `control-error` and `end-of-file`, with the usual
hierarchy (`division-by-zero` is an `arithmetic-error`, an `error`, a
`serious-condition`, a `condition`). A condition that matches no clause is
raised again.

Also:

- `(ignore-errors body...)` returns `nil` if an error is raised.
- `(unwind-protect body cleanup...)` runs the cleanup forms however the body
  ends, including `return-from` and errors.
- `(assert test)` raises `assertion failed: TEST`; `(assert test () "fmt"
  args...)` uses your message. The places list is accepted and ignored.

## define-condition

```lisp
(define-condition negative-input (error)
  ((value :initarg :value :reader neg-value))
  (:report "negative input"))

(handler-case (error 'negative-input :value -3)
  (negative-input (c) (neg-value c)))            ;=> -3
```

`(define-condition name (parents...) (slots...) options...)`. A slot is a name
or `(name :initform v :type T :reader f :accessor f :initarg :name)`; the
`:initarg` can only be the slot's own name. The options are `(:report
"string")` or `(:report (lambda (c stream) ...))`, and `(:documentation s)`.
It also defines `make-NAME`, `NAME-p` and the accessors `NAME-SLOT`. A
condition with no parents is a plain `condition`.

## handler-bind and restarts

`handler-bind` runs a handler **where the condition was signalled**, without
unwinding, so the handler can invoke a restart that the code below it set up.

```lisp
(defun safe-sqrt (x)
  (restart-case (if (< x 0) (error 'negative-input :value x) (sqrt x))
    (use-value (v) v)))

(handler-bind ((negative-input (lambda (c) (invoke-restart 'use-value 0.0))))
  (safe-sqrt -4.0))                              ;=> 0.0
(handler-bind ((negative-input (lambda (c) (use-value 1.0))))
  (safe-sqrt -4.0))                              ;=> 1.0
```

| Form | What it does |
|------|--------------|
| `(handler-bind ((type fn)...) body...)` | `fn` receives the condition; if it returns, the next handler is tried |
| `(restart-case body (name (params) forms...)...)` | makes restarts available while `body` runs |
| `(with-simple-restart (name "fmt" args...) body...)` | a restart that makes the form return `nil` |
| `(invoke-restart 'name args...)` | runs the restart; its arguments bind the restart's parameters |
| `(compute-restarts)`, `(find-restart 'name)`, `(restart-name r)` | the active restarts, one by name, and a restart's name |
| `(continue)`, `(use-value v)`, `(store-value v)`, `(muffle-warning)`, `(abort)` | invoke the restart of that name; `nil` if it is not active (`abort` is an error) |

A restart clause also takes `:report`, `:test` and `:interactive` options
before its body. `(handler-bind ((warning (lambda (w) (muffle-warning)))) (warn
"careful"))` silences the warning.

## Limits

- `handler-bind` handlers only see conditions signalled with `error`, `warn`
  and `signal`. A native Julia exception (`(div 1 0)`, a `BoundsError`) skips
  them and is caught by `handler-case` alone.
- Handlers and restarts belong to a task: code run with `Threads.@spawn` does
  not see the parent's handlers or restarts. An error in a task reaches the
  parent only when the task is fetched.
- Restarts are not offered for interactive choice: the REPL lists them when
  an error is unhandled, but there is no debugger prompt.
- `define-condition` has no `:default-initargs` (a `CompileError`) and there
  is no `make-condition`; use `make-NAME`.
