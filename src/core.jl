# core: primitivas nativas de que clojure.core depende.
#
# Operam só sobre as estruturas de data.jl (e valores Julia: números, strings,
# chars, bool, nothing = nil). seq é um protocolo mínimo: seq/first/rest/next.
# Nomes Clojure que colidem com Base (+, <, =, not...) vivem em Julia com nomes
# próprios (add, lt, equiv, not_) e são ligados ao nome Clojure na tabela CORE.

# ---- seq --------------------------------------------------------------------

# Elementos de qualquer "seqable" como Vector{Any}; erro nos demais.
_items(::Nothing) = Any[]
_items(c::Sequential) = c.items
_items(s::PSet) = s.ks
_items(c::Union{PRange,FastSeq}) = Any[c...]
_items(m::PMap) = Any[PVector(Any[k, m.d[k]]) for k in m.ks]
_items(s::AbstractString) = Any[c for c in s]
_items(v::AbstractVector) = Any[v...]
_items(x) = throw(ArgumentError("Don't know how to create a seq from: " * print_str(x)))

seq(x) = (it = _items(x); isempty(it) ? nothing : PList(Any[it...]))
first(c::Union{AbstractString,AbstractVector}) = (it = _items(c); isempty(it) ? nothing : it[1])
first(m::PMap) = (it = _items(m); isempty(it) ? nothing : it[1])
rest(x) = (it = _items(x); length(it) <= 1 ? PList(Any[]) : PList(it[2:end]))
next(x) = (it = _items(x); length(it) <= 1 ? nothing : PList(it[2:end]))
cons(x, coll) = PList(Any[x; _items(coll)])
second(x) = first(next(x))
last(x) = (it = _items(x); isempty(it) ? nothing : it[end])
empty_p(x) = isempty(_items(x))

# ---- count / nth / get ------------------------------------------------------

count(x) = length(_items(x))
nth(::Nothing, i::Integer) = nothing
nth(::Nothing, i::Integer, default) = default
function nth(x::Union{AbstractString,PSet,PMap}, i::Integer)
    it = _items(x)
    0 <= i < length(it) || throw(BoundsError(x, i))
    it[i + 1]
end
nth(x::Union{AbstractString,PSet,PMap}, i::Integer, default) =
    (it = _items(x); 0 <= i < length(it) ? it[i + 1] : default)
get(s::AbstractString, i, default=nothing) =
    i isa Integer && 0 <= i < length(s) ? _items(s)[i + 1] : default
get(x, k, default=nothing) = default   # qualquer outro tipo: nil

# keyword, map, set e vector são chamáveis como em Clojure: (:a m), (m :a), (#{1} x), ([1 2] 0)
(k::Keyword)(m, default=nothing) = get(m, k, default)
(m::PMap)(k, default=nothing) = get(m, k, default)
(s::PSet)(k, default=nothing) = get(s, k, default)
(v::PVector)(i, default=nothing) = get(v, i, default)

# ---- conj / assoc estendidos ------------------------------------------------

conj(::Nothing, x, xs...) = conj(conj(nothing, x), xs...)
conj(c::Coll) = c
conj(::Nothing) = nothing
conj(m::PMap, ::Nothing) = m
function conj(m::PMap, e::PMap)
    for k in e.ks
        m = assoc(m, k, e.d[k])
    end
    m
end
dissoc(m::PMap) = m
assoc(c, k, v) = throw(ArgumentError("assoc not supported on " * print_str(c)))
disj(::Nothing, x) = nothing

# ---- aritmética -------------------------------------------------------------

_num(x::Number) = x
_num(x::Bool) = throw(ArgumentError("Cannot cast " * print_str(x) * " to a number"))
_num(x) = throw(ArgumentError("Cannot cast " * print_str(x) * " to a number"))

# Inteiros de 64 bits estouram com erro (ArithmeticException em Clojure).
function _arith(checked, f, x, y)
    _num(x); _num(y)
    x isa Int && y isa Int ? checked(x, y) : f(x, y)
end

add() = 0
add(x) = _num(x)
add(x, y) = _arith(Base.checked_add, +, x, y)
add(x, y, zs...) = foldl(add, zs; init=add(x, y))
mul() = 1
mul(x) = _num(x)
mul(x, y) = _arith(Base.checked_mul, *, x, y)
mul(x, y, zs...) = foldl(mul, zs; init=mul(x, y))
sub(x) = -_num(x)
sub(x, y) = _arith(Base.checked_sub, -, x, y)
sub(x, y, zs...) = foldl(sub, zs; init=sub(x, y))

