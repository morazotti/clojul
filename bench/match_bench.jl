# Benchmark: `match` (core macro) x hand-written if chain, same Lia code otherwise.
# Usage: julia --project=. bench/match_bench.jl [N=10000000]
using Lia

timeit(f; n=20) = (f(); minimum(@elapsed(f()) for _ in 1:n))
N = parse(Int, get(ENV, "MATCH_N", length(ARGS) >= 1 ? ARGS[1] : "10000000"))

env = Lia.new_env()
Lia.eval_string("""
(defun cls-match (x)
  (match x (0 1) (1 2) ((or 2 3) 3) (:a 4) ("s" 5) (_ 6)))
(defun cls-if (x)
  (if (eql x 0) 1 (if (eql x 1) 2 (if (or (eql x 2) (eql x 3)) 3 (if (eql x :a) 4 (if (equal x "s") 5 6))))))
(defun loop-match (n) (let ((s 0)) (dotimes (i n) (setf s (+ s (cls-match (mod i 5))))) s))
(defun loop-if (n) (let ((s 0)) (dotimes (i n) (setf s (+ s (cls-if (mod i 5))))) s))
(defun loop-match-bind (n) (let ((s 0)) (dotimes (i n) (setf s (+ s (match (mod i 5) (0 1) (k (* 2 k)))))) s))
(defun loop-if-bind (n) (let ((s 0)) (dotimes (i n) (setf s (+ s (let ((k (mod i 5))) (if (eql k 0) 1 (* 2 k)))))) s))
""", env)
f(name) = () -> Base.invokelatest(getfield(env.mod, name), N)
for (a, b) in ((:loop_match, :loop_if), (:loop_match_bind, :loop_if_bind))
    ra, rb = f(a)(), f(b)()
    ra == rb || error("$a != $b: $ra $rb")
    ta, tb = timeit(f(a)), timeit(f(b))
    println(rpad(a, 18), round(ta * 1e3; digits=2), " ms   ", rpad(b, 18), round(tb * 1e3; digits=2), " ms   ratio ", round(ta / tb; digits=2))
    println("  allocs: ", (@allocated f(a)()), " vs ", (@allocated f(b)()))
end
