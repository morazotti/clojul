# Compiler

The compiler converts a form read by the [reader](reader.md) into a Julia `Expr`,
directly, with no intermediate tree. The language is Lisp-1 (functions and
variables in the same namespace, no `funcall`) with lexical scope, Julia's.

> Out of scope: dynamic scope, restarts and `values`. Functions such as `list`,
> `mapcar` and `reduce` come from the [core](core.md).

```julia
using Lia

env = new_env()                          # new module, with the core imported
eval_string("(defun dobro (x) (* 2 x)) (dobro 21)", env)   # => 42
eval_form(read_string("(+ 1 2)"), env)   # evaluates a form
compile_form(read_string("(+ 1 2)"), env)  # only the Expr: :(1 + 2)
macroexpand_form(form, env)              # expands the form's top-level macro
```

`eval_string` evaluates the forms **one at a time**, in order: a `defmacro` or
`defun` must be evaluated before the next form is compiled. Use the same `env`
across calls to keep definitions. Invalid-form errors are `CompileError`.

## Names

- kebab-case becomes snake_case in Julia: `meu-nome` is `meu_nome`.
- The user's name is kept in the generated code (no `#N` suffix); Julia's `let`
  provides lexical scope, so shadowing works:
  `(let ((x 1)) (let ((x 2)) x))` gives `2`.
- `a.b.c` is qualified access (`a.b.c` in Julia); so is `Mod:name`.
- `=`, `/=`, `eq`, `eql`, `equal` and `expt` become `==`, `!=`, `===`, `===`, `==` and `^`.
- `t` is `true` and `nil` is `nothing`.
- Only `nil` and `false` are falsy; any other value (including `0`) is truthy.
- Symbols starting with `@` are Julia macros: `(@time (f x))` calls `@time`.
- `(:k map)` and `(:k map default)` look up the key in a `Dict`:
  `(:b {:a 1} 0)` gives `0`.
- `#(...)` and `#nA(...)` become a vector and a matrix; `{...}` becomes a `Dict`.

## Forms

| Form | What it does |
|-------|-----------|
| `(quote x)` / `'x` | returns `x` unevaluated |
| `(if test then [else])` | conditional |
| `(progn f...)` | evaluates in order, returns the last |
| `(when test f...)`, `(unless test f...)` | `if` without else, with a body |
| `(and ...)`, `(or ...)`, `(not x)` | logical; `and`/`or` return the value, not just `t`/`nil` |
| `(cond (test f...)... (t f...))` | several tests; `(cond (x))` returns the value of `x` |
| `(let ((x 1) (y 2)) f...)` | **parallel** bindings: an init does not see the names of the same `let` |
| `(let* ((x 1) (y (+ x 1))) f...)` | sequential bindings |
| `(lambda (params) f...)` | anonymous function |
| `(defun name (params) [doc] f...)` | defines a global function |
| `(defmacro name (params) [doc] f...)` | defines a macro (see below) |
| `(defvar name [value])` | global; only defines if it does not exist yet |
| `(defparameter name [value])` | global; always redefines |
| `(setf place value ...)`, `(setq ...)` | assigns, accepts several pairs |
| `(dotimes (i n) f...)` | repeats with `i` from `0` to `n-1` |
| `(dolist (x seq) f...)` | iterates over `seq`; `nil` is the empty list |
| `(apply f a b seq)` | calls `f` with the arguments and the contents of `seq` |
| `(make-hash-table)` | `Dict()` |
| `(gethash key table [default])` | `get(table, key, default)`; without a default, `nil` |
| `(-> x (f a) g)` | `(g (f x a))`: `x` goes in as the first argument |
| `(->> x (f a) g)` | `(g (f a x))`: `x` goes in as the last argument |

`let`, `lambda`, `dotimes` and `dolist` create a new variable on each iteration
or call: a `lambda` created inside a loop captures that iteration's value, not a
shared variable.

### Parameter list

```lisp
(defun f (a &optional (b 10) &rest r) (tuple a b r))
(f 1)           ;=> (1, 10, ())
(f 1 2 3 4)     ;=> (1, 2, (3, 4))

(defun g (&key (b 2)) b)
(g)             ;=> 2
```

