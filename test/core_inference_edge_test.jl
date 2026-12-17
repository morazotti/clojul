# Bordas da type stability do Prelude: vazios, nil, listas (Expr), kw inválidas.
using Test
using Lia

@testset "core type stability: bordas" begin
    P = Lia.Prelude
    IV = Symbol("initial-value"); FE = Symbol("from-end")
    rt(f, types...) = Base.return_types(f, Tuple{types...})[1]

    @testset "mapcar" begin
        @test @inferred(P.mapcar(x -> 2x, Float64[])) isa Vector{Float64}
        @test @inferred(P.mapcar(x -> 2x, Int[])) isa Vector{Int}
        @test rt(P.mapcar, typeof(sin), Vector{Float64}) == Vector{Float64}
        @test P.mapcar(x -> x, nothing) == []
        @test P.mapcar(x -> x, Any[]) == []
        @test P.mapcar(x -> x + 1, Expr(:list, 1, 2)) == [2, 3]
        @test P.mapcar((x, y) -> x + y, Float64[], Float64[]) == Float64[]
        @test P.mapcar((x, y) -> x + y, [1, 2, 3], [10, 20]) == [11, 22]
        @test P.mapcar(x -> x > 1, [1, 2]) isa Vector{Bool}
        @test P.mapcar(x -> x, 1:3) == [1, 2, 3]
    end

    @testset "mapcan" begin
        @test P.mapcan(x -> [x], Float64[]) == Float64[]
        @test P.mapcan(x -> Int[], [1, 2]) == Int[]
        @test @inferred(P.mapcan(x -> [x, x], [1, 2])) == [1, 1, 2, 2]
        @test P.mapcan(x -> [x], Expr(:list, 1, 2)) == [1, 2]
        @test P.mapcan(x -> nothing, [1, 2]) == []
        @test P.mapcan(x -> x == 1 ? [1] : [2.5], [1, 2]) == [1, 2.5]
        @test P.mapcan((x, y) -> [x, y], [1, 2], [3, 4]) == [1, 3, 2, 4]
        @test P.mapcan(x -> Any[x], Any[1, "a"]) == [1, "a"]
    end

    @testset "reduce" begin
        # kw inválidas / mal formadas
        @test_throws ArgumentError P.reduce(+, [1], :foo, 1)
        @test_throws ArgumentError P.reduce(+, [1], :foo, 1, IV, 0)
        @test_throws ArgumentError P.reduce(+, [1], IV)
        @test_throws ArgumentError P.reduce(+, Int[], :foo, 1)
        # from-end
        @test P.reduce(-, [10, 3, 2], FE, true) == 9
        @test P.reduce(-, [10, 3, 2], FE, false) == 5
        @test P.reduce(vcat, [[1], [2], [3]], FE, true) == [1, 2, 3]
        @test P.reduce(+, [5], FE, true) == 5
        @test P.reduce(() -> 0, Int[], FE, true) == 0
        @test P.reduce(() -> 0, Int[]) == 0
        # kw nos dois formatos concordam
        @test P.reduce(+, [1, 2, 3], IV, 10, FE, true) == 16
        @test P.reduce(-, [1, 2, 3], FE, true, IV, 0) == P.reduce(-, [1, 2, 3], IV, 0, FE, true)
        # initial-value tipado: float com vetor de int, vazio com init
        @test P.reduce(+, [1, 2], Symbol("initial-value"), 0.5) === 3.5
        # init de outro tipo que o eltype: o ramo vazio/f() deixa uma Union pequena, nunca Any
        let T = rt(P.reduce, typeof(+), Vector{Int}, Symbol, Float64)
            @test T !== Any && T <: Union{Int,Float64}
        end
        @test P.reduce(+, Float64[], IV, 0.0) === 0.0
        @test P.reduce(+, nothing, IV, 3) == 3
        @test P.reduce(max, [3, 9, 2]) == 9
        @test P.reduce(+, [1.0, 2.0], IV, 0.0) === 3.0
        @test rt(P.reduce, typeof(+), Vector{Float64}, Symbol, Float64) === Float64
    end

    @testset "estabilidade em vazios e nil" begin
        @test rt(P.filter, typeof(isodd), Vector{Int}) <: AbstractVector
        @test P.filter(x -> x > 1, Float64[]) == Float64[]
        @test P.sort(Float64[]) == Float64[]
        @test P.reverse(Int[]) == Int[]
        @test P.append(Float64[], Float64[]) isa Vector{Float64}
        @test P.subseq(Float64[], 1, 0) isa Vector{Float64}
    end
end
