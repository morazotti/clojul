using Lia

@testset "small forms" begin
    ev(src) = Lia.eval_string(src)
    @testset "case" begin
        @test ev("(case 2 (1 :a) (2 :b) (otherwise :c))") === :b
        @test ev("(case 5 ((1 2) :a) ((4 5) :b) (t :c))") === :b
        @test ev("(case 9 (1 :a) (otherwise :c))") === :c
        @test ev("(case 9 (1 :a))") === nothing
        @test ev("(case 'x (x 1) (y 2))") == 1
        @test ev("(case 1.0 (1 :int) (otherwise :other))") === :other
        @test ev("(case #\\a (#\\a 1) (otherwise 2))") == 1
        @test ev("(let ((n 0)) (case (progn (setf n (+ n 1)) n) (5 0) (6 0) (otherwise n)))") == 1
        @test_throws Lia.CompileError ev("(case 1 (otherwise 1) (2 3))")
    end
    @testset "ecase" begin
        @test ev("(ecase 'b (a 1) (b 2))") == 2
        err = try ev("(ecase 3 (1 :a) ((2 4) :b))"); nothing catch e e end
        @test err isa Lia.CompileError && occursin("no clause matches 3", err.msg)
        @test_throws Lia.CompileError ev("(ecase 1 (t 1))")
    end
    @testset "prog1 / prog2" begin
        @test ev("(let ((x 1)) (list (prog1 x (setf x 5) 9) x))") == ev("(list 1 5)")
        @test ev("(prog2 1 2 3)") == 2
        @test ev("(let ((x 0)) (prog2 (setf x 1) (+ x 10) (setf x 7)))") == 11
    end
    @testset "while / do / do*" begin
        @test ev("(let ((i 0) (s 0)) (while (< i 4) (setf s (+ s i)) (setf i (+ i 1))) s)") == 6
        @test ev("(while nil 1)") === nothing
        @test ev("(do ((i 0 (+ i 1)) (s 0 (+ s i))) ((= i 4) s))") == 6
        @test ev("(do ((i 0 (+ i 1)) (acc 0)) ((= i 3) acc) (setf acc (+ acc 10)))") == 30
        @test ev("(do* ((i 1 (+ i 1)) (j (* i 2) (* i 2))) ((> i 3) j))") == 8
        @test ev("(let ((x 100)) (do ((x 1) (y x)) (t y)))") == 100
        @test ev("(do ((i 0 (+ i 1))) ((= i 2)))") === nothing
    end
end
