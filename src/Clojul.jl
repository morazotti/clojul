module Clojul

import REPL

include("data.jl")
include("reader.jl")
include("analyzer.jl")
include("emitter.jl")
include("fastpaths.jl")
include("loader.jl")
include("namespace.jl")
include("core.jl")
include("repl.jl")

export Sym, Keyword, keyword, PList, PVector, PMap, PSet,
       list, vector, hashmap, hashset, assoc, dissoc, disj,
       nth, print_str, read_form, read_string, read_all, ReaderError, WithMeta,
       analyze, Env, AnalyzerError, Binding, Node, Const, LocalRef, VarRef, Def, If, Do, Let,
       Loop, Recur, Fn, FnMethod, Invoke, VectorNode, MapNode, SetNode,
       emit, eval_form, macroexpand_1, macroexpand, new_namespace,
       PRange, range_, map_, filter_, reduce_, into, reduced, reduced_p,
       Namespace, create_ns, find_ns, current_ns, in_ns, reset_namespaces!, eval_string, compile_string
export repl, run_file, input_complete
# conj, get, first, count, keys, contains, vec colidem com Base: use Clojul.conj etc.

end # module
