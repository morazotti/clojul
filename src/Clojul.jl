module Clojul

# Migração para o dialeto Common Lisp (épico oou): por ora só o reader e o
# modelo de dados e o compilador (forma -> Expr). O core, o loader, o namespace
# e o REPL antigos (Clojure) ficam em src/ sem ser incluídos, até serem
# substituídos pelas issues seguintes.

include("data.jl")
include("reader.jl")
include("compiler.jl")
include("loader.jl")
include("repl.jl")

export read_form, read_string, read_all, ReaderError, print_str, kebab_to_snake,
       compile_form, eval_form, load_string, load_file, find_source, eval_string, macroexpand_form, new_env, CEnv, CompileError

end # module
