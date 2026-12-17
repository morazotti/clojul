using Clojul

# Executa test/programs/NOME.lisp num ambiente limpo e devolve o que foi
# impresso em stdout; cada programa é comparado com NOME.out.
function run_program(path)
    mktemp() do p, io
        redirect_stdout(io) do
            @test Clojul.load_file(path, Clojul.new_env())
        end
        flush(io)
        read(p, String)
    end
end

@testset "programas de integração" begin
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
    # dois ambientes não compartilham definições de usuário
    @testset "isolamento entre execuções" begin
        run_program(joinpath(dir, "fatorial.lisp"))
        env = Clojul.new_env()
        @test_throws UndefVarError Clojul.eval_string("(fat 3)", env)
    end
end
