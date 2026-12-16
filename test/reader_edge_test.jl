using Clojul

@testset "reader: casos-limite" begin
    rd(s) = read_string(s)
    err(s) = try; read_all(s); nothing; catch e; e; end
    k = keyword

    @testset "numeros" begin
        @test rd("-0x10") === -16 && rd("+0xff") === 255
        @test rd("1N") == 1 && rd("1.5M") === 1.5
        @test rd("9223372036854775807") === typemax(Int)
        @test rd("9223372036854775808") isa BigInt
        @test rd("-9223372036854775809") isa BigInt
        @test rd("1.") === 1.0 && rd("0.5") === 0.5 && rd("-0.0") === -0.0
        @test rd("1E5") === 100000.0
        @test rd("##-Inf") == -Inf
        @test err("1/2") isa ReaderError
        @test err("0x") isa ReaderError
        @test err("##Foo") isa ReaderError
        @test err("1.2.3") isa ReaderError
        @test rd("-a") == Sym("-a") && rd("+a") == Sym("+a")
        @test rd("[1 -2 +3]") == vector(1, -2, 3)
    end

    @testset "simbolos e keywords" begin
        @test rd("a'b") == Sym("a'b")
        @test rd("a.b/c-d?") == Sym("a.b", "c-d?")
        @test rd("é→λ") == Sym("é→λ")
        @test rd("*x*") == Sym("*x*") && rd("<=") == Sym("<=") && rd("a#") == Sym("a#")
        @test rd(":a.b/c") === k("a.b", "c")
        @test rd(":a") !== rd("a") && rd(":a") != Sym("a")
        @test err(":") isa ReaderError
        @test err("::a") isa ReaderError
        @test err(":a/") isa ReaderError
        @test err("a/") isa ReaderError
        @test rd("nilx") == Sym("nilx") && rd("trueish") == Sym("trueish")
    end

    @testset "strings" begin
        @test rd("\"\"") == ""
        @test rd("\"; nao e comentario\"") == "; nao e comentario"
        @test rd("\"( [ {\"") == "( [ {"
        @test rd("\"\\r\\b\\f\"") == "\r\b\f"
        @test rd("\"\\u00e9\\u03bb\"") == "éλ"
        @test rd("\"é→λ\"") == "é→λ"
        @test err("\"\\u12\"") isa ReaderError
        @test err("\"\\uzzzz\"") isa ReaderError
        @test err("\"abc\\") isa ReaderError
        e = err("(1\n \"abc")
        @test (e.line, e.col) == (2, 2)
    end

    @testset "chars" begin
        for (s, c) in ["\\tab" => '\t', "\\return" => '\r', "\\backspace" => '\b',
                       "\\formfeed" => '\f', "\\\\" => '\\', "\\\"" => '"',
                       "\\;" => ';', "\\," => ',', "\\é" => 'é', "\\u03bb" => 'λ']
            @test rd(s) == c
        end
        @test rd("[\\a,\\b]") == vector('a', 'b')
        @test rd("\\[") == '[' && rd("\\{") == '{'
        @test err("\\") isa ReaderError
        @test err("\\u12") isa ReaderError
        @test err("\\spaces") isa ReaderError
    end

    @testset "colecoes" begin
        @test rd("[]") == vector() && rd("{}") == hashmap() && rd("#{}") == hashset()
        @test rd("(a)(b)") == list(Sym("a"))
        @test read_all("(a)(b)[c]") == Any[list(Sym("a")), list(Sym("b")), vector(Sym("c"))]
        @test rd("[1[2]3]") == vector(1, vector(2), 3)
        @test rd("[[[[]]]]") == vector(vector(vector(vector())))
        @test rd(",,[,1,,2,],") == vector(1, 2)
        @test rd("{[1] 2, (3) 4}") == hashmap(vector(1), 2, list(3), 4)
        # ordem de inserção preservada
        @test print_str(rd("{:b 1 :a 2 :c 3}")) == "{:b 1, :a 2, :c 3}"
        @test print_str(rd("#{3 1 2}")) == "#{3 1 2}"
        # [1] e (1) são chaves iguais
        @test err("{[1] 1 (1) 2}") isa ReaderError
        @test err("#{[1] (1)}") isa ReaderError
        @test err("{nil 1 nil 2}") isa ReaderError
        @test_broken err("{1 1 1.0 2}") === nothing    # Clojure: 1 e 1.0 são chaves distintas; aqui isequal(1,1.0)
        @test err("{:a 1 :b}") isa ReaderError
    end

    @testset "descarte" begin
        @test read_all("#_a") == Any[]
        @test read_all("#_ #_ a b c") == Any[Sym("c")]
        @test rd("[#_a]") == vector()
        @test rd("{:a #_x 1}") == hashmap(k("a"), 1)
        @test rd("#_ (a (b) c) d") == Sym("d")
        @test err("#_") isa ReaderError
        @test err("(a #_)") isa ReaderError
        @test err("[#_ ]") isa ReaderError
        @test print_str(rd("'#_a b")) == "(quote b)"
    end

    @testset "comentarios" begin
        @test rd("(a ; x ) \n b)") == list(Sym("a"), Sym("b"))
        @test rd("[1 ;; dois\n 2]") == vector(1, 2)
        @test err("(a ; fecha?)") isa ReaderError
        @test rd("a;b") == Sym("a")
    end

    @testset "reader macros" begin
        @test print_str(rd("~a")) == "(clojure.core/unquote a)"
        @test print_str(rd("~ @a")) == "(clojure.core/unquote (clojure.core/deref a))"
        @test print_str(rd("~@ a")) == "(clojure.core/unquote-splicing a)"
        @test print_str(rd("'()")) == "(quote ())"
        @test print_str(rd("'[1 2]")) == "(quote [1 2])"
        @test print_str(rd("@@a")) == "(clojure.core/deref (clojure.core/deref a))"
        @test print_str(rd("#'a/b")) == "(var a/b)"
        @test print_str(rd("`(a ~@b)")) == "(syntax-quote (a (clojure.core/unquote-splicing b)))"
        @test print_str(rd("' a")) == "(quote a)"
        @test err("~") isa ReaderError
        @test err("@") isa ReaderError
        @test err("`") isa ReaderError
        @test err("#'") isa ReaderError
        @test err("(')") isa ReaderError
    end

    @testset "metadados" begin
        m = rd("^{:a 1} ^:b ^String x")
        @test m isa WithMeta && m.form == Sym("x")
        @test m.meta == hashmap(k("a"), 1, k("b"), true, k("tag"), Sym("String"))
        @test rd("^\"S\" x").meta == hashmap(k("tag"), "S")
        @test rd("^:a (f)").form == list(Sym("f"))
        @test rd("^:a #{1}").form == hashset(1)
        @test rd("[^:a x y]").items[1] isa WithMeta
        @test err("^1 x") isa ReaderError
        @test err("^:a 1") isa ReaderError
        @test err("^:a \"s\"") isa ReaderError
        @test err("^:a") isa ReaderError
        @test err("^") isa ReaderError
    end

    @testset "delimitadores e dispatch" begin
        for s in ["(", "[", "{", "#{", "(a [b", "{:a (1"]
            @test err(s) isa ReaderError
        end
        for s in [")", "]", "}", "(]", "[)", "{)", "#{]", "(a))"]
            @test err(s) isa ReaderError
        end
        @test err("#") isa ReaderError
        @test err("#(+ 1 %)") isa ReaderError
        @test err("#\"re\"") isa ReaderError
        @test err("#inst \"x\"") isa ReaderError
    end

    @testset "posicao" begin
        e = err("(a\n  b\n  ]")
        @test (e.line, e.col) == (3, 3)
        e = err("a\n\n   )")
        @test (e.line, e.col) == (3, 4)
        e = err("[1 2\n 3")
        @test (e.line, e.col) == (1, 1)
        e = err("  (a")
        @test (e.line, e.col) == (1, 3)
        e = err("{:a 1\n :b}")
        @test e isa ReaderError && e.line >= 1 && e.col >= 1
        e = err("1\n2\n1x")
        @test e.line == 3
        e = err("(do\n  (f 1 2\n  (g)")
        @test (e.line, e.col) == (2, 3)
        @test occursin("coluna", sprint(showerror, e))
    end

    @testset "stream" begin
        io = IOBuffer("")
        @test read_form(io; eof_error=false) === nothing
        @test_throws ReaderError read_form(io)
        io = IOBuffer("a ; fim")
        @test read_form(io) == Sym("a")
        @test read_form(io; eof_error=false, eof_value=:eof) === :eof
        io = IOBuffer("#_a #_b")
        @test read_form(io; eof_error=false, eof_value=:eof) === :eof
        @test read_string("1 2 3") == 1    # só a primeira forma
        @test_throws ReaderError read_string("   ")
        @test read_string(" "; eof_error=false, eof_value=0) == 0
        io = IOBuffer("(a)(b)")
        @test read_form(io) == list(Sym("a")) && read_form(io) == list(Sym("b"))
    end
