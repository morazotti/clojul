module Clojul

include("data.jl")
include("reader.jl")
include("analyzer.jl")
include("emitter.jl")
include("core.jl")

export Sym, Keyword, keyword, PList, PVector, PMap, PSet,
       list, vector, hashmap, hashset, assoc, dissoc, disj,
       nth, print_str, read_form, read_string, read_all, ReaderError, WithMeta
# conj, get, first, count, keys, contains, vec colidem com Base: use Clojul.conj etc.

end # module
