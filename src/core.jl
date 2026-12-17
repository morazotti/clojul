# core: biblioteca científica sobre Vector/Matrix/Dict do Julia.
#
# Sem cons nem seqs preguiçosas: toda função de sequência recebe um vetor (ou
# nil, que é a sequência vazia) e devolve um vetor novo, contíguo e eager. As
# funções com nome de Common Lisp (mapcar, reduce, find-if, make-array,
# hash-table-count...) vivem no módulo Prelude com o nome já em snake_case;
# `new_env` as importa no módulo do ambiente, onde o usuário pode estendê-las.
#
# Índices são os do Julia (a partir de 1), como em `aref`/`setf aref` do
# compilador. `subseq` segue a mesma regra e inclui o fim. Predicados do usuário
# valem pela truthy do dialeto (só nil e false são falsos).
#
# `list`, `first`, `rest`, `append`... também aceitam formas (Expr :list), para
# escrever macros; sobre vetores devolvem vetores.

module Prelude

using LinearAlgebra, Statistics

const _parent = Base.parentmodule(@__MODULE__)
const _truthy = _parent.truthy
const _print_str = _parent.print_str

# ---- sequências -------------------------------------------------------------

_islist(x) = x isa Expr && x.head === :list

# Elementos de uma sequência como vetor; nil é vazio.
_items(::Nothing) = Any[]
_items(x::AbstractVector) = x
_items(x::Tuple) = collect(x)
_items(x::Expr) = _islist(x) ? x.args : throw(ArgumentError("não é uma sequência: " * _print_str(x)))
_items(x::AbstractString) = collect(x)
_items(x::AbstractArray) = vec(x)
_items(x) = throw(ArgumentError("não é uma sequência: " * _print_str(x)))

# devolve `v` do mesmo tipo de sequência que `like` (forma -> forma, resto -> vetor)
_like(like, v::AbstractVector) = _islist(like) ? Expr(:list, v...) : v

"(list a b ...): forma (Expr :list). Serve para escrever macros; para dados use `vector`."
list(xs...) = Expr(:list, xs...)
"(vector a b ...): Vector com o eltype inferido dos argumentos."
vector(xs...) = collect(xs)

length(x) = Base.length(_items(x))
null(x) = x === nothing || Base.isempty(_items(x))
endp(x) = null(x)

first(x) = (it = _items(x); Base.isempty(it) ? nothing : it[1])
second(x) = (it = _items(x); Base.length(it) < 2 ? nothing : it[2])
third(x) = (it = _items(x); Base.length(it) < 3 ? nothing : it[3])
last(x) = (it = _items(x); Base.isempty(it) ? nothing : it[end])
rest(x) = (it = _items(x); _like(x, Base.isempty(it) ? it[1:0] : it[2:end]))
butlast(x) = (it = _items(x); _like(x, Base.isempty(it) ? it[1:0] : it[1:end-1]))
elt(x, i::Integer) = _items(x)[i]
aref(a, idx...) = getindex(a, idx...)

"(subseq seq start [end]): de `start` a `end`, inclusive, índices a partir de 1."
function subseq(x, start::Integer, stop::Union{Integer,Nothing}=nothing)
    it = _items(x)
    _like(x, it[start:(stop === nothing ? Base.length(it) : stop)])
end

copy_seq(x) = _like(x, Base.copy(_items(x)))
reverse(x) = _like(x, Base.reverse(_items(x)))

function append(xs...)
    like = nothing
    for x in xs
        x === nothing || (like = x; break)
    end
    _like(like, vcat((collect(_items(x)) for x in xs)...))
end

"(concatenate 'vector a b), 'list ou 'string."
function concatenate(type::Symbol, xs...)
    type === :string && return join((string(x) for x in xs), "")
    items = vcat((collect(_items(x)) for x in xs)...)
    type === :list ? Expr(:list, items...) :
    type === :vector ? items :
    throw(ArgumentError("concatenate: tipo desconhecido '$type"))
end

# Tipo comum dos elementos: promoção se todos são números, senão o typejoin.
function _common_type(xs)
    T = Union{}
    for e in xs
        T = T === Union{} ? typeof(e) :
            (T <: Number && T !== Bool && e isa Number && !(e isa Bool)) ? promote_type(T, typeof(e)) : typejoin(T, typeof(e))
    end
    T === Union{} ? Any : T
end