- `&optional (name default)`; without a default, the value is `nil`.
- `&rest name` must be the last parameter, and there can be only one.
- `&key` becomes a Julia keyword argument; see "Keyword arguments in calls" below.
- `(x::T)` declares a type: `(defun f ((:: x Int)) x)` (or `x::Int` already read by the reader).
- A repeated parameter name or a misplaced `&rest` is a `CompileError`.

### Keyword arguments in calls

`(f a b :k v ...)` compiles to `f(a, b; k=v)`, so `&key` functions and Julia
functions such as `sort` take keywords from Lisp:

```lisp
(g :b 5)                 ; g(b=5)
(sort #(3 1 2) :rev t)   ; => [3, 2, 1]
```

- The keyword section starts at the first literal keyword among the arguments and
  must run to the end of the call as `:k value` pairs. Otherwise (odd count, or a
  non-keyword in key position) the keywords stay ordinary `Symbol` values:
  `(h :a)` passes the symbol `:a`.
- To pass a keyword as a positional value, use `'a` (or put it after another
  positional argument with no pair); as the value of a kwarg it just works:
  `(h 1 :k :v)` is `h(1; k=:v)`.
- Core functions that read their own keywords (`reduce`, `make-array`...) keep
  receiving them as positional values; `sort` and `stable-sort` (core) accept `:rev` and `:by`.
- A `&rest` function is called like any other: `(rr 1 :a 2)` is `rr(1; a=2)` and fails
  with a `MethodError`; pass keywords as data with `'a` (`(rr 1 'a 2)`).

### setf

Accepted places:

```lisp
(setf x 10)                          ; variable
(setf (aref v 2) 9)                  ; v[2] = 9
(setf (gethash :a table) 1)         ; table[:a] = 1
(setf Mod:campo 3)                   ; qualified field
```

`aref` indices are Julia's, starting at 1. A `setf` inside a `defun`, `let` or
`lambda` on a global declared by `defvar`/`defparameter` assigns to the global:

```lisp
(defvar n 1)
(defun bump () (setf n (+ n 1)))
(bump) n         ;=> 2
```

## Broadcasting

`mapv` and `(map 'vector ...)` apply a function element by element, using
Julia's dot syntax:

```lisp
(mapv + #(1 2 3) #(10 20 30))        ;=> [11, 22, 33]    (+).(a, b)
(mapv sin x)                         ; sin.(x)
(map 'vector f a b)                  ; f.(a, b), same as (mapv f a b)
(mapv + #(1 2 3) 1)                  ;=> [2, 3, 4]       scalar is broadcast
(mapv + #(1 2) (mapv * #(3 4) #(5 6)))   ;=> [16, 26]
```

- The function can be an operator, a Julia function, a local or a `lambda`:
  `(mapv (lambda (x) (* x x)) #(1 2 3))`. `=` and `/=` stand for `==` and `!=`.
- Nested calls fuse into a single loop, as in Julia.
- Works with matrices: `(mapv + #2A((1 2) (3 4)) 1)` gives `[2 3; 4 5]`.
- Incompatible sizes give Julia's `DimensionMismatch`.
- Scalars only do not error: `(mapv + 1 2)` is `3`.
- `(map f coll)`, without `'vector`, is still Julia's `map`. Another result
  type, such as `(map 'list ...)`, is a `CompileError`; so is `(mapv f)` without
  a collection.

## Macros

`defmacro` defines a function called at compile time with the **unevaluated**
forms; what it returns is compiled in place of the call.

```lisp
(defmacro unless2 (c a b) `(if ,c ,b ,a))
(unless2 false 1 2)    ;=> 1
```

- Quasiquote: `` ` `` with `,` (inserts the value) and `,@` (inserts the elements
  of a list; `nil` inserts nothing). Nested quasiquotes are accepted.
- **Macros are not hygienic**, as in Common Lisp: the compiler renames nothing.
  For a temporary variable inside the macro, use `gensym`.
- A local with the same name shadows the macro.
- The macro body runs at definition time. Errors inside it only show up on
  expansion.
- `macroexpand_form(form, env)` expands the top-level macro until it is no longer
  a macro call.
- Calling a macro with the wrong number of arguments is a `CompileError`.

## Known limitations

- `(let ((t 1)) t)` ignores the binding of `t`: `t` is always `true`.
- `(+)` with no arguments fails: Julia has no `+()`.
- `,@` accepts a value that is not a list (`,@5` becomes the element `5`).
- `(map)` with no arguments leaks Julia's `MethodError` instead of `CompileError`.
