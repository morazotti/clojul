using Test
using Clojul

# avalia no REPL (com *print-length* padrão 100) ou como script (nil)
function _pl_repl(input)
    Clojul.reset_namespaces!()
    out = IOBuffer()
    Clojul.repl(IOBuffer(input), out; prompt=false)
    String(take!(out))
end
function _pl_eval(src)
    Clojul.reset_namespaces!()
    ns = Clojul.current_ns()
    r = nothing
    for f in Clojul.read_all(src)
        r = Clojul.eval_form(f, ns)
    end
    r
end
_pl(src) = print_str(_pl_eval(src))

@testset "*print-length* e *print-level*" begin
    @testset "padrão nil fora do REPL" begin
        @test _pl("(range 150)") |> s -> !occursin("...", s)
    end
    @testset "print-length" begin
        @test _pl("(set! *print-length* 3) (range 10)") == "(0 1 2 ...)"
        @test _pl("(set! *print-length* 3) [1 2 3 4]") == "[1 2 3 ...]"
        @test _pl("(set! *print-length* 3) [1 2 3]") == "[1 2 3]"
        @test _pl("(set! *print-length* 2) '(1 2 3)") == "(1 2 ...)"
        @test _pl("(set! *print-length* 2) {:a 1 :b 2 :c 3}") == "{:a 1, :b 2, ...}"
        @test _pl("(set! *print-length* 1) #{1 2}") == "#{1 ...}"
        @test _pl("(set! *print-length* 0) [1]") == "[...]"
        @test _pl("(set! *print-length* 2) (map inc (range 10))") == "(1 2 ...)"
        @test _pl("(set! *print-length* 2) [[1 2 3] [4 5 6] 7]") == "[[1 2 ...] [4 5 ...] ...]"
        @test _pl("(set! *print-length* nil) (range 5)") == "(0 1 2 3 4)"
    end
    @testset "print-level" begin
        @test _pl("(set! *print-level* 1) [1 [2 [3]]]") == "[1 #]"
        @test _pl("(set! *print-level* 2) [1 [2 [3]]]") == "[1 [2 #]]"
        @test _pl("(set! *print-level* 0) [1]") == "#"
        @test _pl("(set! *print-level* 1) {:a [1] :b 2}") == "{:a #, :b 2}"
        @test _pl("(set! *print-level* 1) '(1 (2) #{3})") == "(1 # #)"
    end
    @testset "pr-str e println respeitam" begin
        @test _pl("(set! *print-length* 2) (pr-str [1 2 3])") == "\"[1 2 ...]\""
    end
    @testset "set! devolve o valor e valida" begin
        @test _pl_eval("(set! *print-length* 5)") == 5
        @test_throws Clojul.AnalyzerError _pl_eval("(set! nao-existe 1)")
        @test_throws Clojul.AnalyzerError _pl_eval("(let [x 1] (set! x 2))")
    end
    @testset "REPL" begin
        out = _pl_repl("(range 150)\n")
        @test startswith(out, "(0 1 2") && endswith(out, "98 99 ...)\n")
        @test _pl_repl("(set! *print-length* nil)\n(count (range 150))\n(range 105)\n") |>
              o -> occursin("104)", o) && !occursin("...", o)
        @test _pl_repl("(set! *print-length* 3)\n(range 10)\n") == "3\n(0 1 2 ...)\n"
        # não consome a seq inteira
        t = @elapsed out = _pl_repl("(map * (range 100000000) (range 100000000))\n")
        @test endswith(out, "...)\n")
        @test t < 5
        @test Base.count(' ', out) == 100
    end
    @testset "-e e scripts seguem nil" begin
        Clojul.reset_namespaces!()
        @test _pl("(range 120)") |> s -> !occursin("...", s)
    end
end

