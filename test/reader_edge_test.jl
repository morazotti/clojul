using Test
using Clojul
using Clojul: read_string, read_all, ReaderError

# Bordas do reader (oou.6): EOF em cada contexto, Unicode, #nA irregular,
# posições de erro e tokens ambíguos.
const rse = read_string
Le(args...) = Expr(:list, args...)

# (linha, coluna) do erro, ou nothing se não for ReaderError.
errpos(s) = try rse(s); nothing catch e; e isa ReaderError ? (e.line, e.col) : nothing end

@testset "reader (bordas)" begin
    @testset "EOF em cada contexto" begin
        for s in ["(", "(a", "{:a", "{:a 1", "#(", "#(1", "\"abc", "\"a\\", "#|", "#| a",
                  "#| a #| b |#", "#\\", "#'", "'", "`", ",", ",@", "#c(1 2", "#2A", "#2A((1 2)"]
            @test_throws ReaderError rse(s)
        end
        @test_throws ReaderError rse("")
        @test_throws ReaderError rse("   ; só comentário\n")
        @test_throws ReaderError rse("#| só bloco |#")
        @test rse("";  eof_error=false, eof_value=:eof) === :eof
        @test rse("#| x |#"; eof_error=false, eof_value=:eof) === :eof
        @test read_all("") == []
        @test read_all("  ; só\n") == []
        @test read_all("a b #|x|# c ; d\n e") == [:a, :b, :c, :e]
    end

    @testset "posições de erro" begin
        @test errpos("(a") == (1, 1)               # onde a lista abriu
        @test errpos("(a\n\n  b") == (1, 1)
        @test errpos("\n\n  (a") == (3, 3)
        @test errpos("\"abc") == (1, 1)
        @test errpos("  \"abc") == (1, 3)
        @test errpos("#| a") == (1, 1)
        @test errpos("{:a 1") == (1, 1)
        @test errpos("{1 2 3}") == (1, 1)
        @test errpos("a\n )") === nothing           # lê só `a`
        @test errpos(" )") == (1, 2)
        @test errpos("\n}") == (2, 1)
        @test errpos("]") == (1, 1)
        @test errpos("(a [b])") == (1, 4)
        e = try rse("(a\n  (b"); catch e; e end
        @test e isa ReaderError && (e.line, e.col) == (2, 3)   # a lista interna
        @test occursin("linha 2", sprint(showerror, e))
        # linha/coluna atravessam a quebra de linha em comentários e strings
        @test errpos("; c\n\"abc") == (2, 1)
        @test errpos("\"a\nb\" )") === nothing
    end

    @testset "Unicode e emoji" begin
        @test rse("😀") === :😀
        @test rse("(😀 x)") == Le(:😀, :x)
        @test rse("αβγ:δ") == Expr(:., :αβγ, QuoteNode(:δ))
        @test rse("x₁") === :x₁
        @test rse("日本語") === :日本語
        @test rse("\"😀é\"") == "😀é"
        @test rse("#\\😀") === '😀'
        @test rse("#\\é") === 'é'
        @test rse("#\\u00e9") === 'é'
        @test rse("#\\U1F600") === '😀'
        @test rse("\"\\u00e9\"") == "é"
        @test rse("(α β)\n(γ") == Le(:α, :β)
        @test errpos("(α\n(β\n😀") == (2, 1)   # a lista interna
        @test rse("∑") === :∑
        @test rse("Σ") !== rse("σ")                  # case-sensitive em Unicode
    end

    @testset "#nA irregular e bordas" begin
        @test rse("#2A((1 2 3)(4 5 6))") == [1 2 3; 4 5 6]
        @test size(rse("#2A((1 2 3)(4 5 6))")) == (2, 3)
        @test rse("#2A((1 2) #(3 4))") == [1 2; 3 4]
        @test rse("#1A(1 2 3)") == Any[1, 2, 3]
        @test size(rse("#3A(((1 2)(3 4))((5 6)(7 8)))")) == (2, 2, 2)
        @test rse("#3A(((1 2)(3 4))((5 6)(7 8)))")[2, 1, 2] == 6
        @test size(rse("#2A()")) == (0, 0)
        @test size(rse("#2A(())")) == (1, 0)
        @test_throws ReaderError rse("#2A((1 2)(3))")           # linhas desiguais
        @test_throws ReaderError rse("#2A((1)(2 3))")
        @test_throws ReaderError rse("#2A(1 2)")                # falta um nível
        @test_throws ReaderError rse("#2A((1 2) 3)")
        @test_throws ReaderError rse("#2A")
        @test_throws ReaderError rse("#2A x")
        @test_throws ReaderError rse("#0A(1)")
        @test_throws ReaderError rse("#2")
        @test_throws ReaderError rse("#5B(1)")
        @test_throws ReaderError rse("#3A((1 2)(3 4))")         # poucos níveis
        @test errpos("#2A((1 2)(3))") == (1, 1)
    end

    @testset "tokens ambíguos" begin
        @test rse("1e") === Symbol("1e")
        @test rse("1e5") === 1.0e5
        @test rse(".5") === 0.5
        @test rse("+.5") === 0.5
        @test rse("-.5") === -0.5
        @test rse("1.") === 1.0
        @test rse("1.e3") === 1000.0
        @test rse("1f0") === 1.0f0
        @test rse("1f") === Symbol("1f")
        @test rse("-.") === Symbol("-.")
        @test rse("+") === :+
        @test rse("1/2") === Symbol("1/2")
        @test rse("0x10") === Symbol("0x10")
        @test rse("1_000") === Symbol("1_000")
        @test rse("9223372036854775807") === typemax(Int)
        @test rse("9223372036854775808") == big"9223372036854775808"
        @test rse("-9223372036854775808") === typemin(Int)
        @test rse("#xFFFFFFFFFFFFFFFFFF") == big"4722366482869645213695"
        @test rse("NaN") === :NaN
        @test rse("Inf") === :Inf
        @test_throws ReaderError rse("1e400")                  # overflow não pode vazar ArgumentError
        @test_throws ReaderError rse("a:b:")
        @test_throws ReaderError rse(":")
        @test_throws ReaderError rse("::T:")
        @test_throws ReaderError rse("x::y::z")
        @test_throws ReaderError rse("x:::T")
        @test_throws ReaderError rse("x::")
        @test rse("::") === Symbol("::")
        @test rse("a:b") == Expr(:., :a, QuoteNode(:b))
        @test rse("(a . b)") == Le(:a, :., :b)
    end

    @testset "delimitadores e átomos adjacentes" begin
        @test rse("(a)b") == Le(:a)
        @test read_all("(a)b") == [Le(:a), :b]
        @test read_all("a\"b\"") == [:a, "b"]
        @test read_all("'a'b") == [Expr(:quote, :a), Expr(:quote, :b)]
        @test read_all("a;c\nb") == [:a, :b]
        @test read_all("(a;c\nb)") == [Le(:a, :b)]
        @test read_all("{:a 1}{:b 2}") == [Dict{Any,Any}(QuoteNode(:a) => 1), Dict{Any,Any}(QuoteNode(:b) => 2)]
        @test rse("{}") == Dict{Any,Any}()
        @test rse("{:a 1 :a 2}")[QuoteNode(:a)] == 2         # última vence
        @test rse("{1 {2 3}}")[1] == Dict{Any,Any}(2 => 3)
        @test rse("(#| c |# a #| d |#)") == Le(:a)
        @test rse("#| a #| b |# c |# x") === :x
        @test rse("#|a|##|b|# 5") === 5
        @test rse("#| ; não é linha |# 1") === 1
        @test rse("#| \" |# 1") === 1                       # aspas dentro de bloco
        @test rse("(a #| ) |# b)") == Le(:a, :b)
        @test rse("#\\Space)") === ' '
        @test rse("#\\)") === ')'
        @test rse("#\\;") === ';'
        @test rse("#\\ ") === ' '
        @test_throws ReaderError rse("#\\uZZZZ")
        @test_throws ReaderError rse("#\\Foo")
        @test_throws ReaderError rse("\"\\x\"")
        @test_throws ReaderError rse("\"\\u12\"")
        @test_throws ReaderError rse("\"\\uZZZZ\"")
        @test_throws ReaderError rse("#c(1 2 3)")
        @test_throws ReaderError rse("#c(1 (2))")
        @test rse("#C(1 2)") === Complex(1, 2)
        @test_throws ReaderError rse("#{1}")
        @test_throws ReaderError rse("#_ x")
        @test_throws ReaderError rse("#?(:clj 1)")
        @test_throws ReaderError rse("#+sbcl x")
        @test_throws ReaderError rse("#.x")
        @test_throws ReaderError rse("#")
    end
end
