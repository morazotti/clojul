using Clojul
using Clojul: vec, get, keys, vals, first, conj, count, contains

@testset "data: casos-limite" begin
    k = keyword
    a, b, c, d, z = k("a"), k("b"), k("c"), k("d"), k("zz")

    @testset "construtores" begin
        @test_throws ArgumentError hashmap(1)
        @test hashmap(1, 2, 1, 3) == hashmap(1, 3) && length(hashmap(1, 2, 1, 3)) == 1
        @test length(hashset(1, 1, 1)) == 1
        @test isempty(list()) && isempty(vector()) && isempty(hashmap()) && isempty(hashset())
        @test !isempty(vector(nothing))
    end

    @testset "igualdade" begin
        @test list() == vector() && hash(list()) == hash(vector())
        @test hashmap() != hashset() && vector() != hashmap()
        @test_broken vector(1) != vector(1.0)   # Clojure: (= [1] [1.0]) é false; Julia isequal(1, 1.0) é true
        @test Sym("a") != a && Sym("a") != Sym("a", "b") && Sym("a", "b") != Sym("b", "a")
        @test a != k("a", "a")
        @test vector(vector(1)) == list(list(1))
        @test hashmap(a, hashset(1, 2)) == hashmap(a, hashset(2, 1))
        @test hashmap(a, 1) != hashmap(a, 2) && hashmap(a, 1) != hashmap(b, 1)
        @test hashset(1, 2) != hashset(1, 2, 3) && hashset(1, 2) != hashset(1, 3)
        @test vector(1) != vector(1, 2)
        @test vector(nothing) != vector()
        @test get(hashmap(a, nothing), a, 5) === nothing
    end

    @testset "chaves compostas e nil" begin
        m = hashmap(nothing, 1, hashset(1), 2, hashmap(a, 1), 3)
        @test get(m, nothing) == 1 && get(m, hashset(1)) == 2 && get(m, hashmap(a, 1)) == 3
        @test contains(m, nothing) && !contains(m, z)
        @test conj(hashset(), nothing) == hashset(nothing)
    end

    @testset "operacoes" begin
        v = vector(1, 2, 3)
        @test conj(v, 4, 5) == vector(1, 2, 3, 4, 5)
        @test conj(list(1), 2, 3) == list(3, 2, 1)
        @test length(conj(hashset(1), 1)) == 1
        @test conj(hashmap(), Pair(a, 1)) == hashmap(a, 1)
        @test_throws ArgumentError conj(hashmap(), 1)
        @test_throws ArgumentError conj(hashmap(), vector(1, 2, 3))
        @test assoc(v, 3, 4) == vector(1, 2, 3, 4)
        @test_throws BoundsError assoc(v, 5, 0)
        @test_throws BoundsError assoc(v, -1, 0)
        @test assoc(nothing, a, 1) == hashmap(a, 1)
        @test assoc(hashmap(), a, 1, b, 2) == hashmap(a, 1, b, 2)
        m = hashmap(a, 1)
        @test dissoc(m, z) == m && dissoc(m, a) == hashmap()
        @test dissoc(hashmap(a, 1, b, 2, c, 3), a, c) == hashmap(b, 2)
        @test dissoc(nothing, a) === nothing
        @test disj(hashset(1, 2, 3), 1, 3) == hashset(2) && disj(hashset(1), 9) == hashset(1)
        # sobrescrever não muda a posição de inserção
        @test print_str(assoc(hashmap(a, 1, b, 2), a, 9)) == "{:a 9, :b 2}"
        # remover e reinserir vai para o fim
        @test print_str(assoc(dissoc(hashmap(a, 1, b, 2), a), a, 1)) == "{:b 2, :a 1}"
        @test print_str(disj(hashset(1, 2, 3), 2)) == "#{1 3}"
    end

    @testset "acesso" begin
        v = vector(a, b)
        @test nth(v, 0) == a && nth(v, 1) == b
        @test_throws BoundsError nth(v, 2)
        @test_throws BoundsError nth(v, -1)
        @test nth(v, 9, d) == d && nth(v, -1, d) == d
        @test get(v, 1) == b && get(v, 2) === nothing && get(v, -1) === nothing
        @test get(v, "x", d) == d
        @test get(hashset(1), 1) == 1 && get(hashset(1), 2) === nothing
        @test get(nothing, a) === nothing && get(nothing, a, 3) == 3
        @test first(list()) === nothing && first(vector(7, 8)) == 7 && first(nothing) === nothing
        @test count(nothing) == 0 && count("abc") == 3 && count(hashmap(1, 2)) == 1
        @test contains(vector(1), 0) && !contains(vector(1), 1) && !contains(vector(1), "a")
        m = hashmap(a, 1, b, 2)
        @test keys(m) == list(a, b) && vals(m) == list(1, 2)
        @test collect(m) == Any[vector(a, 1), vector(b, 2)]
        @test collect(hashset(3, 1)) == Any[3, 1]
        @test collect(vector(1, 2)) == Any[1, 2]
    end

    @testset "persistencia: sem aliasing" begin
        m = hashmap(a, 1); m2 = assoc(m, b, 2); m3 = dissoc(m2, a)
        @test print_str(m) == "{:a 1}" && print_str(m2) == "{:a 1, :b 2}" && print_str(m3) == "{:b 2}"
        s = hashset(1); s2 = conj(s, 2); s3 = disj(s2, 1)
        @test print_str(s) == "#{1}" && print_str(s2) == "#{1 2}" && print_str(s3) == "#{2}"
        l = list(1); conj(l, 0); @test print_str(l) == "(1)"
        v = vector(1); conj(v, 0); assoc(v, 0, 9); @test print_str(v) == "[1]"
        src = Any[1, 2]; w = Clojul.vec(src); push!(src, 3)
        @test length(w) == 2
    end

    @testset "print-str" begin
        @test print_str(-Inf) == "##-Inf" && print_str(NaN) == "##NaN"
        @test print_str(-0.5) == "-0.5"
        @test print_str(big"10000000000000000000000") == "10000000000000000000000"
        for (ch, s) in ['\t' => "\\tab", '\r' => "\\return", '\b' => "\\backspace",
                        '\f' => "\\formfeed", ' ' => "\\space", 'λ' => "\\λ"]
            @test print_str(ch) == s
        end
        @test print_str("tab\t\r\b\f") == "\"tab\\t\\r\\b\\f\""
        @test print_str("\\") == "\"\\\\\""
        @test print_str(Sym("ns", "n")) == "ns/n" && print_str(Sym("/")) == "/"
        @test print_str(hashmap()) == "{}" && print_str(hashset()) == "#{}" && print_str(vector()) == "[]"
        @test print_str(hashmap(hashmap(a, 1), vector())) == "{{:a 1} []}"
        @test print_str(list(nothing, true, false)) == "(nil true false)"
        @test print_str(list(list(list()))) == "((()))"
        @test sprint(show, hashmap(a, 1)) == "{:a 1}"
        @test sprint(show, a) == ":a" && sprint(show, Sym("a")) == "a"
        @test sprint(print_str, vector(1)) == "[1]"
    end
end
