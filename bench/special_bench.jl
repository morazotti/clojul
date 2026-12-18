# Benchmark: undeclared globals (unchanged code) vs special variables (ScopedValue).
# Usage: julia --project=. bench/special_bench.jl
using Lia

function timeit(f; n=50)
    f(); minimum(@elapsed(f()) for _ in 1:n)
end

env = Lia.new_env()
Lia.eval_string("""
(defvar *plain* 1)
(declaim (special *dyn*))
(defvar *dyn* 1)
(defun sum-plain (n) (let ((s 0)) (dotimes (i n) (setf s (+ s *plain*))) s))
(defun sum-dyn (n) (let ((s 0)) (dotimes (i n) (setf s (+ s *dyn*))) s))
(defun sum-lex (n) (let ((k 1) (s 0)) (dotimes (i n) (setf s (+ s k))) s))
""", env)

N = 10_000_000
f(name) = () -> Base.invokelatest(getfield(env.mod, name), N)
println("undeclared global read : ", round(timeit(f(:sum_plain)) * 1e3; digits=2), " ms")
println("lexical read           : ", round(timeit(f(:sum_lex)) * 1e3; digits=2), " ms")
println("special read (outside) : ", round(timeit(f(:sum_dyn)) * 1e3; digits=2), " ms")

# the code generated for an undeclared variable contains no ScopedValue
ex = Lia.compile_form(Lia.read_string("(let ((*plain* 2)) *plain*)"), env)
println("undeclared let uses ScopedValue: ", occursin("ScopedValue", string(ex)) || occursin("with", string(ex)))
