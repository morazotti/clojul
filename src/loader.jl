# Resolução de código-fonte por extensão.
#
# - .cljl  Clojure sobre Julia (extensão própria; evita conflito com clj-kondo, CIDER etc.)
# - .cljc  código compartilhado; use #?(:cljl ... :default ...) para ramos próprios
# - .clj   ainda aceito (com aviso na CLI)
#
# Ordem de busca: .cljl, .cljc, .clj.

const SOURCE_EXTS = (".cljl", ".cljc", ".clj")

"""
    find_source(base; dirs=["."]) -> Union{String,Nothing}

Procura `base` (caminho relativo sem extensão, ou com extensão conhecida) em
`dirs`, tentando `.cljl`, depois `.cljc`, depois `.clj`.
"""
function find_source(base::AbstractString; dirs=["."])
    for d in dirs
        p = joinpath(d, base)
        isfile(p) && splitext(p)[2] in SOURCE_EXTS && return p
        for ext in SOURCE_EXTS
            isfile(p * ext) && return p * ext
        end
    end
    nothing
end

"Caminho relativo (sem extensão) de um namespace: `foo.bar-baz` -> `foo/bar_baz`."
ns_path(name::Sym) = join(replace.(split(print_str(name), '.'), '-' => '_'), '/')

"Arquivo-fonte do namespace `name` em `dirs` (ver `find_source`), ou `nothing`."
find_ns_source(name::Sym; dirs=["."]) = find_source(ns_path(name); dirs)

"Extensão `.clj` (aceita, mas não recomendada)?"
is_legacy_source(path::AbstractString) = lowercase(splitext(path)[2]) == ".clj"