"""
(narrow x [:deep t]): tipa um Vector/Matrix{Any} ou Dict{Any,Any} com o menor tipo
comum dos elementos (números promovem: Int e Float64 dão Float64). nil, escalares e
arrays já concretos passam como estão. Com `:deep t`, desce em vetores aninhados.
"""
function narrow(x, kw...)
    isodd(Base.length(kw)) && throw(ArgumentError("narrow: palavra-chave sem valor"))
    deep = false
    for i in 1:2:Base.length(kw)
        kw[i] === Symbol("deep") ? (deep = _truthy(kw[i+1])) :
            throw(ArgumentError("narrow: palavra-chave desconhecida $(kw[i])"))
    end
    _narrow(x, deep)
end

function _narrow(x::AbstractArray, deep)
    deep && (x = map(e -> _narrow(e, true), x))
    isconcretetype(eltype(x)) && return x
    T = _common_type(x)
    T === eltype(x) ? x : convert(Array{T,ndims(x)}, x)
end
function _narrow(x::AbstractDict, deep)
    ks, vs = collect(keys(x)), collect(values(x))
    deep && (vs = map(e -> _narrow(e, true), vs))
    K, V = _common_type(ks), _common_type(vs)
    d = Dict{K,V}()
    for (k, v) in zip(ks, vs); d[k] = v; end
    d
end
_narrow(x, deep) = x

"(widen x): o inverso de `narrow`: Vector{Any}/Dict{Any,Any} (só o nível de cima)."
widen(x::AbstractArray) = convert(Array{Any,ndims(x)}, x)
widen(x::AbstractDict) = Dict{Any,Any}(x)
widen(x) = x

"""
(coerce x tipo): `tipo` é um símbolo ('float, 'vector, 'list...) ou um especificador
de tipo, como '(vector double-float) ou '(array single-float (* *)).
"""
# '(vector double-float) chega como vetor: de volta a forma (Expr :list), em profundidade
_spec(x::AbstractVector) = Expr(:list, map(_spec, x)...)
_spec(x) = x

function coerce(x, type)
    type isa Symbol && return _coerce_symbol(x, type)
    type = _spec(type)
    ex = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
        _parent.julia_type(type)
    end
    ex === :Any && throw(ArgumentError("coerce: especificador de tipo desconhecido " * _print_str(type)))
    T = Core.eval(Main, ex)
    T isa Type || throw(ArgumentError("coerce: tipo inválido " * _print_str(type)))
    T <: AbstractArray || return convert(T, x)
    x isa AbstractArray && ndims(x) == ndims(T) && return convert(T, x)
    ndims(T) == 1 || throw(ArgumentError("coerce: não converto " * _print_str(x) * " em " * string(T)))
    convert(T, collect(_items(x)))
end

function _coerce_symbol(x, type::Symbol)
    type in (:vector, :array) && return collect(_items(x))
    type === :list && return Expr(:list, _items(x)...)
    type in (:float, Symbol("double-float"), Symbol("single-float")) &&
        return x isa AbstractArray ? Float64.(x) : Float64(x)
    type === :integer && return x isa AbstractArray ? Int.(x) : Int(x)
    type === :complex && return x isa AbstractArray ? ComplexF64.(x) : ComplexF64(x)
    throw(ArgumentError("coerce: tipo desconhecido '$type"))
end

# ---- funções de ordem superior, sempre eager --------------------------------

# Base.map já devolve o vetor vazio do eltype inferido; um ramo `Any[]` aqui
# tornaria o retorno Union{Vector{Any},Vector{T}}.
mapcar(f, x) = Base.map(f, _items(x))
mapcar(f, x, ys...) = [f(t...) for t in zip(_items(x), (_items(y) for y in ys)...)]
mapc(f, x, ys...) = (mapcar(f, x, ys...); x)
mapcan(f, x, ys...) = _mapcan(mapcar(f, x, ys...))
_mapcan(r::AbstractVector{<:AbstractVector{T}}) where T = Base.reduce(vcat, r; init=T[])
_mapcan(r) = Base.isempty(r) ? Any[] : append(r...)

filter(pred, x) = (it = _items(x); _like(x, [e for e in it if _truthy(pred(e))]))
remove_if_not(pred, x) = filter(pred, x)
remove_if(pred, x) = filter(e -> !_truthy(pred(e)), x)
remove(item, x) = filter(e -> !(e == item), x)
remove_duplicates(x) = _like(x, unique(_items(x)))

