# Benchmark: Prelude with typed vectors vs. Any vectors (no concrete type).
# Usage: julia --project=. bench/prelude_bench.jl
using Lia, Statistics
const P = Lia.Prelude

function timeit(f, args...; n=200)
    f(args...); global SINK = f(args...)
    minimum(@elapsed(global SINK = f(args...)) for _ in 1:n)
end

N = 100_000
typed = rand(N)
untyped = Any[x for x in typed]
sq(x) = x * x
IV = Symbol("initial-value")

rows = [
    ("mapcar",  (v) -> P.mapcar(sq, v)),
    ("filter",  (v) -> P.filter(x -> x > 0.5, v)),
    ("reduce",  (v) -> P.reduce(max, v)),
    ("reduce :initial-value", (v) -> P.reduce(+, v, IV, 0.0)),
    ("sort",    (v) -> P.sort(v)),
    ("subseq",  (v) -> P.subseq(v, 10, N - 10)),
    ("mean",    (v) -> P.mean(v)),
]
println(rpad("function", 24), rpad("Vector{Float64}", 18), rpad("Vector{Any}", 18), "speedup")
for (n, f) in rows
    a = timeit(f, typed); b = timeit(f, untyped)
    println(rpad(n, 24), rpad(string(round(a * 1e6; digits=1), " µs"), 18),
            rpad(string(round(b * 1e6; digits=1), " µs"), 18), round(b / a; digits=1), "×")
end
