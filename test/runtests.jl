using Test
using Lia

# Migração CL (épico oou): só os testes do reader e do modelo de dados rodam
# por enquanto; os demais arquivos *_test.jl são da base Clojure e voltam
# reescritos pelas issues seguintes.
@testset "Lia" begin
    @test Lia isa Module
    include("reader_test.jl")
    include("reader_edge_test.jl")
    include("compiler_test.jl")
    include("compiler_edge_test.jl")
    include("compiler_names_test.jl")
    include("types_test.jl")
    include("types_edge_test.jl")
    include("defstruct_test.jl")
    include("defstruct_edge_test.jl")
    include("interop_test.jl")
    include("interop_edge_test.jl")
    include("interop_forms_test.jl")
    include("modules_test.jl")
    include("modules_edge_test.jl")
    include("declaim_test.jl")
    include("declaim_edge_test.jl")
    include("decl_inference_test.jl")
    include("defmethod_edge_test.jl")
    include("defmethod_test.jl")
    include("defmethod_eql_edge_test.jl")
    include("defmethod_struct_test.jl")
    include("core_test.jl")
    include("core_edge_test.jl")
    include("core_inference_test.jl")
    include("core_inference_edge_test.jl")
    include("narrow_test.jl")
    include("narrow_edge_test.jl")
    include("broadcast_test.jl")
    include("broadcast_edge_test.jl")
    include("programs_test.jl")
    include("loader_test.jl")
    include("loader_edge_test.jl")
    include("aot_test.jl")
    include("aot_edge_test.jl")
    include("startup_test.jl")
    include("include_lisp_test.jl")
    include("include_lisp_edge_test.jl")
    include("repl_test.jl")
    include("repl_tty_test.jl")
    include("install_test.jl")
end
