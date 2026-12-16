# fastpaths: range nativo e map/filter/reduce/into/count tipo-estáveis.
#
# (range n) devolve um PRange sobre UnitRange/StepRange (sem alocar elementos).
# map_/filter_ devolvem objetos preguiçosos (MapSeq/FilterSeq) que não têm
# células: iterá-los (reduce_, into, count, impressão) percorre a fonte num
# laço único, especializado no tipo da fonte e da função.
# Diferença consciente de Clojure: o resultado preguiçoso não é memoizado, então
# iterá-lo duas vezes reexecuta f/pred (só observável com efeitos colaterais).
# Os nomes terminam em _ para não colidir com Base (map, filter, reduce, range).

_truthy(x) = !(x === nothing || x === false)

# ---- tipos ------------------------------------------------------------------

struct PRange{R<:AbstractRange} <: Coll
    r::R
end

abstract type FastSeq <: Coll end

struct MapSeq{F,S<:Tuple} <: FastSeq
    f::F
    srcs::S
end

struct FilterSeq{F,S} <: FastSeq
    pred::F
    src::S
end

const AnySeq = Union{Sequential,PRange,FastSeq}

struct Reduced{T}
    val::T
end
reduced(x) = Reduced(x)
reduced_p(x) = x isa Reduced

# ---- range ------------------------------------------------------------------

range_(end_::Real) = PRange(_mkrange(zero(end_), oneunit(end_), end_))
range_(start::Real, end_::Real) = PRange(_mkrange(start, oneunit(start), end_))
range_(start::Real, end_::Real, step::Real) = PRange(_mkrange(start, step, end_))

function _mkrange(a, s, b)
    iszero(s) && throw(ArgumentError("range with step 0 would be infinite"))
    # Clojure exclui o fim: ajusta o limite para o último valor < b (ou > b)
    if a isa Integer && s isa Integer && b isa Integer
        s == 1 ? (a:(b - 1)) : s > 0 ? (a:s:(b - 1)) : (a:s:(b + 1))
    else
        n = max(0, ceil(Int, (b - a) / s))
        n == 0 ? (a:s:(a - s)) : StepRangeLen(a, s, n)
    end
end

Base.length(r::PRange) = length(r.r)
Base.iterate(r::PRange, st...) = iterate(r.r, st...)
Base.isempty(r::PRange) = isempty(r.r)
nth(r::PRange, i::Integer) = r.r[i + 1]
nth(r::PRange, i::Integer, default) = 0 <= i < length(r) ? r.r[i + 1] : default

# ---- lazies: iteração, comprimento ------------------------------------------

_src(::Nothing) = ()
_src(x::Union{Coll,AbstractString,AbstractRange,Tuple}) = x
_src(x) = throw(ArgumentError("Don't know how to create a seq from: " * print_str(x)))

Base.iterate(s::FilterSeq) = _filter_next(s, iterate(s.src))
Base.iterate(s::FilterSeq, st) = _filter_next(s, iterate(s.src, st))
function _filter_next(s::FilterSeq, it)
    while it !== nothing
        x, st = it
        _truthy(s.pred(x)) && return (x, st)
        it = iterate(s.src, st)
    end
    nothing
end

Base.iterate(s::MapSeq{F,Tuple{A}}) where {F,A} = _map1(s, iterate(s.srcs[1]))
Base.iterate(s::MapSeq{F,Tuple{A}}, st) where {F,A} = _map1(s, iterate(s.srcs[1], st))
_map1(s, it) = it === nothing ? nothing : (s.f(it[1]), it[2])

# n fontes: pára na mais curta
function Base.iterate(s::MapSeq, sts=nothing)
    its = sts === nothing ? map(iterate, s.srcs) : map(iterate, s.srcs, sts)
    any(isnothing, its) && return nothing
    (s.f(map(Base.first, its)...), map(Base.last, its))
end

