using Test
using Lia

# lead-margaret-0ka: import-julia/using vistos pelo usuário: pacote de terceiros
# no LOAD_PATH, pacote ausente, arquivo (lia arquivo.lisp) e REPL, via o binário
# de bin/lia. Um 'lia' instalado antigo (sem import-julia) dá
# "UndefinedSymbolError: símbolo indefinido: import_julia"; ver a nota da issue.
@testset "import-julia/using: pacote de terceiros e binário" begin
    root = dirname(@__DIR__)
    lia = joinpath(root, "bin", "lia")
    mktempdir() do tmp
        pkg = joinpath(tmp, "Fake0ka")
        mkpath(joinpath(pkg, "src"))
        write(joinpath(pkg, "Project.toml"),
              "name = \"Fake0ka\"\nuuid = \"5a0c6a1e-0b0f-4f5e-9d3a-a0a0a0a0a0a0\"\nversion = \"0.1.0\"\n")
        write(joinpath(pkg, "src", "Fake0ka.jl"), "module Fake0ka\nexport dobro\ndobro(x) = 2x\nend\n")

        run_lia(args...; input = "") = withenv("JULIA_PROJECT" => nothing, "JULIA_LOAD_PATH" => nothing) do
            out = IOBuffer()
            ok = success(pipeline(Cmd(`$lia $args`; env = Dict("JULIA_LOAD_PATH" => "@$(Sys.iswindows() ? ';' : ':')$tmp$(Sys.iswindows() ? ';' : ':')@stdlib")),
                                  stdin = IOBuffer(input), stdout = out, stderr = out))
            (ok, String(take!(out)))
        end

        # pacote de terceiros (no LOAD_PATH), com alias e com using
        ok, out = run_lia("-e", "(import-julia Fake0ka :as f) (f:dobro 4)")
        @test ok && endswith(strip(out), "8")
        ok, out = run_lia("-e", "(using Fake0ka) (dobro 4)")
        @test ok && endswith(strip(out), "8")

        # arquivo
        f = joinpath(tmp, "a.lisp")
        write(f, "(import-julia Fake0ka :as f)\n(println (f:dobro 5))\n(using Statistics)\n(println (mean #(1 2 3)))\n")
        ok, out = run_lia(f)
        @test ok && occursin("10", out) && occursin("2.0", out)

        # pacote ausente: erro claro, no -e, no arquivo e no REPL
        for (name, args, input) in (("-e", ["-e", "(using NaoExisteXyz)"], ""),
                                    ("arquivo", [(write(joinpath(tmp, "b.lisp"), "(import-julia NaoExisteXyz :as n)\n"); joinpath(tmp, "b.lisp"))], ""),
                                    ("repl", String[], "(using NaoExisteXyz)\n"))
            _, out = run_lia(args...; input)
            @test occursin("ModuleLoadError", out) && occursin("NaoExisteXyz", out)
            @test !occursin("símbolo indefinido", out)
        end

        # REPL: import-julia e using funcionam
        _, out = run_lia(; input = "(import-julia Fake0ka :as f)\n(f:dobro 21)\n")
        @test occursin("42", out)
    end
end