# Divisão exata de inteiros dá Int ou Rational (como o ratio de Clojure).
function div2(x, y)
    _num(x); _num(y)
    if x isa Integer && y isa Integer
        y == 0 && throw(DivideError())
        r = x // y
        return denominator(r) == 1 ? numerator(r) : r
    end
    x / y
end
div(x) = div2(1, x)
div(x, y) = div2(x, y)
div(x, y, zs...) = foldl(div2, zs; init=div2(x, y))

inc(x) = add(x, 1)
dec(x) = sub(x, 1)

# Variantes sem checagem: Int64 dá a volta (wrap-around), como no Clojure.
unchecked_add(x, y) = Base.:+(_num(x), _num(y))
unchecked_subtract(x, y) = Base.:-(_num(x), _num(y))
unchecked_multiply(x, y) = Base.:*(_num(x), _num(y))
unchecked_inc(x) = unchecked_add(x, 1)
unchecked_dec(x) = unchecked_subtract(x, 1)
unchecked_negate(x) = Base.:-(_num(x))
quot(x, y) = Base.div(_num(x), _num(y))
rem(x, y) = Base.rem(_num(x), _num(y))
mod(x, y) = Base.mod(_num(x), _num(y))

# ---- comparação -------------------------------------------------------------

_chain(f, x) = (_num(x); true)
_chain(f, x, y, zs...) = f(_num(x), _num(y)) && (isempty(zs) || _chain(f, y, zs...))
lt(xs...) = _chain(<, xs...)
gt(xs...) = _chain(>, xs...)
le(xs...) = _chain(<=, xs...)
ge(xs...) = _chain(>=, xs...)
num_eq(xs...) = _chain(==, xs...)

# Igualdade de Clojure: 1 e 1.0 são diferentes; listas e vetores se igualam.
# (Dentro de coleções vale a isequal de data.jl.)
function equiv(x, y)
    (x isa Bool || y isa Bool) && return x === y
    x isa Number && y isa Number && return (x isa AbstractFloat) == (y isa AbstractFloat) && x == y
    x isa Number || y isa Number ? false : isequal(x, y)
end
equiv(x) = true
equiv(x, y, zs...) = equiv(x, y) && (isempty(zs) || equiv(y, zs...))

not_(x) = !truthy(x)

# ---- predicados -------------------------------------------------------------

nil_p(x) = x === nothing
some_p(x) = x !== nothing
true_p(x) = x === true
false_p(x) = x === false
number_p(x) = x isa Number && !(x isa Bool)
integer_p(x) = x isa Integer && !(x isa Bool)
float_p(x) = x isa AbstractFloat
string_p(x) = x isa AbstractString
char_p(x) = x isa Char
keyword_p(x) = x isa Keyword
symbol_p(x) = x isa Sym
list_p(x) = x isa PList
seq_p(x) = x isa PList
vector_p(x) = x isa PVector
map_p(x) = x isa PMap
set_p(x) = x isa PSet
coll_p(x) = x isa Coll
sequential_p(x) = x isa Sequential
seqable_p(x) = x === nothing || x isa Coll || x isa AbstractString
fn_p(x) = x isa Function
zero_p(x) = _num(x) == 0
pos_p(x) = _num(x) > 0
neg_p(x) = _num(x) < 0
even_p(x) = iseven(x)
odd_p(x) = isodd(x)
contains_p(c, k) = c === nothing ? false : contains(c, k)
contains(::Nothing, k) = false
contains(s::AbstractString, i) = i isa Integer && 0 <= i < length(s)

# ---- construtores / utilitários --------------------------------------------

identity(x) = x
set(xs) = hashset(_items(xs)...)
hash_map(kvs...) = hashmap(kvs...)
vec(xs::Union{Nothing,Coll,AbstractString}) = PVector(Any[_items(xs)...])
keys(::Nothing) = nothing
vals(::Nothing) = nothing
empty(c::PList) = PList(Any[])
empty(c::PVector) = PVector(Any[])
empty(c::PMap) = hashmap()
empty(c::PSet) = hashset()
empty(x) = nothing

