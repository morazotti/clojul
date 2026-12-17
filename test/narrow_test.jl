# narrow/widen/coerce: explicit conversion at the boundaries with Julia.
using Test
using Lia

@testset "narrow" begin
    ev(s, env=new_env()) = eval_string(s, env)

    @test ev("(narrow (mapcar (lambda (x) x) #(1.0 2.0)))") isa Vector{Float64}
    @test ev("(narrow #(1.0 2.0))") isa Vector{Float64}
    @test ev("(narrow (widen #(1 2.5)))") isa Vector{Float64}
    @test ev("(narrow (widen #(1 2)))") isa Vector{Int}
    @test ev("(narrow (widen #(1 \"a\")))") isa Vector{Any}
    @test ev("(narrow nil)") === nothing
    @test ev("(narrow 3)") == 3

    @testset "dict and nested" begin
        d = Lia.Prelude.narrow(Dict{Any,Any}("a" => 1, "b" => 2))
        @test d isa Dict{String,Int}
        @test Lia.Prelude.narrow(Dict{Any,Any}(:a => 1, "b" => 2)) isa Dict{Any,Int}
        v = Any[Any[1, 2], Any[3, 4]]
        @test Lia.Prelude.narrow(v) isa Vector{Vector{Any}}
        @test Lia.Prelude.narrow(v, Symbol("deep"), true) isa Vector{Vector{Int}}
        m = Matrix{Any}([1 2; 3 4])
        @test Lia.Prelude.narrow(m) isa Matrix{Int}
    end

    @testset "coerce with a specifier" begin
        r = ev("(coerce #(1 2) '(vector double-float))")
        @test r isa Vector{Float64} && r == [1.0, 2.0]
        @test ev("(coerce (widen #(1 2)) '(vector single-float))") isa Vector{Float32}
        @test ev("(coerce 3 'double-float)") === 3.0
        @test ev("(coerce 3 'float)") === 3.0
        @test_throws ArgumentError ev("(coerce 3 'nao-existe)")
        @test ev("(coerce #(1 2) '(array single-float (*)))") isa Vector{Float32}
        @test_throws ArgumentError ev("(coerce #(1 2) '(array single-float (* *)))")
    end

    @testset "usage and round-trip" begin
        @test ev("(norm (narrow (widen #(3.0 4.0))))") == 5.0
        v = Any[1, 2.5, 3]
        @test Lia.Prelude.widen(Lia.Prelude.narrow(v)) == v
        @test Lia.Prelude.widen(Lia.Prelude.narrow(v)) isa Vector{Any}
        d = Dict{Any,Any}("a" => 1)
        @test Lia.Prelude.widen(Lia.Prelude.narrow(d)) == d
    end
end
