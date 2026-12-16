# Uso: julia --project bench/fastpaths.jl
# Compara o caminho rápido (range/map_/filter_/reduce_) com seqs genéricas
# first/rest de uma célula por elemento (preguiçosas, como a seq do Clojure).
using Clojul
using Clojul: range_, map_, filter_, reduce_

mutable struct Cell
    head::Any
    thunk::Any      # () -> Union{Cell,Nothing}, ou o resultado já realizado
end
rest(c::Cell) = (c.thunk isa Function && (c.thunk = c.thunk()); c.thunk)
lrange(i, n) = i >= n ? nothing : Cell(i, () -> lrange(i + 1, n))
lmap(f, s) = s === nothing ? nothing : Cell(f(s.head), () -> lmap(f, rest(s)))
function lfilter(p, s)
    while s !== nothing && !p(s.head)
        s = rest(s)
    end
    s === nothing ? nothing : Cell(s.head, () -> lfilter(p, rest(s)))
end
function lreduce(f, acc, s)
    while s !== nothing
        acc = f(acc, s.head)
        s = rest(s)
    end
    acc
end

generic(n) = lreduce(+, 0, lfilter(iseven, lmap(x -> x * 3, lrange(0, n))))
fast(n) = reduce_(+, 0, filter_(iseven, map_(x -> x * 3, range_(n))))

const N = Ref(100_000)
fast(10); generic(10)
@assert fast(N[]) == generic(N[])
tf = minimum(@elapsed(fast(N[])) for _ in 1:20)
tg = minimum(@elapsed(generic(N[])) for _ in 1:20)
n = N[]
println("n=$n  rápido=$(round(tf*1e9/n, digits=2)) ns/elem  genérico=$(round(tg*1e9/n, digits=1)) ns/elem  ganho=$(round(tg/tf, digits=1))x")