end

@testset "round-trip print/read" begin
    k = keyword
    rt(x) = read_string(print_str(x))
    stable(x) = (y = rt(x); y == x && print_str(y) == print_str(x))

    values = Any[
        nothing, true, false, 0, -1, 42, typemax(Int), typemin(Int),
        big"123456789012345678901234567890", 1.5, -0.25, 1.0, 1e20, 1e-7, 123456.789,
        Inf, -Inf,
        "", "abc", "a\"b", "a\\b", "l1\nl2", "tab\there", "cr\r", "\b\f", "; ( ) [ ]", "é→λ",
        'a', ' ', '\n', '\t', '\r', '(', ')', '[', ']', '{', '}', '"', '\\', ';', ',', 'λ',
        Sym("a"), Sym("a", "b"), Sym("/"), Sym("-"), Sym("a.b/c-d?"), Sym("é"),
        k("a"), k("a", "b"), k("a.b", "c"),
        list(), vector(), hashmap(), hashset(),
        list(1, 2, 3), vector(1, vector(2, list(3))), list(list(), vector(), nothing),
        hashmap(k("a"), 1, k("b"), vector(2)),
        hashmap(vector(1, 2), "v", "s", hashset(1)),
        hashset(1, "a", k("b"), vector()),
        hashmap(1, hashmap(2, hashmap(3, hashset(4)))),
        vector('(', ')', '[', ']', '{', '}', '"'),
        list(Sym("quote"), Sym("x")),
        vector("a b", ' ', Sym("a"), "c"),
    ]
    @testset "valor $(print_str(v))" for v in values
        @test stable(v)
    end

    @testset "NaN" begin
        @test isnan(rt(NaN)) && print_str(rt(NaN)) == "##NaN"
    end

    @testset "tipos preservados" begin
        @test rt(1) === 1 && rt(1.0) === 1.0 && rt(typemax(Int)) === typemax(Int)
        @test rt(-0.0) === -0.0
        @test rt(big"123456789012345678901234567890") isa BigInt
        @test rt('a') isa Char && rt("a") isa String
        @test rt(Sym("a")) isa Sym && rt(k("a")) isa Keyword
        @test rt(list(1)) isa PList && rt(vector(1)) isa PVector
        @test rt(hashmap()) isa PMap && rt(hashset()) isa PSet
        @test rt(true) === true && rt(nothing) === nothing
    end

    @testset "lista vs vetor mantém o delimitador" begin
        @test print_str(rt(list(1))) == "(1)" && print_str(rt(vector(1))) == "[1]"
    end

    @testset "metadados" begin
        x = read_string("^{:a 1} foo")
        @test rt(x) == x && rt(x) isa WithMeta
        x = read_string("^:private [1 2]")
        @test rt(x) == x
    end

    @testset "texto -> forma -> texto estável" begin
        srcs = ["(def x 1)", "[1 2 3]", "{:a 1, :b [2 3]}", "#{1 2}",
                "(fn [x] (if (< x 0) (- x) x))", "\"a\\nb\"", "\\newline",
                "'(a b)", "`(f ~x ~@y)", "@a", "#'v", "[nil true false]",
                "(a [b {:c #{d}}] \"s\")", "{}", "()", "[]", "#{}"]
        for s in srcs
            once = print_str(read_string(s))
            @test print_str(read_string(once)) == once
            @test read_string(once) == read_string(s)
        end
        @test print_str(read_string("[1,2 ,3]")) == "[1 2 3]"
        @test print_str(read_string("{:a 1 :b 2}")) == "{:a 1, :b 2}"
    end

    @testset "varias formas" begin
        forms = read_all("(a) [b] {:c 1} #{d} \"e\" \\f :g 1 2.5 nil")
        text = join(print_str.(forms), "\n")
        @test read_all(text) == forms
    end
end