Base.IteratorSize(::Type{<:FastSeq}) = Base.SizeUnknown()
Base.length(s::FastSeq) = (n = 0; for _ in s; n += 1; end; n)
Base.isempty(s::FastSeq) = iterate(s) === nothing

function nth(s::FastSeq, i::Integer, default)
    i < 0 && return default
    for (j, x) in enumerate(s)
        j == i + 1 && return x
    end
    default
end
function nth(s::FastSeq, i::Integer)
    sentinel = Reduced(nothing)
    v = nth(s, i, sentinel)
    v === sentinel ? throw(BoundsError(s, i)) : v
end

# ---- igualdade, hash (como Sequential) ---------------------------------------

_vals(s) = Any[x for x in s]
Base.isequal(a::AnySeq, b::AnySeq) =
    length(a) == length(b) && all(isequal(x, y) for (x, y) in zip(a, b))
Base.:(==)(a::AnySeq, b::AnySeq) = isequal(a, b)
Base.hash(c::Union{PRange,FastSeq}, h::UInt) = hash(_vals(c), hash(:Sequential, h))

print_str(io::IO, c::Union{PRange,FastSeq}) = _print_seq(io, '(', ')', c)

# ---- map / filter -----------------------------------------------------------

map_(f, c) = MapSeq(f, (_src(c),))
map_(f, c1, c2, cs...) = MapSeq(f, map(_src, (c1, c2, cs...)))
filter_(pred, c) = FilterSeq(pred, _src(c))

# ---- reduce -----------------------------------------------------------------

# Laço único; o acumulador pode ser Reduced (parada antecipada).
function _foldl(f::F, init, itr) where {F}
    acc = init
    for x in itr
        acc = f(acc, x)
        acc isa Reduced && return acc.val
    end
    acc
end

reduce_(f, init, c) = _foldl(f, init, _src(c))
function reduce_(f, c)
    s = _src(c)
    it = iterate(s)
    it === nothing && return f()
    acc, st = it
    while true
        it = iterate(s, st)
        it === nothing && return acc
        acc = f(acc, it[1])
        acc isa Reduced && return acc.val
        st = it[2]
    end
end

# ---- into / count -----------------------------------------------------------

into(::Nothing, from) = PList(reverse!(_vals(_src(from))))
into(l::PList, from) = PList(Any[reverse!(_vals(_src(from))); l.items])
function into(v::PVector, from)
    items = copy(v.items)
    for x in _src(from)
        push!(items, x)
    end
    PVector(items)
end
function into(s::PSet, from)
    s = copy(s)
    for x in _src(from)
        _add!(s, x)
    end
    s
end
function into(m::PMap, from)
    m = copy(m)
    for e in _src(from)
        k, v = e isa Pair ? (e.first, e.second) :
               e isa PVector && length(e) == 2 ? (e.items[1], e.items[2]) :
               throw(ArgumentError("conj on a map requires a [k v] pair"))
        _put!(m, k, v)
    end
    m
end

count(c::FastSeq) = length(c)

# um único iterate: f/pred roda uma vez no primeiro elemento (como em Clojure)
function first(s::FastSeq)
    it = iterate(s)
    it === nothing ? nothing : it[1]
end
first(r::PRange) = isempty(r) ? nothing : Base.first(r.r)

# duas fontes (caso comum, ex.: (map * r r)): estado em tupla concreta, sem
# o map sobre tuplas heterogêneas do caso geral
Base.iterate(s::MapSeq{F,Tuple{A,B}}) where {F,A,B} =
    _map2(s, iterate(s.srcs[1]), iterate(s.srcs[2]))
Base.iterate(s::MapSeq{F,Tuple{A,B}}, st) where {F,A,B} =
    _map2(s, iterate(s.srcs[1], st[1]), iterate(s.srcs[2], st[2]))
_map2(s, i1, i2) = (i1 === nothing || i2 === nothing) ? nothing :
    (s.f(i1[1], i2[1]), (i1[2], i2[2]))
