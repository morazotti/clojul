using Test
using Lia

# lead-margaret-0ka: import-julia/using as seen by the user: third-party package
# on the LOAD_PATH, missing package, file (lia file.lisp) and REPL, via the
# bin/lia binary. An old installed 'lia' (without import-julia) gives
# "UndefinedSymbolError: undefined symbol: import_julia"; see the issue note.
@testset "import-julia/using: third-party package and binary" begin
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

        # third-party package (on the LOAD_PATH), with alias and with using
        ok, out = run_lia("-e", "(import-julia Fake0ka :as f) (f:dobro 4)")
        @test ok && endswith(strip(out), "8")
        ok, out = run_lia("-e", "(using Fake0ka) (dobro 4)")
        @test ok && endswith(strip(out), "8")

        # file
        f = joinpath(tmp, "a.lisp")
        write(f, "(import-julia Fake0ka :as f)\n(println (f:dobro 5))\n(using Statistics)\n(println (mean #(1 2 3)))\n")
        ok, out = run_lia(f)
        @test ok && occursin("10", out) && occursin("2.0", out)

        # missing package: clear error, in -e, in the file and in the REPL
        for (name, args, input) in (("-e", ["-e", "(using NaoExisteXyz)"], ""),
                                    ("file", [(write(joinpath(tmp, "b.lisp"), "(import-julia NaoExisteXyz :as n)\n"); joinpath(tmp, "b.lisp"))], ""),
                                    ("repl", String[], "(using NaoExisteXyz)\n"))
            _, out = run_lia(args...; input)
            @test occursin("ModuleLoadError", out) && occursin("NaoExisteXyz", out)
            @test !occursin("undefined symbol", out)
        end

        # REPL: import-julia and using work
        _, out = run_lia(; input = "(import-julia Fake0ka :as f)\n(f:dobro 21)\n")
        @test occursin("42", out)
    end
end
