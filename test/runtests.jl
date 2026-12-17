using Test
using Clojul

@testset "Clojul" begin
    @test Clojul isa Module
    include("data_test.jl")
    include("reader_test.jl")
    include("data_edge_test.jl")
    include("reader_edge_test.jl")
    include("analyzer_test.jl")
    include("core_test.jl")
    include("core_edge_test.jl")
    include("emitter_test.jl")
    include("emitter_edge_test.jl")
    include("fastpaths_test.jl")
    include("fastpaths_edge_test.jl")
    include("namespace_test.jl")
    include("namespace_edge_test.jl")
    include("macro_test.jl")
    include("macro_edge_test.jl")
    include("loader_test.jl")
    include("loader_edge_test.jl")
    include("core_clj_test.jl")
    include("core_clj_edge_test.jl")
    include("repl_test.jl")
    include("repl_edge_test.jl")
    include("repl_tty_test.jl")
    include("core_natives_test.jl")
    include("print_limits_test.jl")
    include("programs_test.jl")
end
