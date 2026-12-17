module Lia

# Migração para o dialeto Common Lisp (épico oou): por ora o reader, o modelo
# de dados, o compilador (forma -> Expr) e o core (Prelude). O loader, o
# namespace e o REPL antigos (Clojure) ficam em src/ sem ser incluídos, até
# serem substituídos pelas issues seguintes.

include("data.jl")
include("reader.jl")
include("compiler.jl")
include("types.jl")
include("core.jl")
include("loader.jl")
include("aot.jl")
include("repl.jl")

"Importa o core (Prelude) em `mod`: as funções de CL com nome em snake_case."
function import_core!(mod::Module)
    Core.eval(mod, :(const __core__ = $Prelude))
    Core.eval(mod, Expr(:import, Expr(:(:), Expr(:., :., :__core__),
                                      (Expr(:., n) for n in Prelude.core_names())...)))
    mod
end

include("precompile.jl")
"""
    include_lisp(mod::Module, path)

Carrega o `.lisp` `path` em `mod` compilando-o antes (AOT, como `lia compile`, mas
em memória), avaliando cada forma em `mod`: a compilação e a avaliação ocorrem
uma vez, na precompilação, e não ao carregar o pacote. Chamado no nível de topo de
um pacote, o resultado entra no cache da precompilação; os `.lisp` (e os que eles carregam por
`(load ...)`) viram dependências da precompilação (`include_dependency`).
`path` relativo vale a partir do diretório de trabalho; em pacotes use
`@include_lisp`, relativo ao arquivo-fonte.
"""
function include_lisp(mod::Module, path::AbstractString)
    src = find_source(path; dirs=["."])
    src === nothing && throw(CompileError("include_lisp: arquivo não encontrado: $path"))
    _, srcs = try
        compile_inline(src, mod)
    catch e
        e isa FileError && throw(CompileError(string(e.where_, ": ", error_message(e.inner))))
        rethrow()
    end
    for s in srcs
        Base.include_dependency(s)
    end
    nothing
end

"""
    @include_lisp "x.lisp"

`include_lisp(@__MODULE__, ...)` com o caminho relativo ao arquivo que contém a
chamada. Use no nível de topo de um módulo de um pacote Julia que dependa de Lia.
"""
macro include_lisp(path)
    dir = dirname(String(__source__.file))
    path isa AbstractString || throw(ArgumentError("@include_lisp: esperava um caminho literal"))
    Expr(:call, GlobalRef(@__MODULE__, :include_lisp), __module__, joinpath(dir, path))
end

export UndefinedSymbolError, ModuleLoadError, read_form, read_string, read_all, ReaderError, print_str, kebab_to_snake,
       compile_form, julia_type, parse_declarations, eval_form, load_string, load_file, find_source, eval_string, macroexpand_form,
       new_env, CEnv, compile_lisp, include_lisp, @include_lisp, CompileError, import_core!

end # module
