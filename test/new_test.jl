using Test
using Lia

@testset "lia new" begin
    mktempdir() do tmp
        dir = Lia.new_project(joinpath(tmp, "meu-proj"))
        @test isfile(joinpath(dir, "Project.toml"))
        @test isfile(joinpath(dir, "src", "main.lisp"))
        @test isfile(joinpath(dir, ".gitignore"))
        @test isfile(joinpath(dir, "README.md"))
        toml = Base.parsed_toml(joinpath(dir, "Project.toml"))
        @test toml["name"] == "meu-proj"
        u = Base.UUID(toml["uuid"])
        @test toml["uuid"][15] == '4'          # version 4
        @test toml["uuid"][20] in "89ab"       # RFC 4122 variant

        # the generated program runs
        @test Lia.main(["new"]) == 2
        @test success(pipeline(`$(Base.julia_cmd()) --startup-file=no --project=$(dirname(@__DIR__)) -e "using Lia; exit(Lia.main(ARGS))" -- $(joinpath(dir, "src", "main.lisp"))`; stdout=devnull))

        # refuses a non-empty folder, bad names and files
        @test_throws ErrorException Lia.new_project(dir)
        @test_throws ErrorException Lia.new_project(joinpath(tmp, "1abc"))
        @test_throws ErrorException Lia.new_project(joinpath(tmp, "a b"))
        # an empty existing folder is fine
        empty = mkpath(joinpath(tmp, "vazio"))
        @test Lia.new_project(empty) == empty
        @test Lia.main(["new", dir]) == 1
    end
end
