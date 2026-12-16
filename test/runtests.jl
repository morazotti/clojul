using Test
using Clojul

@testset "Clojul" begin
    @test Clojul isa Module
    include("data_test.jl")
end
