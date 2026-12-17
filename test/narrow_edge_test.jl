# Edge cases of narrow/widen/coerce.
using Test
using Lia

@testset "narrow edge cases" begin
    N = Lia.Prelude.narrow
    W = Lia.Prelude.widen
    ev(s, env=new_env()) = eval_string(s, env)

    @testset "empties" begin
        @test N(Any[]) isa Vector
        @test isempty(N(Any[]))
        @test N(Dict{Any,Any}()) isa AbstractDict
        @test isempty(N(Dict{Any,Any}()))
    end

    @testset "numeric promotion" begin
        @test N(Any[1, 2.0f0]) isa Vector{Float32}
        @test N(Any[1, 2.5, 3//2]) isa Vector{Float64}
        @test N(Any[1, 2im]) isa Vector{Complex{Int}}
        @test N(Any[Int8(1), Int64(2)]) isa Vector{Int64}
        @test N(Any[1.5, 2.5]) == [1.5, 2.5]
    end

    @testset "mixed and nil" begin
        @test N(Any[1, nothing]) isa Vector
        @test eltype(N(Any[1, nothing])) == Union{Int,Nothing} || eltype(N(Any[1, nothing])) === Any
        @test N(Any[1, nothing]) == Any[1, nothing]
        @test N(Any["a", "b"]) isa Vector{String}
        @test N(Any['a', 'b']) isa Vector{Char}
        @test N(Any[:a, :b]) isa Vector{Symbol}
        @test N(Any[true, false]) isa Vector{Bool}
        # Bool is not a number in Lia: it must not become 1 when mixed with Int
        r = N(Any[true, 1])
        @test r[1] === true
    end

    @testset "identity and non-mutation" begin
        v = [1.0, 2.0]
        @test N(v) === v
        a = Any[1, 2]
        r = N(a)
        @test a isa Vector{Any}
        @test a == Any[1, 2]
        @test r isa Vector{Int}
        r[1] = 99
        @test a[1] == 1   # copy, not alias
        @test N(nothing) === nothing
        @test N("abc") == "abc"
        @test N(:x) === :x
        @test N(1:3) == 1:3
    end

    @testset "matrix" begin
        @test N(Matrix{Any}([1 2.5; 3 4])) isa Matrix{Float64}
        m = N(Matrix{Any}([1 2; 3 4]))
        @test size(m) == (2, 2) && m == [1 2; 3 4]
        @test N(Array{Any,3}(fill(1.0, 2, 2, 2))) isa Array{Float64,3}
    end

    @testset "dict" begin
        @test N(Dict{Any,Any}(:a => 1.0, :b => 2)) isa Dict{Symbol,Float64}
        d = N(Dict{Any,Any}("a" => 1, "b" => 2.5))
        @test d isa Dict{String,Float64} && d["a"] == 1.0
        @test N(Dict{Any,Any}(1 => "x", 2 => "y")) isa Dict{Int,String}
        @test N(Dict{Any,Any}("a" => Any[1, 2])) isa Dict{String,Vector{Any}}
        dd = N(Dict{Any,Any}("a" => Any[1, 2], "b" => Any[3]), Symbol("deep"), true)
        @test dd isa Dict{String,Vector{Int}}
        @test dd["a"] == [1, 2]
    end

    @testset "deep" begin
        v = Any[Any[1, 2.5], Any[Any[3, 4]]]
        r = N(v, Symbol("deep"), true)
        @test r[1] isa Vector{Float64}
        @test r[2][1] isa Vector{Int}
        @test r[2] isa Vector{Vector{Int}}
        # without :deep the interior stays
        @test N(v)[1] isa Vector{Any}
        # dict inside a vector
        @test N(Any[Dict{Any,Any}("a" => 1)], Symbol("deep"), true)[1] isa Dict{String,Int}
    end

    @testset "argument errors" begin
        @test_throws ArgumentError N(Any[1], Symbol("deep"))
        @test_throws ArgumentError N(Any[1], Symbol("foo"), true)
    end

    @testset "deep via Lia" begin
        @test ev("(narrow (widen #(1 2.5)) :deep t)") isa Vector{Float64}
        @test ev("(narrow (widen #(1 2.5)) :deep nil)") isa Vector{Float64}
    end

    @testset "widen" begin
        @test W([1, 2]) isa Vector{Any}
        @test W([1 2; 3 4]) isa Matrix{Any}
        @test W(Dict("a" => 1)) isa Dict{Any,Any}
        @test W(nothing) === nothing
        @test W(3) == 3
        @test W(Any[1]) isa Vector{Any}
    end

    @testset "round-trip" begin
        for v in (Any[1, 2, 3], Any[1.5, 2], Any["a", "b"], Any[], Any[1, "a", nothing])
            @test W(N(v)) == v
            @test W(N(v)) isa Vector{Any}
        end
        m = Matrix{Any}([1 2; 3 4.5])
        @test W(N(m)) == m
        d = Dict{Any,Any}(:a => 1, :b => 2.5)
        @test W(N(d)) == d
    end

    @testset "BLAS" begin
        @test ev("(norm (narrow (widen #(3 4))))") == 5.0
        @test ev("(dot (narrow (widen #(1 2))) (narrow (widen #(3 4))))") == 11
    end
end

@testset "coerce edge cases" begin
    ev(s, env=new_env()) = eval_string(s, env)
    @test ev("(coerce #(1 2) '(vector double-float))") == [1.0, 2.0]
    @test ev("(coerce #() '(vector double-float))") isa Vector{Float64}
    @test_throws InexactError ev("(coerce #(1.5 2.5) '(vector fixnum))")
    @test ev("(coerce 1 'double-float)") === 1.0
    @test_throws ArgumentError ev("(coerce 3 '(nonexistent double-float))")
end
