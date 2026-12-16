# Uso: julia -O3 --project bench/range_map_1e8.jl [n]
# Benchmark da issue d7b.16: soma de (map * r r) com r = (range n), n = 10^8.
# Compara Julia puro com clojul (API Julia e código Clojure via eval_string).
# Mesma conta dos scripts de Clojure/Julia (0-based, soma de x*x).
# Obs.: clojul usa checked_mul (estoura com erro); a soma 0..1e8-1 de x^2
# excede typemax(Int), então o resultado de referência usa unchecked
# (wrap) só em Julia/Clojure; no clojul medimos a soma de x*x com + checado
# em n menor se estourar (veja `chk`).
using Clojul
using Clojul: range_, map_, reduce_, eval_string

const N = length(ARGS) >= 1 ? parse(Int, ARGS[1]) : 10^8

function bench(name, f; rounds=5)
    f()
    ts = [@timed f() for _ in 1:rounds]
    t = sort!([x.time for x in ts])
    println(rpad(name, 34), "min ", round(t[1]*1000, digits=1), " ms  mediana ",
            round(t[cld(rounds, 2)]*1000, digits=1), " ms  alloc ", ts[1].bytes, " B  -> ", ts[1].value)
end

# Julia puro
bench("julia broadcast+sum", () -> sum((0:N-1) .* (0:N-1)))
bench("julia mapreduce", () -> mapreduce(*, +, 0:N-1, 0:N-1))

# variante não-dobrável pelo LLVM (x*x ^ x>>3), para medir throughput real
mix(a, b) = xor(a * b, a >> 3)
bench("julia mapreduce mix", () -> mapreduce(mix, +, 0:N-1, 0:N-1))
bench("clojul API reduce_ mix", () -> reduce_(Base.:+, 0, map_(mix, range_(N), range_(N))))

# soma com wrap, como unchecked-add (checked + estouraria em 1e8)
wrapadd(a, b) = Base.:+(a, b)
bench("clojul API reduce_(map_(*, r, r))", () -> reduce_(wrapadd, 0, map_(Base.:*, range_(N), range_(N))))
bench("clojul API count(map_)", () -> Clojul.count(map_(Base.:*, range_(N), range_(N))))

# via eval_string, com as funções do core (* e + checados)
try
    eval_string("(def r (range $N))")
    bench("clojul eval (count (map * r r))", () -> eval_string("(count (map * r r))"))
    bench("clojul eval reduce + (map * r r)", () -> eval_string("(reduce + (map * r r))"))
catch e
    println("eval: ", sprint(showerror, e)[1:min(end, 200)])
end
