using Test
using Clojul

# executa o REPL sobre uma entrada de texto; devolve a saída (stdout+erros)
function _repl_run(input)
    Clojul.reset_namespaces!()
    out = IOBuffer()
    Clojul.repl(IOBuffer(input), out; prompt=false)
    String(take!(out))
end

@testset "REPL e linha de comando" begin
    @testset "input_complete" begin
        @test Clojul.input_complete("(+ 1 2)")
        @test !Clojul.input_complete("(+ 1")
        @test !Clojul.input_complete("[1 {:a")
        @test !Clojul.input_complete("\"abc")
        @test Clojul.input_complete(")")      # erro real, não incompleto
        @test Clojul.input_complete("")
    end

    @testset "avalia e imprime" begin
        @test _repl_run("(+ 1 2)\n") == "3\n"
        @test _repl_run("(def x 4)\n(* x x)\n") == "#'user/x\n16\n" ||
              endswith(_repl_run("(def x 4)\n(* x x)\n"), "16\n")
        @test _repl_run("\"oi\"\n:k\nnil\n") == "\"oi\"\n:k\nnil\n"
    end

    @testset "multi-linha" begin
        @test _repl_run("(defn dobra [x]\n  (* x 2))\n(dobra\n  21)\n") |> o -> endswith(o, "42\n")
        @test _repl_run("[1 2\n 3]\n") == "[1 2 3]\n"
        @test _repl_run("(+ 1 2) (+ 3 4)\n") == "3\n7\n"
    end

    @testset "erros não encerram" begin
        o = _repl_run("(foo)\n(+ 1 2)\n")
        @test occursin("foo", o) && endswith(o, "3\n")
        o = _repl_run("(/ 1 0)\n(+ 1 1)\n")
        @test occursin("Erro", o) && endswith(o, "2\n")
        o = _repl_run(")\n(+ 1 1)\n")
        @test occursin("Erro de leitura", o) && endswith(o, "2\n")
        # entrada que acaba no meio de uma forma: reporta e termina
        @test occursin("Erro de leitura", _repl_run("(+ 1"))
    end

    @testset "*1 *2 *3 *e" begin
        @test _repl_run("1\n2\n3\n[*1 *2 *3]\n") == "1\n2\n3\n[3 2 1]\n"
        @test endswith(_repl_run("(/ 1 0)\n(class *e)\n"), "\n") &&
              occursin("DivideError", _repl_run("(/ 1 0)\n(str *e)\n"))
        @test _repl_run("*1\n") == "nil\n"
        # erro não altera *1
        @test endswith(_repl_run("5\n(foo)\n*1\n"), "5\n")
    end

    @testset "sair" begin
        @test _repl_run("1\n:quit\n2\n") == "1\n"
        @test _repl_run("1\n(exit)\n2\n") == "1\n"
    end

    @testset "run_file e main" begin
        mktempdir() do d
            f = joinpath(d, "ok.clj")
            write(f, "(def a 2)\n(def b (+ a 40))\n")
            Clojul.reset_namespaces!()
            @test Clojul.run_file(f)
            @test eval_string("b") == 42

            bad = joinpath(d, "bad.clj")
            write(bad, "(def a 1)\n\n(foo)\n")
            err = IOBuffer()
            @test !Clojul.run_file(bad; err)
            @test occursin("bad.clj:3", String(take!(err)))

            write(bad, "(def a 1)\n(def b\n")
            err = IOBuffer()
            @test !Clojul.run_file(bad; err)
            @test occursin("bad.clj:", String(take!(err)))

            err = IOBuffer()
            @test !Clojul.run_file(joinpath(d, "nada.clj"); err)
            @test Clojul.main([f]) == 0
            @test Clojul.main([bad]) == 1
            @test Clojul.main(["--bogus"]) == 2
        end
    end
end
