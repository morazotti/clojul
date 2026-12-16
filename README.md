Este repositório é pra escrever clojure sobre o motor de Julia, da mesma maneira que Clojure roda na JVM e temos ClojureScript, que roda sobre js.

## REPL e linha de comando

```
bin/clojul                 # REPL (entrada multi-linha, histórico em ~/.clojul_history, *1 *2 *3 *e)
bin/clojul arquivo.clj     # executa o arquivo (erros: arquivo:linha[:coluna])
bin/clojul -e '(+ 1 2)'    # avalia uma expressão
bin/clojul -i arquivo.clj  # executa e entra no REPL
```

Sai com `:quit`, `(exit)` ou Ctrl-D. Para edição de linha com setas, use `rlwrap bin/clojul`.

Detalhes em [docs/repl.md](docs/repl.md).
