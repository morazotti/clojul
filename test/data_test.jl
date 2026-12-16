using Clojul
using Clojul: vec, get, keys, vals, first, name, namespace, conj, count, contains

@testset "data" begin
    @testset "symbol/keyword" begin
        @test Sym("a/b") == Sym("a", "b")
        @test namespace(Sym("a/b")) == "a" && name(Sym("/")) == "/"
        @test hash(Sym("x")) == hash(Sym("x"))
        @test keyword("a") === keyword("a")
        @test keyword("a/b") === keyword("a", "b")
        @test keyword("a") != keyword("b")
    end

    @testset "igualdade e hash" begin
        @test list(1, 2) == vector(1, 2)
        @test hash(list(1, 2)) == hash(vector(1, 2))
        @test vector(1, 2) != vector(2, 1)
        a = hashmap(keyword("a"), 1, keyword("b"), 2)
        b = hashmap(keyword("b"), 2, keyword("a"), 1)
        @test a == b && hash(a) == hash(b)
        @test hashset(1, 2, 3) == hashset(3, 2, 1)
        @test hash(hashset(1, 2)) == hash(hashset(2, 1))
        @test hashmap(vector(1, 2), :x) == hashmap(list(1, 2), :x)
        m = hashmap(vector(1, 2), "v")
        @test get(m, list(1, 2)) == "v"
        @test hashset(vector(1), vector(1)) == hashset(vector(1))
        @test length(hashset(vector(1), list(1))) == 1
    end

    @testset "persistência" begin
        v = vector(1, 2); v2 = conj(v, 3)
        @test v == vector(1, 2) && v2 == vector(1, 2, 3)
        l = list(1); @test conj(l, 0) == list(0, 1) && l == list(1)
        m = hashmap(:a, 1); m2 = assoc(m, :b, 2)
        @test length(m) == 1 && length(m2) == 2
        m3 = dissoc(m2, :a)
        @test length(m2) == 2 && length(m3) == 1 && get(m3, :a) === nothing
        s = hashset(1); s2 = conj(s, 2)
        @test length(s) == 1 && length(s2) == 2
        @test disj(s2, 1) == hashset(2) && length(s2) == 2
        @test assoc(v, 0, 9) == vector(9, 2) && v == vector(1, 2)
        @test conj(m, vector(:c, 3)) == hashmap(:a, 1, :c, 3)
        @test conj(nothing, 1) == list(1)
        @test get(m, :zz, 42) == 42
        @test count(hashset()) == 0 && nth(v, 1) == 2
    end

    @testset "print-str" begin
        k = keyword
        @test print_str(nothing) == "nil"
        @test print_str(true) == "true"
        @test print_str(1) == "1"
        @test print_str(1.5) == "1.5"
        @test print_str(Inf) == "##Inf"
        @test print_str("a\"b\n") == "\"a\\\"b\\n\""
        @test print_str('a') == "\\a" && print_str('\n') == "\\newline"
        @test print_str(Sym("a/b")) == "a/b"
        @test print_str(k("a/b")) == ":a/b"
        @test print_str(list(1, 2)) == "(1 2)"
        @test print_str(list()) == "()"
        @test print_str(vector(1, "x", k("a"))) == "[1 \"x\" :a]"
        @test print_str(hashmap(k("a"), 1, k("b"), vector())) == "{:a 1, :b []}"
        @test print_str(hashset(1, 2)) == "#{1 2}"
        @test print_str(vector(list(Sym("f"), 1), nothing)) == "[(f 1) nil]"
        @test string(vector(1)) == "[1]"
    end
end
