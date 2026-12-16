# Casos de borda do REPL e da linha de comando (src/repl.jl, bin/clojul).
using Test
using Clojul

function _redge_run(input)
    Clojul.reset_namespaces!()
    out = IOBuffer()
    Clojul.repl(IOBuffer(input), out; prompt=false)
    String(take!(out))
end

const _CLOJUL_BIN = joinpath(@__DIR__, "..", "bin", "clojul")

# roda bin/clojul; devolve (stdout, stderr, código de saída)
function _redge_cli(args::Vector{String}; stdin_text="")
    out, err = IOBuffer(), IOBuffer()
    p = run(pipeline(ignorestatus(`$_CLOJUL_BIN $args`); stdin=IOBuffer(stdin_text), stdout=out, stderr=err))
    (String(take!(out)), String(take!(err)), p.exitcode)
end

@testset "REPL bordas" begin
    @testset "continuação: strings, comentários, delimitadores" begin
        @test _redge_run("\"a\nb\"\n") == "\"a\\nb\"\n"
        @test _redge_run("\"a)\"\n") == "\"a)\"\n"
        @test _redge_run("(+ 1 2 ; fim\n)\n") == "3\n"
        @test _redge_run("; so comentario\n(+ 1 2) ; x\n") == "3\n"
        @test _redge_run("{:a 1\n :b 2}\n") == "{:a 1, :b 2}\n"
        @test _redge_run("#{1\n2}\n") |> o -> occursin("1", o) && occursin("2", o)
        @test _redge_run("(+ 1 2)   \n\n\n(+ 3 4)\n") == "3\n7\n"
        @test _redge_run("\\a\n#_ (foo)\n3\n") == "\\a\n3\n"
        @test Clojul.input_complete("; só comentário")
        @test !Clojul.input_complete("(a ; )")
        @test !Clojul.input_complete("#{1")
    end

    @testset "erros" begin
        # leitura inválida (mapa ímpar) não prende o REPL em modo de continuação
        o = _redge_run("{:a 1 :b}\n(+ 1 1)\n")
        @test occursin("Erro de leitura", o) && endswith(o, "2\n")
        # erro em macro (expansão) e em execução
        o = _redge_run("(defmacro m [] '(/ 1 0))\n(m)\n(+ 1 1)\n")
        @test occursin("DivideError", o) && endswith(o, "2\n")
        # vários erros seguidos
        o = _redge_run("(foo)\n(bar)\n(baz)\n7\n")
        @test Base.count("Erro", o) == 3 && endswith(o, "7\n")
        # erro no meio de uma linha com várias formas: as demais ainda rodam
        o = _redge_run("1 (foo) 3\n")
        @test startswith(o, "1\n") && endswith(o, "3\n")
        # *e guarda a exceção; *1 sobrevive
        @test _redge_run("(/ 1 0)\n(str *e)\n") |> o -> Base.count("DivideError", o) >= 2
        @test endswith(_redge_run("5\n(/ 1 0)\n*1\n"), "5\n")
        # *e depois de erro de leitura
        @test occursin("delimitador", split(_redge_run(")\n(str *e)\n"), "\n")[end-1])
    end

    @testset "*1 *2 *3 e ns" begin
        @test _redge_run("1\n2\n3\n4\n[*1 *2 *3]\n") == "1\n2\n3\n4\n[4 3 2]\n"
        @test _redge_run("(+ 1 2)\n(* *1 10)\n") == "3\n30\n"
        # nil também é resultado
        @test _redge_run("1\nnil\n[*1 *2]\n") == "1\nnil\n[nil 1]\n"
        # trocar de ns mantém o REPL funcionando
        o = _redge_run("(ns foo.bar)\n(def y 3)\n(* y y)\n")
        @test endswith(o, "9\n")
        @test endswith(_redge_run("(ns foo.bar)\n1\n*1\n"), "1\n1\n")
    end

    @testset "sair" begin
        @test _redge_run("  :quit  \n3\n") == ""
        @test _redge_run("1\n(quit)\n2\n") == "1\n"
        @test _redge_run("1\n:q\n2\n") == "1\n"
        # :quit dentro de forma incompleta não sai
        @test _redge_run("(str \":quit\"\n)\n") == "\":quit\"\n"
        # EOF sem newline final
        @test _redge_run("(+ 1 2)") == "3\n"
        @test _redge_run("") == ""
    end

    @testset "prompt" begin
        Clojul.reset_namespaces!()
        out = IOBuffer()
        Clojul.repl(IOBuffer("(+ 1\n2)\n"), out; prompt=true)
        s = String(take!(out))
        @test occursin("user=> ", s) && occursin("#_=> ", s) && occursin("3\n", s)
    end
