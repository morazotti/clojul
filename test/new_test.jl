using Test

# `lia new NAME`: project skeleton. Subprocess, temporary directory.
@testset "lia new" begin
  lia = joinpath(dirname(@__DIR__), "bin", "lia")
  mktempdir() do tmp
    run_new(args...) = begin
      err = IOBuffer()
      p = run(pipeline(ignorestatus(setenv(`$lia new $args`; dir=tmp)); stdout=devnull, stderr=err))
      (p.exitcode, String(take!(err)))
    end
    @test run_new("foo")[1] == 0
    for f in ("Project.toml", "src/main.lia", "README.md", ".gitignore")
      @test isfile(joinpath(tmp, "foo", f))
    end
    proj = read(joinpath(tmp, "foo", "Project.toml"), String)
    @test occursin("name = \"foo\"", proj)
    m = match(r"uuid = \"([0-9a-f-]{36})\"", proj)
    @test m !== nothing && Base.UUID(m[1]).value >> 76 & 0xf == 4
    @test strip(read(setenv(`$lia src/main.lia`; dir=joinpath(tmp, "foo")), String)) == "Hello from foo"
    # a second project gets another uuid
    run_new("bar")
    @test match(r"uuid = \"(.*)\"", read(joinpath(tmp, "bar", "Project.toml"), String))[1] != m[1]
    # refuses a non-empty directory and leaves it alone
    code, err = run_new("foo")
    @test code == 1 && occursin("already exists", err)
    mkdir(joinpath(tmp, "empty"))
    @test run_new("empty")[1] == 0                        # an empty directory is fine
    # invalid names and missing argument
    for bad in ("1x", "a/b", "a b", ".x", "", "foo2\n")
      code, err = run_new(bad)
      @test code == 2 && occursin("invalid project name", err)
    end
    @test run_new()[1] == 2
    @test run_new("a", "b")[1] == 2
    @test !ispath(joinpath(tmp, "a"))
    @test !ispath(joinpath(tmp, "foo2\n"))
  end
end
