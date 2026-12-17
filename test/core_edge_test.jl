using Test
using Clojul
import Clojul: CORE

# Casos de borda do core nativo, por tipo (list/vector/map/set/nil).
@testset "core edge" begin
    C = CORE; L = list; V = vector

    @testset "seq sobre cada tipo" begin
        @test C["first"](L()) === nothing && C["first"](V(nothing)) === nothing
        @test C["rest"](L()) == L() && C["next"](L()) === nothing
        @test C["seq"](L()) === nothing && C["seq"](V(nothing)) == L(nothing)
        @test C["seq"](hashset(1, 2)) == L(1, 2)
        @test C["last"](nothing) === nothing && C["second"](V(1)) === nothing
        @test C["cons"](1, hashmap(2, 3)) == L(1, V(2, 3))
        @test C["seq?"](C["rest"](V(1))) && !C["seq?"](V(1)) && !C["seq?"](nothing)
        @test_throws ArgumentError C["count"](42)
        @test_throws ArgumentError C["empty?"](42)
    end

    @testset "count / nth / get / contains?" begin
        @test C["count"](L()) == 0
        @test C["nth"](nothing, 0, :d) == :d
        @test C["nth"](V(1), -1, :d) == :d
        @test_throws BoundsError C["nth"](V(1), -1)
        @test_throws BoundsError C["nth"](L(1), 3)
        @test C["get"](L(1, 2), 0) === nothing
        @test C["get"](hashmap(nothing, 1), nothing) == 1
        @test C["get"](hashmap(1, false), 1, 9) === false
        @test C["get"](V(1), -1) === nothing
        @test C["get"](V(1), "a") === nothing
        @test C["contains?"](V(1, 2), 1) && !C["contains?"](V(1, 2), 2)
        @test C["contains?"](hashset(1), 1) && !C["contains?"](hashset(1), 2)
    end

    @testset "conj / assoc / dissoc / disj" begin
        @test C["conj"](L(), 1, 2, 3) == L(3, 2, 1)
        @test C["conj"](hashset(1), 1) == hashset(1)
        @test C["conj"](hashmap(1, 2), nothing) == hashmap(1, 2)
        @test C["conj"](nothing, nothing) == L(nothing)
        @test_throws ArgumentError C["conj"](hashmap(), V(1, 2, 3))
        @test C["assoc"](V(1), 1, 2) == V(1, 2)          # índice == count acrescenta
        @test_throws BoundsError C["assoc"](V(1), 5, 2)
        s = hashset(1, 2); C["disj"](s, 1); @test s == hashset(1, 2)
        m = hashmap(1, 2); C["dissoc"](m, 1); C["assoc"](m, 3, 4); @test m == hashmap(1, 2)
        @test C["dissoc"](nothing, 1) === nothing
        @test C["dissoc"](hashmap(1, 2), 9) == hashmap(1, 2)
    end

    @testset "aritmética e comparação" begin
        @test C["/"](4, 2) === 2 && C["/"](1//2, 2) == 1//4
        @test C["/"](1, 0.0) == Inf
        @test C["quot"](-7, 2) == -3 && C["rem"](-7, 2) == -1 && C["mod"](-7, 2) == 1
        @test_throws DivideError C["quot"](1, 0)
        @test C["zero?"](0.0)
        @test_throws ArgumentError C["<"](1, nothing)
        @test_throws ArgumentError C["<"]("a", "b")
        @test !C["="](1//2, 0.5) && !C["="](NaN, NaN)
        @test !C["="]("a", 'a') && !C["="](nothing, L()) && !C["="](hashset(), L())
        @test C["="](L(), V()) && C["="](V(1, V(2)), L(1, L(2)))
        @test !C["="](hashmap(1, 2), hashmap(1, 3))
    end

    @testset "str / pr-str" begin
        @test C["str"]("a", nothing, "b") == "ab"
        @test C["str"](L(1, "a", nothing)) == "(1 \"a\" nil)"
        @test C["str"](V('a')) == "[\\a]" && C["str"](1.0) == "1.0"
        @test C["str"](Sym("a/b")) == "a/b"
        @test C["pr-str"]() == "" && C["pr-str"](nothing) == "nil"
        @test C["pr-str"]("a\"b\n") == "\"a\\\"b\\n\""
        @test C["pr-str"](V(1//2)) == "[1/2]"
    end

    @testset "unchecked: bordas" begin
        mx, mn = typemax(Int), typemin(Int)
        for f in ("unchecked-add", "unchecked-subtract", "unchecked-multiply")
            @test_throws ArgumentError C[f](true, 1)
            @test_throws ArgumentError C[f](1, nothing)
            @test_throws ArgumentError C[f]("a", 1)
        end
        for f in ("unchecked-inc", "unchecked-dec", "unchecked-negate")
            @test_throws ArgumentError C[f](nothing)
            @test_throws ArgumentError C[f](false)
        end
        @test C["unchecked-add"](mn, -1) == mx
        @test C["unchecked-subtract"](mx, -1) == mn
        @test C["unchecked-multiply"](mn, -1) == mn
        @test C["unchecked-multiply"](mx, mx) == 1
        @test C["unchecked-add"](1.5, 2) == 3.5          # float sem wrap
        @test C["unchecked-inc"](mx) isa Int
        # versões checadas continuam lançando
        @test_throws OverflowError C["+"](mx, 1)
        @test_throws OverflowError C["-"](mn, 1)
        @test_throws OverflowError C["*"](mx, 2)
        @test_throws OverflowError C["inc"](mx)
        @test_throws OverflowError C["dec"](mn)
        # como valor de primeira classe, via eval
        @test eval_string("(apply unchecked-add [9223372036854775807 1])") == mn
        @test eval_string("(reduce unchecked-multiply [9223372036854775807 2])") == -2
        @test eval_string("(map unchecked-inc [9223372036854775807 1])") == eval_string("[$mn 2]") ||
              collect(eval_string("(map unchecked-inc [9223372036854775807 1])")) == [mn, 2]
    end
    @testset "construtores" begin
        @test C["vec"](nothing) == V() && C["vec"](hashmap(1, 2)) == V(V(1, 2))
        @test C["set"](nothing) == hashset() && C["set"]("aab") == hashset('a', 'b')
        @test C["keys"](hashmap()) == L() && C["vals"](hashmap(1, 2, 3, 4)) == L(2, 4)
        @test C["empty"](hashmap(1, 2)) == hashmap() && C["empty"](42) === nothing
    end

    # Divergências em relação ao Clojure (falham hoje).
    @testset "divergências do Clojure" begin
        # booleanos não são números em Clojure
        @test !C["number?"](true)
        @test_throws ArgumentError C["+"](1, true)
        # (= true 1) e (== true 1) => erro/false
        @test !C["="](true, 1)
        @test !C["="](1, true)
        # (assoc '(1) 0 2) => ClassCastException, não StackOverflow
        @test_throws ArgumentError C["assoc"](L(1), 0, 2)
        # (disj nil 1) => nil
        @test C["disj"](nothing, 1) === nothing
        # overflow de long lança ArithmeticException em +, * (não dá a volta)
        @test_throws Exception C["+"](typemax(Int), 1)
        @test_throws Exception C["*"](typemax(Int), 2)
    end
end