end

@testset "linha de comando bordas" begin
    mktempdir() do d
        f(name, text) = (p = joinpath(d, name); write(p, text); p)

        @testset "run_file" begin
            Clojul.reset_namespaces!()
            @test Clojul.run_file(f("empty.clj", ""))
            @test Clojul.run_file(f("c.clj", "; so comentario\n"))
            @test Clojul.run_file(f("crlf.clj", "(def w\r\n 5)\r\n"))
            @test eval_string("w") == 5
            Clojul.reset_namespaces!()
            @test Clojul.run_file(f("ns.clj", "(ns k)\n(def q 7)\n"))
            @test eval_string("q") == 7
            # erro de execução: linha de início da forma, mesmo após string multi-linha
            err = IOBuffer()
            p = f("e.clj", "\n\n(def s \"x\ny\")\n(def z (/ 1 0))\n")
            @test !Clojul.run_file(p; err)
            @test occursin("e.clj:5", String(take!(err)))
            # parar no primeiro erro: forma seguinte não roda
            Clojul.reset_namespaces!()
            err = IOBuffer()
            @test !Clojul.run_file(f("stop.clj", "(def a 1)\n(foo)\n(def b 2)\n"); err)
            @test eval_string("a") == 1
            @test_throws Exception eval_string("b")
            # ')' sobrando: arquivo:linha:coluna
            err = IOBuffer()
            @test !Clojul.run_file(f("stray.clj", "(def a 1) )"); err)
            @test occursin("stray.clj:1:11", String(take!(err)))
        end

        @testset "bin/clojul" begin
            o, e, rc = _redge_cli([f("a.clj", "(println \"oi\")\n(println *command-line-args*)\n"), "x", "y"])
            @test rc == 0 && o == "oi\n(\"x\" \"y\")\n"
            o, e, rc = _redge_cli([f("bad.clj", "(def a 1)\n(foo)\n")])
            @test rc == 1 && occursin("bad.clj:2", e)
            o, e, rc = _redge_cli([joinpath(d, "nope.clj")])
            @test rc == 1 && occursin("não encontrado", e)

            # -e
            @test _redge_cli(["-e", "(+ 1 2)"])[[1, 3]] == ("3\n", 0)
            @test _redge_cli(["-e", "(+ 1 2) (str \"a\")"])[[1, 3]] == ("3\n\"a\"\n", 0)
            o, e, rc = _redge_cli(["-e", "(foo"])
            @test rc == 1 && occursin("Erro de leitura", e)
            o, e, rc = _redge_cli(["-e", "(/ 1 0)"])
            @test rc == 1 && occursin("DivideError", e)
            @test _redge_cli(["-e"])[3] == 2

            # -h e opção desconhecida
            o, e, rc = _redge_cli(["-h"])
            @test rc == 0 && occursin("uso:", o)
            o, e, rc = _redge_cli(["--bogus"])
            @test rc == 2 && occursin("opção desconhecida", e)

            # REPL via pipe
            o, e, rc = _redge_cli(String[]; stdin_text="(+ 1 2)\n(foo)\n(* 2\n3)\n")
            @test rc == 0 && occursin("3", o) && occursin("6", o) && occursin("foo", o)
            # EOF no meio de forma: reporta e termina
            o, e, rc = _redge_cli(String[]; stdin_text="(+ 1\n")
            @test rc == 0 && occursin("Erro de leitura", o * e)

            # -i: carrega o arquivo e continua no REPL com seus defs
            p = f("n.clj", "(ns k)\n(def q 7)\n")
            o, e, rc = _redge_cli(["-i", p]; stdin_text="(+ q 1)\n")
            @test rc == 0 && occursin("8", o)
            # -i com arquivo ruim: REPL ainda abre, saída 1
            o, e, rc = _redge_cli(["-i", f("bad2.clj", "(foo)\n")]; stdin_text="(+ 1 1)\n")
            @test rc == 1 && occursin("2", o) && occursin("bad2.clj:1", o * e)
            @test _redge_cli(["-i"])[3] == 2
        end
    end
end
