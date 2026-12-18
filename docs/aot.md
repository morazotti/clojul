# Compilação AOT: `lia compile`

    lia compile src/main.lisp -o build/main.jl

Gera um módulo `.jl` por arquivo `.lisp` (a unidade é o arquivo; não há `ns`).
Sem `-o`, a saída fica ao lado da fonte (`main.jl`).

Para cada `.jl` gravado, imprime `compilado CAMINHO`; se nada precisou mudar,
`em dia CAMINHO`. O código de saída é 0 em sucesso, 1 em erro de compilação e
2 em argumentos inválidos (`-o` sem arquivo, argumento extra ou desconhecido).

## Usar o resultado

```julia
module App
    include("build/main.jl")   # faz o mesmo que `lia src/main.lisp`
end
```

O `.jl` produz o mesmo resultado que `lia src/main.lisp`, mas sem reler nem
recompilar o `.lisp`.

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

## Em pacotes Julia: `@include_lisp`

Um pacote Julia com dependência de Lia pode ter código em `.lisp`:

```julia
module LiaDemo
using Lia
@include_lisp "lisp/main.lisp"   # relativo a este arquivo
end
```

`Lia.include_lisp(mod, caminho)` é a forma em função (caminho relativo ao
diretório de trabalho). No nível de topo do módulo, o `.lisp` e os que ele
carrega por `(load ...)` são lidos, compilados e avaliados em `mod` durante a
precompilação; o resultado fica no cache e o pacote carregado não paga reader
nem compilador. Os `.lisp` entram como dependências da precompilação
(`include_dependency`): editar um deles refaz o cache. As macros definidas nos
`.lisp` valem entre eles, mas não para o código Julia do pacote. Exemplo:
`examples/lia-demo`.

## Extensões `.lia` e `.lisp`

`lia compile` aceita `.lia` e `.lisp`. Um nome sem extensão em `(load "x")`
resolve para `x.lia` antes de `x.lisp`. Se `x.lia` e `x.lisp` forem carregados
explicitamente no mesmo programa, os dois gerariam `x.jl`: evite ter os dois.
