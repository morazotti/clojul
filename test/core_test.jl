using Test
using Clojul
import Clojul: CORE

const C = CORE
L = list; V = vector
@testset "core" begin
    @testset "aritmética" begin
        @test C["+"]() == 0 && C["*"]() == 1
        @test C["+"](1, 2, 3) == 6
        @test C["-"](5) == -5 && C["-"](10, 1, 2) == 7
        @test C["*"](2, 3, 4) == 24
        @test C["/"](6, 3) === 2
        @test C["/"](1, 2) == 1//2
        @test C["/"](2) == 1//2
        @test C["/"](1.0, 4) == 0.25
        @test_throws DivideError C["/"](1, 0)
        @test_throws ArgumentError C["+"](1, nothing)
        @test C["inc"](1) == 2 && C["dec"](1) == 0
    end
    @testset "unchecked (wrap-around)" begin
        mx, mn = typemax(Int), typemin(Int)
        @test C["unchecked-add"](mx, 1) == mn
        @test C["unchecked-subtract"](mn, 1) == mx
        @test C["unchecked-multiply"](mx, 2) == -2
        @test C["unchecked-inc"](mx) == mn
        @test C["unchecked-dec"](mn) == mx
        @test C["unchecked-negate"](mn) == mn
        @test C["unchecked-add"](1, 2) == 3 && C["unchecked-negate"](5) == -5
        @test_throws OverflowError C["+"](mx, 1)
        @test_throws ArgumentError C["unchecked-add"](1, nothing)
        @test eval_string("(unchecked-add 9223372036854775807 1)") == mn
        @test_throws OverflowError eval_string("(+ 9223372036854775807 1)")
        @test eval_string("(reduce unchecked-add (map * (range 1000) (range 1000)))") == 332833500
    end
    @testset "comparação e igualdade" begin
        @test C["<"](1, 2, 3) && !C["<"](1, 3, 2)
        @test C[">"](3, 2, 1) && C["<="](1, 1, 2) && C[">="](2, 2, 1)
        @test C["<"](1)
        @test C["="](1, 1) && !C["="](1, 2)
        @test !C["="](1, 1.0)
        @test C["="](1.0, 1.0)
        @test C["="](nothing, nothing) && !C["="](nothing, false)
        @test C["="](L(1, 2), V(1, 2))
        @test C["="](hashmap(1, 2), hashmap(1, 2))
        @test C["="](hashset(1, 2), hashset(2, 1))
        @test !C["="](V(1), hashset(1))
        @test C["="]("a", "a") && C["="](keyword("a"), keyword("a"))
        @test C["="](1, 1, 1) && !C["="](1, 1, 2)
        @test C["not"](nothing) && C["not"](false) && !C["not"](0) && !C["not"](V())
    end
    @testset "seq: first/rest/next/cons/seq" begin
        for c in (L(1, 2, 3), V(1, 2, 3))
            @test C["first"](c) == 1
            @test C["rest"](c) == L(2, 3)
            @test C["next"](c) == L(2, 3)
            @test C["seq"](c) == L(1, 2, 3)
            @test C["second"](c) == 2 && C["last"](c) == 3
        end
        @test C["first"](nothing) === nothing
        @test C["rest"](nothing) == L()
        @test C["next"](nothing) === nothing
        @test C["next"](V(1)) === nothing
        @test C["rest"](V(1)) == L()
        @test C["seq"](nothing) === nothing && C["seq"](V()) === nothing
        @test C["seq"]("") === nothing && C["seq"]("ab") == L('a', 'b')
        @test C["first"](hashmap(1, 2)) == V(1, 2)
        @test C["seq"](hashmap(1, 2, 3, 4)) == L(V(1, 2), V(3, 4))
        @test C["first"](hashset(7)) == 7
        @test C["cons"](0, V(1, 2)) == L(0, 1, 2)
        @test C["cons"](0, nothing) == L(0)
        @test C["cons"](0, L(1)) isa PList
        @test_throws ArgumentError C["seq"](42)
    end
    @testset "count / nth / get" begin
        @test C["count"](nothing) == 0
        @test C["count"](L(1, 2)) == 2 && C["count"](V(1)) == 1
        @test C["count"](hashmap(1, 2)) == 1 && C["count"](hashset(1, 2, 3)) == 3
        @test C["count"]("abc") == 3
        @test C["nth"](V(1, 2), 1) == 2 && C["nth"](L(1, 2), 0) == 1
        @test C["nth"](V(1, 2), 5, :d) == :d
        @test_throws BoundsError C["nth"](V(1, 2), 5)
        @test C["nth"](nothing, 0) === nothing
        @test C["nth"]("ab", 1) == 'b'
        @test C["get"](hashmap(:a, 1), :a) == 1
        @test C["get"](hashmap(:a, 1), :b) === nothing
        @test C["get"](hashmap(:a, 1), :b, 9) == 9
        @test C["get"](V(10, 20), 1) == 20 && C["get"](V(10), 3) === nothing
        @test C["get"](hashset(1), 1) == 1 && C["get"](hashset(1), 2) === nothing
        @test C["get"](nothing, 1) === nothing
        @test C["get"](42, 1) === nothing
        @test C["contains?"](hashmap(1, 2), 1) && !C["contains?"](nothing, 1)
    end
    @testset "conj / assoc / dissoc / disj" begin
        @test C["conj"](L(2), 1) == L(1, 2)
        @test C["conj"](V(1), 2, 3) == V(1, 2, 3)
        @test C["conj"](hashset(1), 2) == hashset(1, 2)
        @test C["conj"](hashmap(1, 2), V(3, 4)) == hashmap(1, 2, 3, 4)
        @test C["conj"](hashmap(1, 2), hashmap(3, 4)) == hashmap(1, 2, 3, 4)
        @test C["conj"](nothing, 1) == L(1)
        @test C["conj"](nothing, 1, 2) == L(2, 1)
        v = V(1, 2); C["conj"](v, 3); @test v == V(1, 2)
        @test C["assoc"](hashmap(1, 2), 1, 9, 5, 6) == hashmap(1, 9, 5, 6)
        @test C["assoc"](V(1, 2), 0, 9) == V(9, 2)
        @test C["assoc"](nothing, :a, 1) == hashmap(:a, 1)
        @test C["dissoc"](hashmap(1, 2, 3, 4), 1) == hashmap(3, 4)
        @test C["disj"](hashset(1, 2), 1) == hashset(2)
    end
    @testset "predicados" begin
        @test C["nil?"](nothing) && !C["nil?"](false)
        @test C["some?"](false) && !C["some?"](nothing)
        @test C["list?"](L()) && !C["list?"](V()) && C["vector?"](V())
        @test C["map?"](hashmap()) && C["set?"](hashset())
        @test C["coll?"](V()) && !C["coll?"](nothing) && !C["coll?"]("a")
        @test C["sequential?"](V()) && !C["sequential?"](hashset())
        @test C["empty?"](nothing) && C["empty?"](V()) && !C["empty?"](L(1))
        @test C["number?"](1) && C["integer?"](1) && !C["integer?"](1.0) && C["float?"](1.0)
        @test !C["integer?"](true)
        @test C["string?"]("a") && C["keyword?"](keyword("a")) && C["symbol?"](Sym("a"))
        @test C["zero?"](0) && C["pos?"](1) && C["neg?"](-1) && C["even?"](2) && C["odd?"](3)
        @test C["fn?"](C["+"])
    end
    @testset "construtores" begin
        @test C["vec"](L(1, 2)) == V(1, 2)
        @test C["set"](V(1, 1, 2)) == hashset(1, 2)
        @test C["keys"](hashmap(1, 2)) == L(1) && C["vals"](hashmap(1, 2)) == L(2)
        @test C["empty"](V(1)) == V() && C["empty"](nothing) === nothing
    end
    @testset "str / println" begin
        @test C["str"]() == ""
        @test C["str"](nothing) == ""
        @test C["str"]("a", 1, keyword("b"), nothing, 'c') == "a1:bc"
        @test C["str"](V(1, "a")) == "[1 \"a\"]"
        @test C["str"](1//2) == "1/2"
        @test C["str"](true) == "true"
        @test C["pr-str"]("a", 1) == "\"a\" 1"
        out = mktemp() do path, io
            redirect_stdout(io) do
                @test C["println"]("a", V("b"), nothing) === nothing
            end
            flush(io)
            read(path, String)
        end
        @test out == "a [\"b\"] nil\n"
    end
end
