module Clojul

# Migração para o dialeto Common Lisp (épico oou): por ora só o reader e o
# modelo de dados. O analyzer, o emitter, o core, o loader, o namespace e o
# REPL antigos (Clojure) ficam em src/ sem ser incluídos, até serem
# substituídos pelas issues seguintes.

include("data.jl")
include("reader.jl")

export read_form, read_string, read_all, ReaderError, print_str, kebab_to_snake

end # module