position_if(pred, x) = findfirst(e -> _truthy(pred(e)), _items(x))
position(item, x) = findfirst(e -> e == item, _items(x))
find_if(pred, x) = (i = position_if(pred, x); i === nothing ? nothing : _items(x)[i])
find(item, x) = (i = position(item, x); i === nothing ? nothing : _items(x)[i])
count_if(pred, x) = Base.count(e -> _truthy(pred(e)), _items(x))
"(member item seq): o sufixo de `seq` a partir de `item`, ou nil."
member(item, x) = (i = position(item, x); i === nothing ? nothing : _like(x, _items(x)[i:end]))

function some(pred, x, ys...)
    for t in zip(_items(x), (_items(y) for y in ys)...)
        r = pred(t...)
        _truthy(r) && return r
    end
    nothing
end
every(pred, x, ys...) = all(t -> _truthy(pred(t...)), zip(_items(x), (_items(y) for y in ys)...))
notany(pred, x, ys...) = !_truthy(some(pred, x, ys...))
notevery(pred, x, ys...) = !every(pred, x, ys...)

"""
(reduce f seq [:initial-value v] [:from-end t]). Sem valor inicial, uma sequência
vazia chama `(f)`.
"""
# Um só par palavra-chave/valor (o caso comum): ramos que devolvem o mesmo tipo
# que foldl/foldr, sem passar por `init::Any`.
function reduce(f, x, k::Symbol, v)
    it = _items(x)
    if k === Symbol("initial-value")
        Base.isempty(it) ? v : foldl(f, it; init=v)
    elseif k === Symbol("from-end")
        Base.isempty(it) ? f() : _truthy(v) ? foldr(f, it) : foldl(f, it)
    else
        throw(ArgumentError("reduce: palavra-chave desconhecida $k"))
    end
end

function reduce(f, x, kw...)
    isodd(Base.length(kw)) && throw(ArgumentError("reduce: palavra-chave sem valor"))
    it = _items(x)
    init, has_init, from_end = nothing, false, false
    for i in 1:2:Base.length(kw)
        k, v = kw[i], kw[i+1]
        if k === Symbol("initial-value"); init, has_init = v, true
        elseif k === Symbol("from-end"); from_end = _truthy(v)
        else throw(ArgumentError("reduce: palavra-chave desconhecida $k"))
        end
    end
    Base.isempty(it) && return has_init ? init : f()
    from_end && return has_init ? foldr(f, it; init) : foldr(f, it)
    has_init ? foldl(f, it; init) : foldl(f, it)
end

"""
(sort seq [pred] [:rev t] [:by f]): cópia ordenada (estável); sem `pred`, usa `<`.
`:rev` inverte a ordem e `:by` ordena pela chave `(f x)`.
"""
sort(x; rev=false, by=identity) =
    _like(x, Base.sort(_items(x); by, rev=_truthy(rev), alg=Base.Sort.MergeSort))
sort(x, pred; rev=false, by=identity) =
    _like(x, Base.sort(_items(x); by, rev=_truthy(rev), lt=(a, b) -> _truthy(pred(a, b)), alg=Base.Sort.MergeSort))
stable_sort(x, pred...; kw...) = sort(x, pred...; kw...)

identity(x) = x
constantly(x) = (args...) -> x
complement(f) = (args...) -> !_truthy(f(args...))
compose(fs...) = foldr((f, g) -> (args...) -> f(g(args...)), fs; init=identity)

# ---- predicados -------------------------------------------------------------

atom(x) = !(x isa AbstractArray || _islist(x))
listp(x) = _islist(x)
vectorp(x) = x isa AbstractVector
arrayp(x) = x isa AbstractArray
numberp(x) = x isa Number
integerp(x) = x isa Integer
rationalp(x) = x isa Union{Integer,Rational}
floatp(x) = x isa AbstractFloat
realp(x) = x isa Real
complexp(x) = x isa Complex
stringp(x) = x isa AbstractString
characterp(x) = x isa AbstractChar
symbolp(x) = x isa Symbol
functionp(x) = x isa Function
hash_table_p(x) = x isa AbstractDict
zerop(x) = x == 0
plusp(x) = x > 0
minusp(x) = x < 0
evenp(x) = iseven(x)
oddp(x) = isodd(x)

# ---- números ----------------------------------------------------------------

@eval $(Symbol("1+"))(x) = x + one(x)
@eval $(Symbol("1-"))(x) = x - one(x)
ceiling(x, args...) = Base.ceil(x, args...)
truncate(x, args...) = Base.trunc(x, args...)
signum(x) = sign(x)
"(random n): inteiro em [0, n) se `n` é inteiro, real em [0, n) se é float."
random(n::Integer) = rand(0:n-1)
random(x::AbstractFloat) = x * rand(typeof(x))

# ---- arrays -----------------------------------------------------------------

