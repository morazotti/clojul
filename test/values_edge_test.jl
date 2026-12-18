using Lia

@testset "multiple values: edges" begin
    ev(src) = Lia.eval_string(src)
    # single evaluation of the producing form
    @test ev("(let ((n 0)) (multiple-value-bind (a b) (progn (setq n (+ n 1)) (values n 5)) #(a b n)))") == [1, 5, 1]
    @test ev("(let ((n 0)) (nth-value 1 (progn (setq n (+ n 1)) (values n 5))) n)") == 1
    # through functions
    @test ev("(progn (defun f2 (x) (values x (* x x))) (multiple-value-bind (a b) (f2 3) #(a b)))") == [3, 9]
    @test ev("(progn (defun f3 (x) (values x (* x x))) (multiple-value-list (f3 4)))") == [4, 16]
    # nested
    @test ev("(multiple-value-bind (a b) (values 1 2) (multiple-value-bind (c d) (values b a) #(a b c d)))") == [1, 2, 2, 1]
    # a nil single value is one value, not none
    @test ev("(multiple-value-list nil)") == []
    # nth-value out of range
    @test ev("(nth-value -1 (values 1 2))") === nothing
    @test ev("(nth-value 0 7)") == 7
    @test ev("(nth-value 1 7)") === nothing
    # Julia functions returning tuples
    @test ev("(multiple-value-list (divrem 17 5))") == [3, 2]
    @test ev("(nth-value 1 (divrem 17 5))") == 2
    @test ev("(multiple-value-call max (divrem 17 5) 1)") == 3
    @test ev("(multiple-value-bind (q r) (fldmod -7 2) #(q r))") == [-4, 1]
    # shadowing / scope
    @test ev("(let ((a 10)) (multiple-value-bind (a) (values 1 2) a) a)") == 10
    @test ev("(multiple-value-call max (values) 4)") == 4
    # arity / syntax errors
    @test_throws Lia.CompileError ev("(multiple-value-bind (a b))")
    @test_throws Lia.CompileError ev("(multiple-value-bind a (values 1) a)")
    @test_throws Lia.CompileError ev("(nth-value 1)")
    @test_throws Lia.CompileError ev("(multiple-value-list)")
end

# Design of 61z.1: Julia functions returning a destructurable non-Tuple (eigen -> Eigen)
# must work with multiple-value-bind. Fails today: "not a sequence: Eigen".
@testset "multiple values: eigen" begin
    ev(src) = Lia.eval_string(src)
    @test ev("(multiple-value-bind (vals vecs) (eigen (hcat #(2.0 0.0) #(0.0 3.0))) (length vals))") == 2
end
