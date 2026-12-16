using Clojul

@testset "reader" begin
    rd(s) = read_string(s)
    rt(s) = print_str(rd(s))

    @testset "atomos" begin
        @test rd("42") === 42 && rd("-7") === -7 && rd("+3") === 3
        @test rd("0x1F") === 31
        @test rd("3.14") === 3.14 && rd("1e3") === 1000.0 && rd("-2.5E-1") === -0.25
        @test rd("12345678901234567890") == big"12345678901234567890"
        @test rd("nil") === nothing && rd("true") === true && rd("false") === false
        @test rd("foo") == Sym("foo") && rd("a/b") == Sym("a", "b")
        @test rd("-") == Sym("-") && rd("+") == Sym("+") && rd("/") == Sym("/")
        @test rd(":k") === keyword("k") && rd(":a/b") === keyword("a", "b")
        @test rd("##Inf") == Inf && isnan(rd("##NaN"))
    end

    @testset "strings e chars" begin
        @test rd("\"a\\nb\\t\\\"q\\\" \\\\ \\u00e9\"") == "a\nb\t\"q\" \\ é"
        @test rd("\"multi\nlinha\"") == "multi\nlinha"
        @test rd("\\a") == 'a' && rd("\\newline") == '\n' && rd("\\space") == ' '
        @test rd("\\u0041") == 'A' && rd("[\\a \\b]") == vector('a', 'b')
        @test rd("\\(") == '('
    end

    @testset "colecoes" begin
        @test rd("(1 2 3)") == list(1, 2, 3) && rd("()") == list()
        @test rd("[1, 2, 3]") == vector(1, 2, 3)
        @test rd("{:a 1, :b [2]}") == hashmap(keyword("a"), 1, keyword("b"), vector(2))
        @test rd("#{1 2 3}") == hashset(1, 2, 3)
        @test rt("(a [b {:c #{d}}] \"s\")") == "(a [b {:c #{d}}] \"s\")"
    end

    @testset "formas de leitura" begin
        @test rt("'x") == "(quote x)"
        @test rt("`(a ~b ~@c)") == "(syntax-quote (a (clojure.core/unquote b) (clojure.core/unquote-splicing c)))"
        @test rt("@a") == "(clojure.core/deref a)"
        @test rt("#'a") == "(var a)"
        @test rt("''x") == "(quote (quote x))"
    end

    @testset "comentarios e descarte" begin
        @test rd("; c\n  42 ; fim") === 42
        @test rd("[1 #_2 3]") == vector(1, 3)
        @test rd("[1 #_ #_ 2 3 4]") == vector(1, 4)
        @test rd("#_ foo bar") == Sym("bar")
        @test rd("(a #_b)") == list(Sym("a"))
        @test read_all("1 ;x\n 2 #_3 4") == Any[1, 2, 4]
        @test read_all("") == Any[] && read_all("  ; so comentario") == Any[]
    end

    @testset "metadados" begin
        m = rd("^:private foo")
        @test m isa WithMeta && m.form == Sym("foo") && m.meta == hashmap(keyword("private"), true)
        @test rd("^String x").meta == hashmap(keyword("tag"), Sym("String"))
        @test rd("^{:a 1} [1]").meta == hashmap(keyword("a"), 1)
        @test rd("^:a ^:b x").meta == hashmap(keyword("b"), true, keyword("a"), true)
    end

    @testset "stream" begin
        io = IOBuffer("1 (2) :x")
        @test read_form(io) == 1 && read_form(io) == list(2) && read_form(io) === keyword("x")
        @test read_form(io; eof_error=false, eof_value=:fim) === :fim
        @test_throws ReaderError read_form(io)
    end

    @testset "erros com posicao" begin
        err(s) = try; read_all(s); nothing; catch e; e; end
        e = err("(1 2")
        @test e isa ReaderError && (e.line, e.col) == (1, 1) && occursin("EOF", e.msg)
        e = err("\n\n  [1 {:a")
        @test (e.line, e.col) == (3, 6) && occursin("mapa", e.msg)
        e = err("(1 2]")
        @test e isa ReaderError && (e.line, e.col) == (1, 5) && occursin("']'", e.msg)
        e = err("1\n)")
        @test (e.line, e.col) == (2, 1)
        e = err("\"abc")
        @test (e.line, e.col) == (1, 1) && occursin("string", e.msg)
        @test err("{:a}") isa ReaderError
        @test err("{:a 1 :a 2}") isa ReaderError
        @test err("#{1 1}") isa ReaderError
        @test err("'") isa ReaderError
        @test err("\"\\q\"") isa ReaderError
        @test err("\\foo") isa ReaderError
        @test err("1x") isa ReaderError
        @test err("#<") isa ReaderError
        @test occursin("linha 1", sprint(showerror, err("(")))
    end

    @testset "chars de fechamento como literais" begin
        @test read_string("[\\]]") == PVector(Any[']'])
        @test read_string("(\\))") == PList(Any[')'])
        @test read_string("{\\} 1}") == hashmap('}', 1)
        @test read_string("#{\\}}") == hashset('}')
    end

    @testset "octal" begin
        @test read_string("010") == 8
        @test read_string("-017") == -15
        @test read_string("0") == 0
        @test_throws ReaderError read_string("08")
    end
end
