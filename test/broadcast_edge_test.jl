using Lia

# Broadcasting edge cases (mapv / map 'vector): aliases, arity, scalars,
# user functions, shadowing and Julia errors.
@testset "broadcasting: edge cases" begin
    ev(src) = Lia.eval_string(src)
    cmp(src) = Lia.compile_form(read_string(src), Lia.new_env())

    @testset "operator aliases" begin
        @test cmp("(mapv = a b)") == Expr(:., :(==), Expr(:tuple, :a, :b))
        @test ev("(mapv = #(1 2) #(1 3))") == [true, false]
        @test ev("(mapv /= #(1 2) #(1 3))") == [false, true]
        @test ev("(mapv > #(1 2 3) 1)") == [false, true, true]
    end

    @testset "arity and scalars" begin
        @test ev("(mapv - #(1 2))") == [-1, -2]
        @test ev("(mapv + #(1 2) #(1 2) #(1 2))") == [3, 6]
        @test ev("(mapv + 1 2)") == 3                       # scalars only: Julia
        @test ev("(mapv + #(1 2) #(1.5 2))") == [2.5, 4.0]
        @test ev("(mapv (lambda (x y) (+ x y)) #(1 2) 5)") == [6, 7]
    end

    @testset "matrices" begin
        @test ev("(mapv + #2A((1 2) (3 4)) #2A((1 0) (0 1)))") == [2 2; 3 5]
        @test ev("(mapv + #2A((1 2) (3 4)) #(10 20))") == [11 12; 23 24]  # column
        @test_throws DimensionMismatch ev("(mapv + #2A((1 2) (3 4)) #(1 2 3))")
    end

    @testset "user functions and locals" begin
        @test ev("(defun sq (x) (* x x)) (mapv sq #(1 2 3))") == [1, 4, 9]
        @test ev("(let ((f +)) (mapv f #(1) #(2)))") == [3]
        @test ev("(mapv (lambda (x) (if (> x 1) 1 0)) #(1 2 3))") == [0, 1, 1]
        @test ev("(mapv sqrt (mapv abs #(-4.0 9.0)))") == [2.0, 3.0]
        # a local named mapv shadows the special form
        @test ev("(let ((mapv (lambda (a) a))) (mapv 3))") == 3
    end

    @testset "errors" begin
        @test_throws DimensionMismatch ev("(map 'vector + #(1 2) #(1 2 3))")
        @test_throws Lia.CompileError ev("(mapv)")
        @test_throws Lia.CompileError ev("(map 'vector)")
        @test_throws Lia.CompileError ev("(map 'array + #(1))")
        @test_throws MethodError ev("(map 'vector (lambda (x) x) #(1 2) #(3 4))")  # arity: Julia
        @test_throws MethodError ev("(mapv + #(1 2) nil)")  # nil is nothing
    end
end
