# Tempo de início

O Prelude já é módulo do pacote (pré-compilado pelo Pkg). O que sobrava era o
primeiro uso do reader, do compilador, de `eval_form` e do REPL (TTFX).
`src/precompile.jl` roda um workload de [PrecompileTools] na pré-compilação do
pacote: lê e avalia um programa com `defvar`, `defun`, `defmacro`, `defstruct`,
`defmethod`, `let`, `cond`, hash, broadcasting, números e caracteres literais,
imprime os resultados e passa uma sessão curta (com forma incompleta e erro)
pelo laço `Lia.repl`.

O workload avalia num módulo do próprio pacote (`Lia.Warmup`): na
pré-compilação o Julia não deixa avaliar em `Module()` novo.

## Medição

`bench/startup_bench.sh [N]` (mediana de N=5 execuções, em ms, `julia
--startup-file=no`, Julia 1.13.2):

| caso                                  | antes   | depois |
|---------------------------------------|--------:|-------:|
| `using Lia`                           |  211 ms | 225 ms |
| primeiro `eval_string("(+ 1 2)")`     |  977 ms | 235 ms |
| `defun`/`let`/`cond`/`mapcar`         | 1482 ms | 262 ms |
| REPL (`Lia.repl`, 3 linhas por stdin) | 1329 ms | 295 ms |

O primeiro eval cai ~4× e o REPL ~4,5×; o custo de carregar o pacote não muda
(a pré-compilação passa de ~1 s para ~3 s, paga uma vez). Sysimage via
PackageCompiler não foi feito (opcional): o início já está perto do piso do
`using Lia`.

[PrecompileTools]: https://github.com/JuliaLang/PrecompileTools.jl
