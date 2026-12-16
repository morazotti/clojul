using Clojul

# Executa test/programs/NOME.clj num namespace limpo e devolve o que foi impresso em stdout.
function run_program(path)
    reset_namespaces!()
    src = read(path, String)
    out = mktemp() do p, io
        redirect_stdout(io) do
            eval_string(src)
        end
        flush(io)
        read(p, String)
    end
    out
end

@testset "programas de integração" begin
    dir = joinpath(@__DIR__, "programs")
    progs = sort([f for f in readdir(dir) if endswith(f, ".clj")])
    @test length(progs) >= 4
    for f in progs
        name = splitext(f)[1]
        @testset "$name" begin
            expected = read(joinpath(dir, name * ".out"), String)
            @test run_program(joinpath(dir, f)) == expected
        end
    end
end

@testset "REPL com entrada simulada" begin
    if isdefined(Clojul, :repl)
        sess(input; kw...) = (reset_namespaces!(); out = IOBuffer();
                              Clojul.repl(IOBuffer(input), out; kw...); String(take!(out)))
        @test sess("(+ 1 2)\n"; prompt=false) == "3\n"
        # programa inteiro, multi-linha, definições persistem entre entradas
        s = sess("""
        (defn fib [n]
          (if (< n 2)
            n
            (+ (fib (- n 1)) (fib (- n 2)))))
        (fib 15)
        (loop [i 0 s 0]
          (if (> i 10) s (recur (inc i) (+ s i))))
        (map fib (range 8))
        """; prompt=false)
        @test endswith(s, "610\n66\n(0 1 1 2 3 5 8 13)\n")
        # erro no meio não encerra; *1 e *e
        s = sess("1\n(foo)\n(+ *1 10)\n:quit\n(+ 1 1)\n"; prompt=false)
        @test occursin("11\n", s)
        @test occursin("foo", s)
        @test !occursin("\n2\n", s)       # nada depois de :quit
        # prompt
        @test startswith(sess("(+ 1 1)\n"), "user=> 2\n")
        @test occursin("#_=>", sess("(+ 1\n 2)\n"))
    else
        @info "Clojul.repl ausente neste branch (d7b.10 ainda não integrada); teste de REPL pulado"
    end
end
