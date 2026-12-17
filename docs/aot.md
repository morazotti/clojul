# Compilação AOT: `lia compile`

    lia compile src/main.lisp -o build/main.jl

Gera um módulo `.jl` por arquivo `.lisp` (a unidade é o arquivo; não há `ns`).
Sem `-o`, a saída fica ao lado da fonte (`main.jl`).

- Cada forma de topo é compilada em ordem e também avaliada num ambiente de
  trabalho, pois as formas seguintes dependem de `defmacro`/`defun`.
- A saída só tem Expr já emitidos: nada de reader nem compilador em tempo de
  execução. Basta `include("build/main.jl")` num módulo; ele faz `import Lia` e
  `Lia.import_core!`.
- `(load "arq")` de topo vira `include` do `.jl` de `arq`, compilado antes. Os
  `.jl` das dependências espelham o caminho relativo ao arquivo de entrada,
  sob o diretório de `-o`. Dependências fora do diretório da entrada dão erro.
- Um `(load ...)` que não está no topo (dentro de `defun`, `let`...) continua
  resolvido em tempo de execução, lendo o `.lisp`.
- Invalidação: o cabeçalho de cada `.jl` guarda o hash dos `.lisp` de que
  depende. Se nada mudou, `lia compile` não faz nada (`em dia`). Se algo mudou,
  o grafo é recompilado (as macros precisam do ambiente de trabalho), mas só
  se regrava o `.jl` cujo texto mudou.
- Erros saem como `arquivo:linha: mensagem`; ciclos de `load` são detectados.

## Limitações

- Um `(load ...)` fora do topo roda em execução com um ambiente novo: não vê as
  macros definidas nos arquivos compilados (elas só existem em tempo de
  compilação) e resolve o caminho pelo diretório de trabalho.
- Uma macro que embute no código um valor sem forma literal (função anônima,
  por exemplo) não sobrevive: o `.jl` guarda texto, e esse valor não se
  reconstrói. Use `lia arquivo.lisp` nesses casos.
