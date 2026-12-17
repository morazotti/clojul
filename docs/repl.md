# REPL e linha de comando

O executável `bin/clojul` abre o REPL ou executa código Clojure.

```
bin/clojul                  # REPL
bin/clojul arquivo.cljl [args...]   # executa o arquivo
bin/clojul -e '(+ 1 2)'     # avalia uma expressão e imprime o resultado
bin/clojul -i arquivo.cljl   # executa o arquivo e entra no REPL
bin/clojul -h               # ajuda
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

- O prompt mostra o namespace corrente (`user=> `).
- **Entrada multi-linha**: se a forma está incompleta (parênteses, colchetes ou
  strings abertos), o REPL continua lendo com o prompt `#_=> `.
- **Erros não encerram o REPL**: a mensagem é impressa e o prompt volta.
- **Saída**: `:quit`, `:q`, `(exit)`, `(quit)` ou Ctrl-D (linha vazia).
- **Histórico**: as entradas ficam em `~/.clojul_history` (últimas 500) e
  são carregadas na próxima sessão.
- **Edição de linha** (em terminal, embutida, sem `rlwrap`): setas esquerda/direita,
  Home/End, Ctrl-A/E (início/fim), Ctrl-K/U/W (apagar até o fim/início/palavra),
  cima/baixo (histórico), Ctrl-R (busca no histórico). Em entrada multi-linha o
  Enter dentro de uma forma aberta insere nova linha no editor (a linha seguinte
  fica alinhada ao prompt, sem o marcador `#_=>`), e as setas
  cima/baixo movem o cursor entre as linhas. Ctrl-C descarta a linha atual.
- **Sem terminal** (pipe, redirecionamento, testes): o REPL usa o laço simples
  linha a linha, com o prompt `#_=> ` de continuação e sem edição.

### Resultados anteriores

| Var  | Valor                                  |
|------|----------------------------------------|
| `*1` | resultado da última avaliação          |
| `*2` | o anterior a `*1`                      |
| `*3` | o anterior a `*2`                      |
| `*e` | o último erro                          |

```
user=> (+ 1 2)
3
user=> (* *1 10)
30
```

Uma avaliação com erro não altera `*1`; ela só atualiza `*e`.

## Executar arquivos

`bin/clojul arquivo.cljl` avalia as formas em ordem e para no primeiro erro,
com código de saída 1. Os argumentos após o arquivo ficam em
`*command-line-args*`.

Erros de leitura mostram `arquivo:linha:coluna`; erros de avaliação mostram
`arquivo:linha`, a linha onde a forma começa.

`-i` executa o arquivo e deixa as definições disponíveis no REPL que abre em
seguida.

## Códigos de saída

| Código | Quando                                         |
|--------|------------------------------------------------|
| 0      | sucesso                                        |
| 1      | erro ao executar arquivo ou ao avaliar `-e`    |
| 2      | uso incorreto (opção desconhecida, `-e` sem expressão) |

## Limitações

- Erros de avaliação não têm coluna, só a linha de início da forma (em arquivo).
- Os erros do REPL saem em stdout.
