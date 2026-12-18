# Prelude type stability: with typed vectors, inference gives a concrete type.
using Test
using Lia

@testset "core type stability" begin
    P = Lia.Prelude

    v = [1.0, 2.0, 3.0]
    iv = [1, 2, 3]
    m = rand(3, 3)
    one_plus = getfield(P, Symbol("1+"))
    # return types inferred from f(args...)
    rt(f, args...) = Base.return_types(f, typeof.(args))[1]

    # concrete: @inferred fails if the inferred type is not concrete
    @testset "concrete return" begin
        @test @inferred(P.mapcar(x -> 2x, v)) isa Vector{Float64}
        @test @inferred(P.mapcar(x -> 2x, iv)) isa Vector{Int}
        @test @inferred(P.mapcar((x, y) -> x + y, v, v)) isa Vector{Float64}
        @test @inferred(P.mapcar(x -> 2x, Float64[])) == Float64[]
        @test @inferred(P.mapcan(x -> [x], v)) == v
        @test @inferred(P.filter(x -> x > 1, v)) == [2.0, 3.0]
        @test @inferred(P.reduce(+, v)) === 6.0
        @test @inferred(P.reduce(+, iv)) === 6
        @test @inferred(P.reduce(+, v, Symbol("initial-value"), 0.0)) === 6.0
        @test @inferred(P.aref(m, 1, 2)) isa Float64
        @test @inferred(P.aref(v, 2)) === 2.0
        @test @inferred(P.elt(v, 1)) === 1.0
        @test @inferred(P.subseq(v, 1, 2)) == [1.0, 2.0]
        @test @inferred(P.subseq(v, 2)) == [2.0, 3.0]
        @test @inferred(P.rest(v)) == [2.0, 3.0]
        @test @inferred(P.reverse(v)) == [3.0, 2.0, 1.0]
        @test @inferred(P.append(v, v)) isa Vector{Float64}
        @test @inferred(P.sort(v)) == v
        @test @inferred(P.sort(v, (a, b) -> a > b)) == [3.0, 2.0, 1.0]
        @test @inferred(P.length(v)) === 3
        @test @inferred(P.count_if(x -> x > 1, v)) === 2
        @test @inferred(P.every(x -> x > 0, v)) === true
        @test @inferred(P.mean(v)) === 2.0
        @test @inferred(one_plus(1.5)) === 2.5
        @test @inferred(P.iota(4)) isa Vector{Int}
        @test @inferred(P.linspace(0, 1, 5)) isa Vector{Float64}
        @test @inferred(P.make_array((2, 2))) isa Matrix{Float64}
    end

    # nil is a possible value: the return is Union{Nothing,T}, never Any
    @testset "explicit nil (small Union)" begin
        @test rt(P.first, v) == Union{Nothing,Float64}
        @test rt(P.last, v) == Union{Nothing,Float64}
        @test rt(P.find, 2.0, v) == Union{Nothing,Float64}
        @test rt(P.position, 2.0, v) == Union{Nothing,Int}
        @test rt(P.member, 2.0, v) == Union{Nothing,Vector{Float64}}
    end

    @testset "semantics preserved" begin
        @test P.mapcar(x -> x, nothing) == []
        @test P.mapcan(x -> [x, x], [1, 2]) == [1, 1, 2, 2]
        @test P.mapcan(x -> [x], Int[]) == Int[]
        @test P.mapcan(x -> [x], nothing) == []
        @test P.reduce(-, [1, 2, 3], Symbol("from-end"), true) == 2
        @test P.reduce(-, [1, 2, 3], Symbol("from-end"), nothing) == -4
        @test P.reduce(+, Int[], Symbol("initial-value"), 7) == 7
        @test P.reduce(+, [1, 2], Symbol("initial-value"), 7) == 10
        @test_throws ArgumentError P.reduce(+, [1], :foo, 1)
    end
end