"""
(make-array dims [:initial-element x] [:element-type T]): sem `:initial-element`,
zeros do tipo (Float64 por padrão).
"""
function make_array(dims, kw...)
    isodd(Base.length(kw)) && throw(ArgumentError("make-array: palavra-chave sem valor"))
    init, has_init, T = nothing, false, Float64
    for i in 1:2:Base.length(kw)
        k, v = kw[i], kw[i+1]
        if k === Symbol("initial-element"); init, has_init = v, true
        elseif k === Symbol("element-type"); T = v
        else throw(ArgumentError("make-array: palavra-chave desconhecida $k"))
        end
    end
    d = dims isa Integer ? (dims,) : Tuple(dims)
    has_init ? fill(init, d...) : zeros(T, d...)
end

array_dimensions(a) = collect(size(a))
array_dimension(a, i::Integer) = size(a, i)
array_rank(a) = ndims(a)
array_total_size(a) = Base.length(a)
vector_push_extend(x, v) = (push!(v, x); v)

"(iota n [start step]): n números a partir de `start` (0) com passo `step` (1)."
iota(n::Integer, start=0, step=1) = collect(start .+ step .* (0:n-1))
"(linspace a b n): n pontos igualmente espaçados de a a b, inclusive."
linspace(a, b, n::Integer) = collect(range(float(a), float(b), length=n))
"(eye n): matriz identidade n×n (Float64)."
eye(n::Integer) = Matrix{Float64}(I, n, n)

# ---- hash tables ------------------------------------------------------------

hash_table_count(h) = Base.length(h)
remhash(k, h) = (r = haskey(h, k); delete!(h, k); r)
clrhash(h) = (empty!(h); h)
maphash(f, h) = (for (k, v) in h; f(k, v); end; nothing)
hash_table_keys(h) = collect(keys(h))
hash_table_values(h) = collect(values(h))

# ---- saída ------------------------------------------------------------------

"(princ x): forma para humanos (strings e chars sem aspas). Devolve x."
princ(x) = (print(x isa Union{AbstractString,Char} ? x : _print_str(x)); x)
"(prin1 x): forma legível pelo reader. Devolve x."
prin1(x) = (print(_print_str(x)); x)
terpri() = (println(); nothing)
write_line(s) = (println(s); s)
pr_str(x) = _print_str(x)

"""
(format dest controle args...): ~a (princ), ~s (prin1), ~d, ~f, ~% e ~~.
`dest` t escreve na saída padrão e devolve nil; nil devolve a string.
"""
function format(dest, ctl::AbstractString, args...)
    io = IOBuffer()
    cs = collect(ctl)
    i, k = 1, 1
    while i <= Base.length(cs)
        c = cs[i]
        if c != '~'
            print(io, c); i += 1; continue
        end
        i < Base.length(cs) || throw(ArgumentError("format: ~ no fim do controle"))
        d = lowercase(cs[i+1]); i += 2
        if d == '%'; println(io)
        elseif d == '~'; print(io, '~')
        elseif d in ('a', 's', 'd', 'f')
            k <= Base.length(args) || throw(ArgumentError("format: poucos argumentos"))
            a = args[k]; k += 1
            if d == 'a'; print(io, a isa Union{AbstractString,Char} ? a : _print_str(a))
            elseif d == 's'; print(io, _print_str(a))
            elseif d == 'd'; print(io, a)
            else print(io, a isa AbstractFloat ? a : float(a))
            end
        else
            throw(ArgumentError("format: diretiva desconhecida ~$(cs[i-1])"))
        end
    end
    k <= Base.length(args) && throw(ArgumentError("format: argumentos demais"))
    s = String(take!(io))
    dest === nothing && return s
    print(dest === true ? stdout : dest, s)
    nothing
end

# ---- nomes visíveis nos ambientes -------------------------------------------

# Do LinearAlgebra/Statistics, valem como estão no Lisp.
const REEXPORTS = Symbol[:dot, :cross, :norm, :det, :inv, :tr, :diag, :diagm, :kron,
    :eigvals, :eigen, :svd, :qr, :lu, :mean, :median, :std, :var, :cor, :cov]

# Funções deste módulo (os nomes sem `_`) mais os re-exportados.
function core_names()
    own = [n for n in names(@__MODULE__; all=true)
           if !startswith(String(n), r"[_#]") && isdefined(@__MODULE__, n) &&
              getfield(@__MODULE__, n) isa Function &&
              n !== :eval && n !== :include && n !== :core_names]
    unique!(vcat(own, REEXPORTS))
end

end # module Prelude