@testset "print limits: bordas" begin
    @testset "consome no máximo limite+1 elementos" begin
        Clojul.reset_namespaces!()
        ns = Clojul.current_ns()
        calls = Ref(0)
        Core.eval(ns.mod, Expr(:global, Expr(:(=), :tick, x -> (calls[] += 1; x))))
        push!(ns.env.globals, Clojul.Sym("tick"))
        Clojul.eval_form(Clojul.read_all("(set! *print-length* 5)")[1], ns)
        r = Clojul.eval_form(Clojul.read_all("(map tick (range 100000000))")[1], ns)
        @test print_str(r) == "(0 1 2 3 4 ...)"
        @test calls[] <= 6
        calls[] = 0
        r = Clojul.eval_form(Clojul.read_all("(map tick (range 100000000))")[1], ns)
        Clojul.eval_form(Clojul.read_all("(set! *print-length* 0)")[1], ns)
        @test print_str(r) == "(...)"
        @test calls[] <= 1
    end
    @testset "println e str respeitam os limites" begin
        function _out(src)
            Clojul.reset_namespaces!()
            ns = Clojul.current_ns()
            io = IOBuffer()
            redirect_stdout(io) do
                for f in Clojul.read_all(src); Clojul.eval_form(f, ns); end
            end
            String(take!(io))
        end
        @test _pl("(set! *print-length* 2) (str [1 2 3])") == "\"[1 2 ...]\""
        @test _pl("(set! *print-length* 2) (str \"ab\" [1 2 3])") == "\"ab[1 2 ...]\""
        @test _pl("(set! *print-level* 1) (str [1 [2]])") == "\"[1 #]\""
    end
    @testset "length e level combinados" begin
        @test _pl("(set! *print-length* 2) (set! *print-level* 1) [[1] [2] [3]]") == "[# #...]" ||
              _pl("(set! *print-length* 2) (set! *print-level* 1) [[1] [2] [3]]") == "[# # ...]"
        @test _pl("(set! *print-level* 2) {:a {:b {:c 1}}}") == "{:a {:b #}}"
        @test _pl("(set! *print-level* 1) (map inc [1 2])") == "(2 3)"
        @test _pl("(set! *print-level* 1) [[]]") == "[#]"
    end
    @testset "limites não afetam escalares, strings e vazios" begin
        @test _pl("(set! *print-length* 0) 42") == "42"
        @test _pl("(set! *print-length* 0) \"abcdef\"") == "\"abcdef\""
        @test _pl("(set! *print-length* 0) []") == "[]"
        @test _pl("(set! *print-length* 0) {}") == "{}"
        @test _pl("(set! *print-level* 0) 42") == "42"
        @test _pl("(set! *print-level* 0) :k") == ":k"
    end
    @testset "set! em outro namespace e reset" begin
        Clojul.reset_namespaces!()
        ns = Clojul.current_ns()
        for f in Clojul.read_all("(set! *print-length* 1)"); Clojul.eval_form(f, ns); end
        Clojul.reset_namespaces!()
        @test _pl("[1 2 3]") == "[1 2 3]"
        @test_throws Clojul.AnalyzerError _pl_eval("(set! *print-length*)")
        @test_throws Clojul.AnalyzerError _pl_eval("(set! 1 2)")
    end
    @testset "REPL restaura o padrão nil ao sair" begin
        _pl_repl("(range 3)\n")
        @test _pl("(range 150)") |> s -> !occursin("...", s)
        _pl_repl("(set! *print-length* 2)\n")
        @test _pl("(range 150)") |> s -> !occursin("...", s)
    end
    @testset "REPL: limite exato" begin
        @test _pl_repl("(range 100)\n") |> o -> !occursin("...", o)
        @test _pl_repl("(range 101)\n") |> o -> endswith(o, "99 ...)\n")
        @test _pl_repl("[1 [2 [3]]]\n(set! *print-level* 1)\n[1 [2]]\n") == "[1 [2 [3]]]\n1\n[1 #]\n"
        @test _pl_repl("(vec (range 1000))\n") |> o -> endswith(o, " ...]\n")
    end
end
