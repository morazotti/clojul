# data: estruturas de dados persistentes (cópia na escrita) e print-str.
#
# MVP: cada operação "mutadora" devolve uma nova coleção. A representação
# interna fica atrás de construtores e de conj/assoc/dissoc/disj/get/count,
# para poder trocar por HAMT/trie depois.

# ---- Symbol e Keyword -------------------------------------------------------

struct Sym
    ns::Union{Nothing,String}
    name::String
end

Sym(name::AbstractString) = begin
    i = findfirst('/', name)
    (i === nothing || name == "/" || i == 1 || i == lastindex(name)) ?
        Sym(nothing, String(name)) :
        Sym(String(name[1:prevind(name, i)]), String(name[nextind(name, i):end]))
end

Base.:(==)(a::Sym, b::Sym) = a.ns == b.ns && a.name == b.name
Base.isequal(a::Sym, b::Sym) = a == b
Base.hash(a::Sym, h::UInt) = hash(a.name, hash(a.ns, hash(:Sym, h)))

# Keywords são internadas: a mesma (ns, name) dá sempre o mesmo objeto,
# então igualdade e hash são por identidade.
struct Keyword
    ns::Union{Nothing,String}
    name::String
end

const KEYWORD_TABLE = Dict{Tuple{Union{Nothing,String},String},Keyword}()
const KEYWORD_LOCK = ReentrantLock()

function keyword(ns::Union{Nothing,AbstractString}, name::AbstractString)
    key = (ns === nothing ? nothing : String(ns), String(name))
    lock(KEYWORD_LOCK) do
        get!(() -> Keyword(key[1], key[2]), KEYWORD_TABLE, key)
    end
end

function keyword(name::AbstractString)
    s = Sym(name)
    keyword(s.ns, s.name)
end

Base.:(==)(a::Keyword, b::Keyword) = a === b
Base.isequal(a::Keyword, b::Keyword) = a === b
Base.hash(a::Keyword, h::UInt) = hash(a.name, hash(a.ns, hash(:Keyword, h)))

name(x::Union{Sym,Keyword}) = x.name
namespace(x::Union{Sym,Keyword}) = x.ns

# ---- Coleções ---------------------------------------------------------------

abstract type Coll end
abstract type Sequential <: Coll end

struct PList <: Sequential
    items::Vector{Any}
end

struct PVector <: Sequential
    items::Vector{Any}
end

# Mapa e conjunto guardam a ordem de inserção (impressão determinística).
struct PMap <: Coll
    ks::Vector{Any}
    d::Dict{Any,Any}
end

struct PSet <: Coll
    ks::Vector{Any}
    d::Dict{Any,Nothing}
end

list(xs...) = PList(Any[xs...])
vector(xs...) = PVector(Any[xs...])
vec(xs) = PVector(Any[xs...])

function hashmap(kvs...)
    iseven(length(kvs)) || throw(ArgumentError("hashmap requires an even number of arguments"))
    m = PMap(Any[], Dict{Any,Any}())
    for i in 1:2:length(kvs)
        _put!(m, kvs[i], kvs[i+1])
    end
    m
end

function hashset(xs...)
    s = PSet(Any[], Dict{Any,Nothing}())
    for x in xs
        _add!(s, x)
    end
    s
end

function _put!(m::PMap, k, v)
    haskey(m.d, k) || push!(m.ks, k)
    m.d[k] = v
    m
end

function _add!(s::PSet, x)
    haskey(s.d, x) || (push!(s.ks, x); s.d[x] = nothing)
    s
end

Base.copy(m::PMap) = PMap(copy(m.ks), copy(m.d))
Base.copy(s::PSet) = PSet(copy(s.ks), copy(s.d))

# ---- Interface de seq -------------------------------------------------------

Base.length(c::Sequential) = length(c.items)
Base.length(m::PMap) = length(m.ks)
Base.length(s::PSet) = length(s.ks)
Base.isempty(c::Coll) = length(c) == 0

Base.iterate(c::Sequential, st...) = iterate(c.items, st...)
Base.iterate(s::PSet, st...) = iterate(s.ks, st...)
function Base.iterate(m::PMap, i::Int=1)
    i > length(m.ks) && return nothing
    k = m.ks[i]
    (PVector(Any[k, m.d[k]]), i + 1)
end

Base.eltype(::Type{<:Coll}) = Any

