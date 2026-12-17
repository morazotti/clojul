# Loader, REPL e linha de comando

O executável `bin/clojul` abre o REPL ou executa código Lisp. O código-fonte usa
a extensão **`.lisp`**.

```
bin/clojul                    # REPL
bin/clojul arquivo.lisp [args...]   # executa o arquivo
bin/clojul -e '(+ 1 2)'       # avalia as formas e imprime cada resultado
bin/clojul -i arquivo.lisp    # executa o arquivo e entra no REPL
bin/clojul -h                 # ajuda
```

## Loader: uma forma de topo por vez

O loader lê, compila e avalia **uma forma de topo por vez**, nesta ordem. Isso é
necessário por causa do *World Age* do Julia: um `defmacro` ou `defun` só existe
para o código compilado depois de avaliado. Assim, num mesmo arquivo uma macro
definida numa forma já pode ser usada na seguinte.

```julia
using Clojul

env = new_env()
load_string("(defmacro twice (x) `(progn ,x ,x)) (twice (println 1))", env)
load_file("programa.lisp", env)    # true se rodou até o fim
find_source("lib/util")            # "lib/util.lisp" ou nothing
```

- `load_string(src, env)` avalia as formas de `src` e devolve o valor da última.
  A leitura também é incremental: uma forma boa antes de um erro de leitura já foi
  avaliada.
- `load_file(path, env; err)` roda um arquivo; para na primeira falha, imprime a
  posição em `err` e devolve `false`.
- `find_source(base; dirs)` procura `base` (com ou sem `.lisp`) em `dirs`.

Erros de leitura mostram `arquivo:linha:coluna`; erros de compilação e de
execução mostram `arquivo:linha`, a linha onde a forma começa (sem contar
comentários antes dela).

## REPL

```
clojul> (defun dobro (x) (* 2 x))
dobro
clojul> (dobro 21)
42
clojul> (+ 1
   ...>    2)
3
```

- **Entrada multi-linha**: se a forma está incompleta (parêntese, string ou `#|`
  abertos), o REPL continua lendo com o prompt `   ...> `.
- **Erros não encerram o REPL**: a mensagem é impressa e o prompt volta.
- **Saída**: `:quit`, `:q`, `(exit)`, `(quit)` ou Ctrl-D.
- **Histórico**: `~/.clojul_history` (últimas 500 entradas).
- **Edição de linha** (em terminal, embutida, sem `rlwrap`): setas, Home/End,
  Ctrl-A/E/K/U/W, cima/baixo e Ctrl-R. Ctrl-C descarta a linha.
- **Sem terminal** (pipe, testes): laço simples linha a linha, sem edição.

### Símbolos Unicode com Tab

`\alpha` seguido de Tab vira `α`, como no REPL do Julia; vale o mesmo para
qualquer nome de `REPL.REPLCompletions.latex_symbols` (`\beta`, `\sum`, `\pi`,
`\le`, subscritos como `\_1`...) e para emoji (`\:smile:`). Com um prefixo
ambíguo (`\alph`), Tab lista os nomes possíveis. O reader aceita Unicode em
símbolos, então dá para escrever `(let ((α 2)) (* α 3))`.

A função pura é `Clojul.latex_completions(texto_antes_do_cursor)`, que devolve
`(candidatos, token)`; o REPL a usa por um `CompletionProvider` do `LineEdit`.
O Tab só completa `\nomes`; não completa símbolos Lisp.

### Resultados anteriores

| Var  | Valor                                  |
|------|----------------------------------------|
| `*1` | resultado da última avaliação          |
| `*2` | o anterior a `*1`                      |
| `*3` | o anterior a `*2`                      |
| `*e` | o último erro (a exceção Julia)        |

Uma avaliação com erro não altera `*1`; ela só atualiza `*e`. Estas variáveis,
como tudo que o REPL define, vivem no módulo do ambiente global (`user_env()`).

## Executar arquivos

`bin/clojul arquivo.lisp` avalia as formas em ordem e para no primeiro erro, com
código de saída 1. Os argumentos após o arquivo ficam em `*command-line-args*`
(vetor de strings). `-i` executa o arquivo e deixa as definições disponíveis no
REPL que abre em seguida.

## Códigos de saída

| Código | Quando                                         |
|--------|------------------------------------------------|
| 0      | sucesso                                        |
| 1      | erro ao executar arquivo ou ao avaliar `-e`    |
| 2      | uso incorreto (opção desconhecida, `-e` sem expressão) |

## Limitações

- Erros de compilação e de execução não têm coluna, só a linha de início da forma.
- Os erros do REPL saem em stdout; no REPL o `*print-length*` não existe mais
  (a impressão de coleções grandes volta com o core).
- O nome do executável e do histórico seguem `clojul` até a renomeação do pacote
  (issue .10).
