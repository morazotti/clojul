# Reader and data model

The reader reads Lisp text (Common Lisp dialect, Lisp-1) and returns **forms**:
ordinary Julia values and `Expr`s, with no data-structure types of its own.
There are no persistent lists, vectors or maps.

```julia
using Lia

read_string("(+ 1 2)")     # the first form in the text
read_all("1 2 3")          # all the forms, in a vector
print_str(x)               # prints a form in the data model (reads back the same)
```

`read_string` reads one form; `read_all` reads all of them; `read_form` reads
from a reader with a position. Read errors (`ReaderError`) carry line and
column. Readers are case-sensitive and accept Unicode in symbols and strings.

## What each syntax becomes

| Text | Result |
|------|--------|
| `foo`, `a-b!`, `α`, `+`, `.+` | `Symbol` (the name is kept, including `-`) |
| `:alpha` | `QuoteNode(:alpha)`; when evaluated, the `Symbol` `:alpha` |
| `Plot:plot` | `Expr(:., :Plot, QuoteNode(:plot))`; `A:B:c` nests |
| `x::T` | `(:: x T)`; `::T` becomes `(:: T)`; a lone `::` is a symbol |
| `(f a b)` | `Expr(:list, :f, :a, :b)`; `()` is `Expr(:list)` |
| `#(1 2 3)` | `Vector{Any}` |
| `#2A((1 2) (3 4))` | `Array{Any,2}`, row by row; rows can be lists or `#( )` |
| `{:k 1 "a" 2}` | `Dict{Any,Any}`; keys are read as forms (`:k` becomes `QuoteNode`) |
| `#c(1 2)` | `Complex` |
| `#xFF`, `#b101`, `#o17` | integers in base 16, 2 and 8 |
| `#\a`, `#\Space` | `Char` |
| `#'f` | `f` (Lisp-1: `#'f` is the same as `f`) |
| `nil`, `true`, `false` | `nothing`, `true`, `false` |
| `"text"` | `String` |
| `@time`, `@inbounds` | ordinary symbol; the reader does not interpret Julia macros |

There is no `[ ]`: use `#( )` for vectors; `[` and `]` give a `ReaderError`.

### Quote and quasiquote

| Text | Form |
|------|------|
| `'x` | `Expr(:quote, x)` |
| `` `x `` | `Expr(:quasiquote, x)` |
| `,x` | `Expr(:unquote, x)` |
| `,@x` | `Expr(:unquote_splice, x)` |

The comma is **not** whitespace.

### Numbers

Integers become `Int` (or `BigInt` if they do not fit); `1.5`, `.5`, `1e3` become
`Float64`; `1.5f0` becomes `Float32`. An out-of-range value (`1e400`) is a
`ReaderError`. A token that looks like a number but is not (`1+`, `1e`) is read
as a symbol.

### Characters

`#\a` reads a character. The names (case-insensitive) are `Space`, `Newline`,
`Tab`, `Return`, `Page`, `Rubout` and `Nul`; `#\uXXXX` reads by code point.

### Strings

Accepted escapes: `\n`, `\t`, `\r`, `\0`, `\"`, `\\` and `\uXXXX`.

### Comments

`;` runs to the end of the line. `#| ... |#` is a block comment and can be
nested.

### What does not exist

Only the `#` dispatches above exist. Clojure's `#{}`, `#_`, `#?`, `#(` as an
anonymous function, `^`, the `@` deref, `~` and `~@` do not exist; `#p` is
left out. All of them give a `ReaderError`. (`#+` and `#-` do exist: see
`Lia.FEATURES`.)

### `#.` (read-eval)

`#.expr` evaluates `expr` while reading and the value is the form read:
`#.(+ 1 2)` reads as `3`. It is gated by `Lia.READ_EVAL` (`*read-eval*`): on in the
REPL and in `-e`, off when running or loading files and in AOT, because it runs
code while reading, which is dangerous with third-party sources. With it off, `#.`
is a `ReaderError` with line and column. `lia --read-eval` / `lia --no-read-eval`
force it on or off everywhere, files included; loading a file never turns it on by
itself.

## kebab-case and snake_case

The reader keeps `-` in names (`meu-nome` is the symbol `Symbol("meu-nome")`).
Whoever generates Julia code converts with `kebab_to_snake`, which turns `-` into
`_` only between alphanumeric characters:

```julia
kebab_to_snake(Symbol("meu-nome"))   # :meu_nome
```

Prefer kebab-case in Lisp and avoid `snake_case`.
