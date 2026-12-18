using Lia

# Runs test/programs/NAME.lisp in a clean environment and returns what was
# printed to stdout; each program is compared with NAME.out.
function run_program(path)
    mktemp() do p, io
        redirect_stdout(io) do
            @test Lia.load_file(path, Lia.new_env())
        end
        flush(io)
        read(p, String)
    end
end

@testset "integration programs" begin
    dir = joinpath(@__DIR__, "programs")
    progs = sort([f for f in readdir(dir) if endswith(f, ".lisp")])
    @test length(progs) >= 5
    for f in progs
        name = splitext(f)[1]
        @testset "$name" begin
            expected = read(joinpath(dir, name * ".out"), String)
            @test run_program(joinpath(dir, f)) == expected
        end
    end
    # two environments do not share user definitions
    @testset "isolation between runs" begin
        run_program(joinpath(dir, "fatorial.lisp"))
        env = Lia.new_env()
        @test_throws Lia.UndefinedSymbolError Lia.eval_string("(fat 3)", env)
    end
end
