# block, return-from and return: same lexical body only.
using Test
using Lia

@testset "block / return-from / return" begin
    env = Lia.new_env()
    ev(src) = Lia.eval_string(src, env)
    cerr(src) = try; ev(src); nothing; catch e; e isa Lia.CompileError ? e.msg : rethrow(); end

    @test ev("(block b 1 (return-from b 3) 4)") == 3
    @test ev("(block b 1 2)") == 2
    @test ev("(block nil (return 7) 8)") == 7
    @test ev("(block b (return-from b))") === nothing

    @testset "loops have a nil block" begin
        ev("(defun first-gt2 (v) (dolist (x v) (when (> x 2) (return x))))")
        @test ev("(first-gt2 (vector 1 2 3 4))") == 3
        @test ev("(first-gt2 (vector 1))") === nothing
        @test ev("(dotimes (i 5) (when (= i 3) (return i)))") == 3
        @test ev("(block a (dolist (x (vector 1 2)) (dotimes (j 3) (when (= j 1) (return-from a j)))) 9)") == 1
    end

    @testset "defun block" begin
        ev("(defun g (x) (when (> x 0) (return-from g 10)) 20)")
        @test ev("(g 1)") == 10
        @test ev("(g -1)") == 20
    end

    @testset "CompileError" begin
        @test occursin("outside the enclosing lambda", cerr("(block b (lambda () (return-from b 1)))"))
        @test occursin("outside the enclosing lambda", cerr("(defun h (x) (lambda (y) (return-from h y)))"))
        @test occursin("outside the enclosing lambda", cerr("(dolist (x (vector 1)) (funcall (lambda () (return 1))))"))
        @test occursin("no block named zz", cerr("(return-from zz 1)"))
        @test occursin("no enclosing block nil", cerr("(return 1)"))
        # a block inside the lambda is fine
        @test ev("((lambda () (block b (return-from b 5) 6)))") == 5
    end

    @testset "nesting and shadowing" begin
        @test ev("(block a (block b (return-from a 1)) 2)") == 1
        @test ev("(block a (block a (return-from a 1)) 2)") == 2
        @test ev("(+ 1 (block b (return-from b 2)))") == 3
        @test ev("(block b (let ((x 1)) (return-from b x)) 5)") == 1
        ev("(defun k2 (v) (dolist (x v) (dolist (y v) (when (= y 2) (return y)))))")
        @test ev("(k2 (vector 1 2 3))") === nothing  # return leaves only the inner loop
        @test occursin("outside the enclosing lambda", cerr("(block b (defun inner () (return-from b 1)))"))
        @test cerr("(block b (return-from b 1 2))") !== nothing
    end

    @testset "type stability" begin
        ev("(defun sgn (x) (declare (fixnum x)) (when (> x 0) (return-from sgn 1)) (if (< x 0) -1 0))")
        f = ev("sgn")
        @test @inferred(f(4)) === 1
        @test Base.return_types(f, (Int,))[1] === Int
        ev("(defun fnd (x) (declare (fixnum x)) (block b (dotimes (i 10) (when (= i x) (return-from b i))) -1))")
        h = ev("fnd")
        @test @inferred(h(3)) === 3
        @test @inferred(h(30)) === -1
    end
end