count(c::Coll) = length(c)
count(::Nothing) = 0
count(s::AbstractString) = length(s)

nth(c::Sequential, i::Integer) = c.items[i + 1]
nth(c::Sequential, i::Integer, default) = 0 <= i < length(c) ? c.items[i + 1] : default
first(c::Coll) = isempty(c) ? nothing : Base.first(c)
first(::Nothing) = nothing

# ---- conj / assoc / dissoc / disj / get ------------------------------------

conj(::Nothing, x) = PList(Any[x])
conj(l::PList, x) = PList(Any[x; l.items])
conj(v::PVector, x) = PVector(Any[v.items; x])
conj(s::PSet, x) = _add!(copy(s), x)
function conj(m::PMap, e)
    k, v = e isa Pair ? (e.first, e.second) :
           e isa PVector && length(e) == 2 ? (e.items[1], e.items[2]) :
           throw(ArgumentError("conj on a map requires a [k v] pair"))
    _put!(copy(m), k, v)
end
conj(c::Coll, x, xs...) = conj(conj(c, x), xs...)

assoc(::Nothing, k, v) = assoc(PMap(Any[], Dict{Any,Any}()), k, v)
assoc(m::PMap, k, v) = _put!(copy(m), k, v)
function assoc(v::PVector, i::Integer, x)
    0 <= i <= length(v) || throw(BoundsError(v, i))
    items = copy(v.items)
    i == length(v) ? push!(items, x) : (items[i + 1] = x)
    PVector(items)
end
assoc(c, k, v, kvs...) = assoc(assoc(c, k, v), kvs...)

function dissoc(m::PMap, k)
    haskey(m.d, k) || return m
    d = copy(m.d)
    delete!(d, k)
    PMap(filter(x -> !isequal(x, k), m.ks), d)
end
dissoc(::Nothing, k) = nothing
dissoc(m, k, ks...) = dissoc(dissoc(m, k), ks...)

function disj(s::PSet, x)
    haskey(s.d, x) || return s
    d = copy(s.d)
    delete!(d, x)
    PSet(filter(y -> !isequal(y, x), s.ks), d)
end
disj(s::PSet, x, xs...) = disj(disj(s, x), xs...)

get(m::PMap, k, default=nothing) = Base.get(m.d, k, default)
get(s::PSet, k, default=nothing) = haskey(s.d, k) ? k : default
get(v::PVector, i, default=nothing) =
    i isa Integer && 0 <= i < length(v) ? v.items[i + 1] : default
get(::Nothing, k, default=nothing) = default

contains(m::PMap, k) = haskey(m.d, k)
contains(s::PSet, k) = haskey(s.d, k)
contains(v::PVector, i) = i isa Integer && 0 <= i < length(v)

keys(m::PMap) = PList(copy(m.ks))
vals(m::PMap) = PList(Any[m.d[k] for k in m.ks])

# ---- Igualdade e hash por valor --------------------------------------------

# Como em Clojure, listas e vetores com os mesmos elementos são iguais.
Base.:(==)(a::Sequential, b::Sequential) = isequal(a, b)
Base.:(==)(a::PMap, b::PMap) = isequal(a, b)
Base.:(==)(a::PSet, b::PSet) = isequal(a, b)
Base.isequal(a::Sequential, b::Sequential) =
    length(a) == length(b) && all(isequal(x, y) for (x, y) in zip(a.items, b.items))
Base.isequal(a::PMap, b::PMap) = length(a) == length(b) && isequal(a.d, b.d)
Base.isequal(a::PSet, b::PSet) = length(a) == length(b) && isequal(Base.keys(a.d), Base.keys(b.d))

Base.hash(c::Sequential, h::UInt) = hash(c.items, hash(:Sequential, h))
# mapa e conjunto: combinação independente da ordem
Base.hash(m::PMap, h::UInt) =
    hash(sum(hash(k, hash(v)) for (k, v) in m.d; init=UInt(0)), hash(:PMap, h))
Base.hash(s::PSet, h::UInt) =
    hash(sum(hash(k) for k in s.ks; init=UInt(0)), hash(:PSet, h))

# ---- print-str --------------------------------------------------------------

const CHAR_NAMES = Dict('\n' => "newline", ' ' => "space", '\t' => "tab",
                        '\r' => "return", '\b' => "backspace", '\f' => "formfeed")

