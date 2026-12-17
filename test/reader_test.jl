using Test
using Clojul
using Clojul: read_string, read_all, ReaderError, print_str, kebab_to_snake

const rs = read_string
L(args...) = Expr(:list, args...)

@testset "reader (CL)" begin
    @testset "átomos" begin
        @test rs("foo") === :foo
        @test rs("Foo") === :Foo                      # case-sensitive
        @test rs("foo-bar") === Symbol("foo-bar")     # kebab fica no reader
        @test rs("set!") === Symbol("set!")
        @test rs("αβγ") === :αβγ                      # Unicode
        @test rs(".+") === Symbol(".+")               # operadores com ponto
        @test rs("...") === Symbol("...")
        @test rs("1+") === Symbol("1+")
        @test rs("-") === :-
        @test rs("->>") === Symbol("->>")
        @test rs("@time") === Symbol("@time")         # macros do Julia, sem interpretar
        @test rs("nil") === nothing
        @test rs("true") === true && rs("false") === false
        @test rs("\"a\\nb\\\"c\\u03b1\"") == "a\nb\"cα"
    end

    @testset "números" begin
        @test rs("42") === 42
        @test rs("-7") === -7
        @test rs("+7") === 7
        @test rs("1.5") === 1.5
        @test rs("-.5") === -0.5
        @test rs("1e3") === 1000.0
        @test rs("2.5f0") === 2.5f0
        @test rs("123456789012345678901234567890") == big"123456789012345678901234567890"
        @test rs("#xFF") === 255
        @test rs("#x-ff") === -255
        @test rs("#b101") === 5
        @test rs("#o17") === 15
        @test_throws ReaderError rs("#xZZ")
        @test rs("#c(1 2)") === Complex(1, 2)
        @test rs("#c(1.5 -2)") === Complex(1.5, -2.0)
        @test_throws ReaderError rs("#c(1)")
        @test_throws ReaderError rs("#c(a b)")
    end

    @testset ": e ::" begin
        @test rs(":alpha") == QuoteNode(:alpha)
        @test eval(rs(":alpha")) === :alpha
        @test rs("Plot:plot") == Expr(:., :Plot, QuoteNode(:plot))
        @test rs("A:B:c") == Expr(:., Expr(:., :A, QuoteNode(:B)), QuoteNode(:c))
        @test rs("x::T") == L(Symbol("::"), :x, :T)
        @test rs("::T") == L(Symbol("::"), :T)
        @test rs("x::Base:Int") == L(Symbol("::"), :x, Expr(:., :Base, QuoteNode(:Int)))
        @test rs("(f x::Float64)") == L(:f, L(Symbol("::"), :x, :Float64))
        @test rs("::") === Symbol("::")
        @test_throws ReaderError rs("x::")
        @test_throws ReaderError rs(":")
        @test_throws ReaderError rs("a:")
    end

    @testset "listas, vetores, dicionários" begin
        @test rs("()") == L()
        @test rs("(+ 1 (* 2 3))") == L(:+, 1, L(:*, 2, 3))
        v = rs("#(1 x 3)")
        @test v isa Vector{Any} && v == Any[1, :x, 3]
        @test rs("#()") == Any[]
        d = rs("{:a 1 :b (f x)}")
        @test d isa Dict{Any,Any}
        @test d == Dict{Any,Any}(QuoteNode(:a) => 1, QuoteNode(:b) => L(:f, :x))
        @test rs("{}") == Dict{Any,Any}()
        @test_throws ReaderError rs("{:a}")
        @test_throws ReaderError rs("(1 2")
        @test_throws ReaderError rs(")")
        @test_throws ReaderError rs("[1 2]")
    end

    @testset "quote e quasiquote" begin
        @test rs("'x") == Expr(:quote, :x)
        @test rs("'(a b)") == Expr(:quote, L(:a, :b))
        @test rs("`(a ,b ,@c)") == Expr(:quasiquote, L(:a, Expr(:unquote, :b), Expr(:unquote_splice, :c)))
        @test rs("#'f") === :f
        @test rs("(mapcar #'car xs)") == L(:mapcar, :car, :xs)
        @test_throws ReaderError rs("'")
    end

    @testset "caracteres" begin
        @test rs("#\\a") === 'a'
        @test rs("#\\A") === 'A'
        @test rs("#\\(") === '('
        @test rs("#\\Space") === ' '
        @test rs("#\\newline") === '\n'
        @test rs("#\\Tab") === '\t'
        @test rs("#\\α") === 'α'
        @test rs("#\\u03b1") === 'α'
        @test rs("(#\\a #\\b)") == L('a', 'b')
        @test_throws ReaderError rs("#\\Foo")
    end

    @testset "arrays #nA" begin
        @test rs("#1A(1 2 3)") == Any[1, 2, 3]
        m = rs("#2A((1 2) (3 4))")
        @test m isa Matrix{Any} && m == Any[1 2; 3 4]
        @test size(rs("#2A((1 2 3) (4 5 6))")) == (2, 3)
        @test size(rs("#3A(((1 2) (3 4)) ((5 6) (7 8)))")) == (2, 2, 2)
        @test rs("#3A(((1 2) (3 4)) ((5 6) (7 8)))")[2, 1, 2] == 6
        @test rs("#2A((x (f y)) (3 4))")[1, 2] == L(:f, :y)
        @test size(rs("#2A()")) == (0, 0)
        @test_throws ReaderError rs("#2A((1 2) (3))")
        @test_throws ReaderError rs("#2A(1 2)")
        @test_throws ReaderError rs("#0A(1)")
        @test_throws ReaderError rs("#2(1 2)")
    end

    @testset "comentários" begin
        @test rs("; c\n x") === :x
        @test rs("#| bloco |# x") === :x
        @test rs("#| a #| aninhado |# b |# x") === :x
        @test rs("(a #| no meio |# b)") == L(:a, :b)
        @test read_all("a ; c\n#| d |# b") == Any[:a, :b]
        @test_throws ReaderError rs("#| aberto")
    end

    @testset "dispatch removidos / fora da v1" begin
        for s in ("#{1 2}", "#_x", "#?(:a 1)", "#+sbcl x", "#-sbcl x", "#.x", "#p\"a\"", "#\"re\"", "##Inf")
            @test_throws ReaderError rs(s)
        end
    end

    @testset "API e posições" begin
        @test read_all("") == Any[]
        @test read_all("a (b) 3") == Any[:a, L(:b), 3]
        @test rs("", eof_error=false, eof_value=:eof) === :eof
        @test_throws ReaderError rs("")
        e = try rs("(a\n  (b"); catch e; e end
        @test e isa ReaderError && e.line == 2
        io = IOBuffer("a b")
        @test Clojul.read_form(io) === :a
        @test Clojul.read_form(io) === :b
    end

    @testset "print_str e kebab" begin
        for s in ("(+ 1 (* 2 3))", "#(1 2 3)", "'x", "`(a ,b ,@c)", "Plot:plot", "(:: x T)",
                  ":alpha", "\"a\\nb\"", "#\\a", "#\\Space", "#2A((1 2) (3 4))", "nil", "1.5", "#(1 #(2))")
            @test print_str(rs(s)) == s
        end
        @test print_str(rs("{:a 1}")) == "{:a 1}"
        @test kebab_to_snake(Symbol("foo-bar")) === :foo_bar
        @test kebab_to_snake(Symbol("foo-bar-baz!")) === :foo_bar_baz!
        @test kebab_to_snake(Symbol("->")) === Symbol("->")
        @test kebab_to_snake(Symbol("-")) === :-
        @test kebab_to_snake(Symbol("1-")) === Symbol("1-")
        @test kebab_to_snake(:plain) === :plain
    end
end
