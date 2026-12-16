# REPL and command line

The `bin/clojul` executable opens the REPL or runs Clojure code.

```
bin/clojul                  # REPL
bin/clojul arquivo.cljl [args...]   # runs the file
bin/clojul -e '(+ 1 2)'     # evaluates an expression and prints the result
bin/clojul -i arquivo.cljl   # runs the file and enters the REPL
bin/clojul -h               # help
```

## REPL

```
user=> (defn dobro [x] (* 2 x))
user=> (dobro 21)
42
user=> (+ 1
#_=>    2)
3
```

- The prompt shows the current namespace (`user=> `).
- **Multi-line input**: if the form is incomplete (open parentheses, brackets or
  strings), the REPL keeps reading with the `#_=> ` prompt.
- **Errors do not end the REPL**: the message is printed and the prompt returns.
- **Exit**: `:quit`, `:q`, `(exit)`, `(quit)` or Ctrl-D.
- **History**: entries are kept in `~/.clojul_history` (last 500).
- **Arrow keys and line editing**: the REPL does not provide them; use
  `rlwrap bin/clojul`.

### Previous results

| Var  | Value                                  |
|------|----------------------------------------|
| `*1` | result of the last evaluation          |
| `*2` | the one before `*1`                    |
| `*3` | the one before `*2`                    |
| `*e` | the last error                         |

```
user=> (+ 1 2)
3
user=> (* *1 10)
30
```

An evaluation that fails does not change `*1`; it only updates `*e`.

## Running files

`bin/clojul arquivo.cljl` evaluates the forms in order and stops at the first
error, with exit code 1. The arguments after the file are in
`*command-line-args*`.

Read errors show `arquivo:linha:coluna`; evaluation errors show
`arquivo:linha`, the line where the form starts.

`-i` runs the file and leaves its definitions available in the REPL that opens
afterwards.

## Exit codes

| Code | When                                           |
|------|------------------------------------------------|
| 0    | success                                        |
| 1    | error running a file or evaluating `-e`        |
| 2    | incorrect usage (unknown option, `-e` without an expression) |

## Limitations

- Evaluation errors have no column, only the line where the form starts (in a
  file).
- REPL errors go to stdout.
