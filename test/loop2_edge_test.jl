# loop phase 2: edge cases beyond the builder's unit tests.
using Test
using Lia

@testset "loop phase 2 edge" begin
    env = Lia.new_env()
    ev(src) = Lia.eval_string(src, env)
    cerr(src) = try; ev(src); nothing; catch e; e isa Lia.CompileError ? e.msg : rethrow(); end

    @test ev("(loop for x across (vector 1.5 -2.0 0.5) maximize x)") == 1.5
    @test ev("(loop for x across (vector 1.5 -2.0 0.5) minimize x)") == -2.0
    @test ev("(loop for x across (vector 5) maximize x)") == 5
    @test ev("(loop for x across (vector 1 2 3) collect x into r finally (return (length r)))") == 3
    @test ev("(loop for x across (vector) count t)") == 0
    @test ev("(loop for x across (vector) append (vector x))") == []
    @test ev("(loop for x across (vector 1 2 3) for y = 10 then (+ y x) collect y)") == [10, 11, 13]
    @test ev("(loop for i from 1 to 3 for x across (vector 7 8) collect (+ i x))") == [8, 10]
    @test ev("(loop with a = 1 with b = (+ a 1) return (+ a b))") == 3
    @test ev("(loop for x across (vector 1 2 3) always (> x 0) never (> x 5))") == true
    @test ev("(loop for x across (vector 1 2 3) thereis (> x 5))") === nothing
    @test ev("(loop named a for i from 1 to 3 do (when (= i 2) (return-from a :hit)))") == :hit
    @test occursin("block", cerr("(loop named a for i from 1 to 3 do (when (= i 2) (return i)))"))
    @test ev("(loop for (a b) in (vector) collect a)") == []
    @test occursin("on", cerr("(loop for x on (vector 1) do (print x))"))
    @test cerr("(loop for k being the hash-keys)") !== nothing
    @test cerr("(loop for x across)") !== nothing
    @test cerr("(loop for x across (vector 1) maximize)") !== nothing
    # phase 1 still behaves
    @test ev("(loop for i from 1 to 5 collect (* i i))") == [1, 4, 9, 16, 25]
end