function _print_string(io::IO, s::AbstractString)
    print(io, '"')
    for c in s
        c == '"'  ? print(io, "\\\"") :
        c == '\\' ? print(io, "\\\\") :
        c == '\n' ? print(io, "\\n") :
        c == '\t' ? print(io, "\\t") :
        c == '\r' ? print(io, "\\r") :
        c == '\b' ? print(io, "\\b") :
        c == '\f' ? print(io, "\\f") : print(io, c)
    end
    print(io, '"')
end

_qname(ns, name) = ns === nothing ? name : string(ns, "/", name)

# Limites de impressão vêm do contexto do IO (:clj_length, :clj_level) e a
# profundidade corrente em :clj_depth; ver `_print_ctx`.
_plimit(io::IO, k) = (v = Base.get(io, k, nothing); v isa Integer ? Int(v) : nothing)

function _child_io(io::IO)
    _plimit(io, :clj_level) === nothing && return io
    IOContext(io, :clj_depth => Base.get(io, :clj_depth, 0) + 1)
end

# Imprime os elementos de `xs` entre open/close com os limites do contexto.
# Consome no máximo `*print-length*` + 1 elementos de `xs`; `emit(io, x)`
# imprime um elemento. `sep` separa os elementos.
function _print_items(io::IO, open, close, xs, emit, sep=' ')
    lvl = _plimit(io, :clj_level)
    if lvl !== nothing && Base.get(io, :clj_depth, 0) >= lvl
        print(io, '#')
        return
    end
    n = _plimit(io, :clj_length)
    cio = _child_io(io)
    print(io, open)
    i = 0
    st = iterate(xs)
    while st !== nothing
        if n !== nothing && i >= n
            i > 0 && print(io, sep)
            print(io, "...")
            break
        end
        i > 0 && print(io, sep)
        emit(cio, st[1])
        i += 1
        st = iterate(xs, st[2])
    end
    print(io, close)
end

_print_seq(io::IO, open, close, xs) = _print_items(io, open, close, xs, print_str)

print_str(io::IO, ::Nothing) = print(io, "nil")
print_str(io::IO, x::Bool) = print(io, x)
print_str(io::IO, x::Integer) = print(io, x)
function print_str(io::IO, x::AbstractFloat)
    isnan(x) ? print(io, "##NaN") :
    isinf(x) ? print(io, x > 0 ? "##Inf" : "##-Inf") : print(io, x)
end
print_str(io::IO, c::Char) = print(io, '\\', Base.get(CHAR_NAMES, c, string(c)))
print_str(io::IO, s::AbstractString) = _print_string(io, s)
print_str(io::IO, x::Sym) = print(io, _qname(x.ns, x.name))
print_str(io::IO, x::Keyword) = print(io, ':', _qname(x.ns, x.name))
print_str(io::IO, l::PList) = _print_seq(io, '(', ')', l.items)
print_str(io::IO, v::PVector) = _print_seq(io, '[', ']', v.items)
print_str(io::IO, s::PSet) = _print_seq(io, "#{", '}', s.ks)
function print_str(io::IO, m::PMap)
    _print_items(io, '{', '}', m.ks, (cio, k) -> (print_str(cio, k); print(cio, ' '); print_str(cio, m.d[k])), ", ")
end
print_str(io::IO, x) = print(io, x)

# Valor da global `name` em `mod`, ou nothing. invokelatest: o binding pode ter
# sido criado/alterado por Core.eval nesta mesma chamada (world age).
_modvar(mod::Module, name::Symbol) =
    Base.invokelatest(() -> isdefined(mod, name) ? getglobal(mod, name) : nothing)

# Valor da var `name` (*print-length*/*print-level*) no namespace corrente.
_print_var(name::Symbol) = isassigned(CURRENT_NS) ? _modvar(current_ns().mod, name) : nothing

"IO com os limites de `*print-length*` e `*print-level*` do namespace corrente."
function _print_ctx(io::IO)
    n, l = _print_var(Symbol("*print-length*")), _print_var(Symbol("*print-level*"))
    n isa Integer || l isa Integer || return io
    IOContext(io, :clj_length => n, :clj_level => l, :clj_depth => 0)
end

print_str(x) = sprint(io -> print_str(_print_ctx(io), x))

Base.show(io::IO, x::Union{Sym,Keyword,Coll}) = print_str(io, x)
