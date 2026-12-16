# Macros

Macros are functions called at compile time. They receive the **unevaluated**
forms and return the form that will be compiled in place of the call.

## defmacro

```clojure
(defmacro unless [c a b] (list 'if c b a))

(unless false 1 2)   ;=> 1
(unless true 1 2)    ;=> 2
```

Form: `(defmacro name [doc] [params] body...)`, also with multiple arities and
with `& rest`. The name must be a simple symbol.

- Arguments arrive as data (lists, symbols, numbers...), unevaluated.
- A macro can use another macro, and can be used inside `fn` and `let`.
- A local with the same name shadows the macro:
  `(let [unless (fn [a b c] :local)] (unless 1 2 3))` calls the local.
- Macros are **per namespace**: a macro defined in `user` does not exist after
  `(in-ns 'other)`.

## macroexpand-1 and macroexpand

```clojure
(defmacro unless2 [c a b] (list 'unless c a b))

(macroexpand-1 '(unless2 a b c))  ;=> (unless a b c)
(macroexpand   '(unless2 a b c))  ;=> (if a c b)
(macroexpand '(foo 1))            ;=> (foo 1)   ; not a macro: returned unchanged
```

`macroexpand-1` expands once; `macroexpand` repeats until the head of the form
is no longer a macro. Forms that are not macro calls come back as they are.
On the Julia API side, `Clojul.macroexpand_1(form, env)` and
`Clojul.macroexpand(form, env)` do the same.

## syntax-quote (`` ` ``)

Syntax-quote builds forms like a template. Inside it:

| Syntax | Effect |
|--------|--------|
| `~x`   | inserts the value of `x` |
| `~@xs` | inserts the elements of `xs` (splicing) |
| `x#`   | generated symbol, unique per syntax-quote |

```clojure
(defmacro my-do [& body] `(do ~@body))
(my-do 1 2 3)                   ;=> 3

`[1 ~(+ 1 1) ~@(list 3 4)]      ;=> [1 2 3 4]
`{:a ~(+ 1 1)}                  ;=> {:a 2}
`#{~(+ 1 1)}                    ;=> #{2}
```

`~` and `~@` work in lists, vectors, sets and maps. `~@` is only valid inside a
sequence (`` `~@(list 1) `` is an error).

### Name qualification

Symbols are qualified with the current namespace, and the qualified symbol
resolves to the global var:

```clojure
(def helper 1)
(defmacro refh [] `(helper))
(macroexpand-1 '(refh))         ;=> (user/helper)
```

Special forms (`if`, `let`, `do`...) and `&` are left as they are. A symbol
that does not exist is qualified with the current namespace all the same.

### Gensym: macros without capture

`x#` becomes a unique symbol (`x__N__auto__`); all occurrences of `x#` in the
same syntax-quote are the same symbol.

```clojure
(defmacro with-tmp [e] `(let [t# 10] (+ t# ~e)))
(let [t 1] (with-tmp t))        ;=> 11   ; the user's t is not captured
```

`(gensym)` and `(gensym "prefix")` generate unique symbols directly, for manual
use.

## Limitations

- Macros are per namespace; they are not resolved by qualified symbol
  (`ns/macro`).
- Nested syntax-quote is not expanded.
- `&form` and `&env` do not exist.
- `~@` accepts a non-sequence value (e.g. `` `(1 ~@5) ``) instead of raising an
  error, as Clojure would.
- `~x` outside syntax-quote raises a `clojure.core/unquote` error.
- `(macroexpand-1)` with no arguments, or of a macro called with the wrong
  arity, leaks a Julia `MethodError` instead of an `AnalyzerError`.
- `compile_string` with `defmacro` runs the macro body at compile time.