# ---- str / println ----------------------------------------------------------

print_str(io::IO, x::Rational) = print(io, numerator(x), '/', denominator(x))

# Forma "para humanos" (print/str): strings e chars crus no nível de topo.
_display(io::IO, x::Union{AbstractString,Char}) = print(io, x)
_display(io::IO, x) = print_str(_print_ctx(io), x)

str_part(::Nothing) = ""
str_part(x::Union{AbstractString,Char}) = string(x)
str_part(x) = print_str(x)
str(xs...) = join((str_part(x) for x in xs), "")

pr_str(xs...) = join((print_str(x) for x in xs), " ")
function print_(xs...)
    io = stdout
    for (i, x) in enumerate(xs)
        i > 1 && print(io, ' ')
        x === nothing ? print(io, "nil") : _display(io, x)
    end
    nothing
end
function println(xs...)
    print_(xs...)
    Base.println(stdout)
    nothing
end
function prn(xs...)
    Base.println(stdout, pr_str(xs...))
    nothing
end

# ---- apply, list*, concat, reverse, sort ------------------------------------

apply(f, args...) = (isempty(args) && throw(ArgumentError("apply needs a collection"));
                     f(args[1:end-1]..., _items(args[end])...))
list_star(args...) = (isempty(args) ? nothing :
                      (it = Any[_items(args[end])...]; seq(Any[args[1:end-1]...; it])))
concat(colls...) = PList(Any[x for c in colls for x in _items(c)])
reverse(c) = PList(Base.reverse(Any[_items(c)...]))
_lt(cmp) = (a, b) -> (r = cmp(a, b); r isa Bool ? r : r < 0)
sort(c) = PList(Base.sort!(Any[_items(c)...]; lt=isless))
sort(cmp, c) = PList(Base.sort!(Any[_items(c)...]; lt=_lt(cmp)))
subvec(v, s, e=count(v)) = PVector(Any[_items(v)[s+1:e]...])

# ---- tabela nome Clojure -> função -----------------------------------------

const CORE = Dict{String,Any}(
    "+" => add, "-" => sub, "*" => mul, "/" => div,
    "<" => lt, ">" => gt, "<=" => le, ">=" => ge, "==" => num_eq,
    "=" => equiv, "not" => not_,
    "unchecked-add" => unchecked_add, "unchecked-subtract" => unchecked_subtract,
    "unchecked-multiply" => unchecked_multiply, "unchecked-inc" => unchecked_inc,
    "unchecked-dec" => unchecked_dec, "unchecked-negate" => unchecked_negate,
    "inc" => inc, "dec" => dec, "quot" => quot, "rem" => rem, "mod" => mod,
    "first" => first, "rest" => rest, "next" => next, "cons" => cons,
    "second" => second, "last" => last, "seq" => seq,
    "conj" => conj, "count" => count, "get" => get, "assoc" => assoc,
    "dissoc" => dissoc, "disj" => disj, "nth" => nth, "contains?" => contains_p,
    "keys" => keys, "vals" => vals, "empty" => empty, "empty?" => empty_p,
    "list" => list, "vector" => vector, "hash-map" => hash_map,
    "hash-set" => hashset, "vec" => vec, "set" => set, "identity" => identity,
    "nil?" => nil_p, "some?" => some_p, "true?" => true_p, "false?" => false_p,
    "number?" => number_p, "integer?" => integer_p, "float?" => float_p,
    "string?" => string_p, "char?" => char_p, "keyword?" => keyword_p,
    "symbol?" => symbol_p, "list?" => list_p, "seq?" => seq_p,
    "vector?" => vector_p, "map?" => map_p, "set?" => set_p, "coll?" => coll_p,
    "sequential?" => sequential_p, "seqable?" => seqable_p, "fn?" => fn_p,
    "zero?" => zero_p, "pos?" => pos_p, "neg?" => neg_p,
    "even?" => even_p, "odd?" => odd_p,
    "str" => str, "pr-str" => pr_str, "print" => print_, "println" => println,
    "prn" => prn,
    "apply" => apply, "list*" => list_star, "concat" => concat,
    "reverse" => reverse, "sort" => sort, "subvec" => subvec,
    "range" => range_, "map" => map_, "filter" => filter_, "reduce" => reduce_,
    "into" => into, "reduced" => reduced, "reduced?" => reduced_p,
)
