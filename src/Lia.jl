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

export UndefinedSymbolError, ModuleLoadError, read_form, read_string, read_all, ReaderError, print_str, kebab_to_snake,
       compile_form, julia_type, parse_declarations, eval_form, load_string, load_file, find_source, eval_string, macroexpand_form,
       new_env, CEnv, compile_lisp, CompileError, import_core!

end # module
