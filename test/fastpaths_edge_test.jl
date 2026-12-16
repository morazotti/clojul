using Clojul: PRange, range_, map_, filter_, reduce_, into, reduced, count, nth, first, print_str, list, vector, hashmap, hashset, PList, PVector

@testset "fastpaths edge" begin
    @testset "range: limites" begin
        @test print_str(range_(1, 4)) == "(1 2 3)"
        @test print_str(range_(-2, 2)) == "(-2 -1 0 1)"
        @test print_str(range_(10, 0, -3)) == "(10 7 4 1)"
        @test print_str(range_(0, 9, 3)) == "(0 3 6)"      # fim exclusivo mesmo quando atingido
        @test print_str(range_(9, 0, -3)) == "(9 6 3)"
        @test count(range_(0, 10, -1)) == 0                # passo na direção errada
        @test count(range_(10, 0, 1)) == 0
        @test count(range_(0, 10, 100)) == 1
        @test print_str(range_(0, 0)) == "()"
        @test count(range_(1_000_000)) == 1_000_000
        @test count(range_(0, 1, 0.1)) == 10
        @test count(range_(0.5, 3)) == 3
        @test print_str(range_(2.5)) == "(0.0 1.0 2.0)"
        @test_throws ArgumentError range_(0, 5, 0.0)
        @test_throws ArgumentError range_(5, 5, 0)
        @test isempty(range_(0))
        @test !isempty(range_(1))
        @test nth(range_(5), 0) == 0
        @test nth(range_(5), 4) == 4
        @test nth(range_(5), 5, :d) == :d
        @test nth(range_(5), -1, :d) == :d
        @test_throws BoundsError nth(range_(5), 5)
    end

    @testset "igualdade/hash" begin
        @test range_(3) == range_(3)
        @test range_(3) != range_(4)
        @test range_(0) == list()
        @test hash(range_(3)) == hash(vector(0, 1, 2))
        @test hash(map_(identity, range_(3))) == hash(range_(3))
        @test map_(x -> x, vector(1, 2)) == filter_(x -> true, list(1, 2))
        @test map_(x -> x, vector(1, 2)) != filter_(x -> true, list(1, 3))
        @test range_(3) != vector(0, 1)
        @test print_str(range_(0)) == "()"
    end

    @testset "map/filter: fontes e preguiça" begin
        @test print_str(map_(identity, "abc")) == "(a b c)" || print_str(map_(identity, "abc")) == "(\\a \\b \\c)"
        @test print_str(map_(x -> x, hashset(1))) == "(1)"
        @test print_str(map_(x -> x, list(1, 2))) == "(1 2)"
        @test print_str(map_(+, nothing, vector(1))) == "()"
        @test print_str(map_(+, vector(1), vector(1, 2), vector(10, 20, 30))) == "(12)"
        @test print_str(map_(+, vector(1, 2), vector(10, 20), vector(100, 200))) == "(111 222)"
        @test print_str(filter_(identity, nothing)) == "()"
        @test print_str(filter_(x -> true, vector())) == "()"
        @test_throws ArgumentError filter_(identity, 1)
        # map sobre map aninhado
        @test reduce_(+, 0, map_(x -> x + 1, map_(x -> x * 2, range_(4)))) == 0 + 3 + 5 + 7 + 1
        # filter só chama pred até o primeiro match
        n = Ref(0)
        fs = filter_(x -> (n[] += 1; x >= 2), range_(1000))
        @test n[] == 0
        @test first(fs) == 2
        @test n[] == 3   # BUG: first = isempty + Base.first, itera o início duas vezes (n[] == 6)
        # nth em lazy
        @test nth(filter_(iseven, range_(100)), 10) == 20
        @test nth(filter_(iseven, range_(10)), 10, :none) == :none
        @test_throws BoundsError nth(map_(identity, range_(3)), 3)
        @test count(map_(identity, vector(1, 2, 3))) == 3
        @test count(filter_(x -> false, vector(1, 2, 3))) == 0
    end

    @testset "reduce: casos de borda" begin
        @test reduce_(+, 0, vector()) == 0
        @test reduce_(+, 5, range_(0)) == 5
        @test reduce_(() -> :empty, nothing) == :empty
        @test reduce_(() -> :empty, vector()) == :empty
        @test reduce_(() -> :empty, range_(0)) == :empty
        @test reduce_(() -> :empty, filter_(x -> false, range_(3))) == :empty
        @test reduce_(+, vector(1)) == 1   # f não é chamada com 1 elemento
        @test reduce_((a, b) -> error("não deve chamar"), vector(1)) == 1
        @test reduce_((a, x) -> a * x, 1, range_(1, 6)) == 120
        @test reduce_(-, 10, vector(1, 2, 3)) == 4
        @test reduce_(-, vector(10, 1, 2, 3)) == 4    # ordem esquerda -> direita
        # reduced no primeiro, no último, sozinho
        @test reduce_((a, x) -> reduced(:stop), 0, range_(10)) == :stop
        @test reduce_((a, x) -> reduced(:stop), range_(10)) == :stop
        @test reduce_((a, x) -> x == 9 ? reduced(a + x) : a + x, 0, range_(10)) == 45
        @test reduce_((a, x) -> reduced(a + x), vector(1)) == 1  # um elemento: f não roda
        # parada antecipada não percorre o resto
        n = Ref(0)
        reduce_((a, x) -> (n[] += 1; x == 2 ? reduced(a) : a), 0, map_(identity, range_(1000)))
        @test n[] == 3   # BUG: first = isempty + Base.first, itera o início duas vezes (n[] == 6)
        # reduced aninhado não é desembrulhado duas vezes
        @test reduce_((a, x) -> reduced(reduced(x)), 0, vector(1)).val == 1
        @test reduce_(+, 0, map_(+, range_(5), range_(5))) == 20
        # init nil é um valor
        @test reduce_((a, x) -> a === nothing ? x : a + x, nothing, vector(1, 2)) == 3
        @test_throws ArgumentError reduce_(+, 0, 5)
        # tipo-estabilidade
        g(n) = reduce_(+, 0, map_(x -> x * 2, range_(n)))
        @test @inferred(g(10)) == 90
    end

    @testset "into: casos de borda" begin
        @test into(nothing, nothing) == list()
        @test into(nothing, vector(1, 2)) == list(2, 1)
        @test into(list(), range_(3)) == list(2, 1, 0)
        @test into(list(1, 2), nothing) == list(1, 2)
        @test into(list(1), list(2, 3)) == list(3, 2, 1)
        @test into(vector(1), vector(2, 3)) == vector(1, 2, 3)
        @test into(vector(), filter_(iseven, range_(7))) == vector(0, 2, 4, 6)
        @test into(vector(), hashset(1)) == vector(1)
        @test into(hashset(1), nothing) == hashset(1)
        @test into(hashset(1, 2), vector(2, 3)) == hashset(1, 2, 3)
        @test into(hashset(), map_(x -> x % 3, range_(10))) == hashset(0, 1, 2)
        @test into(hashmap(:a, 1), vector(vector(:a, 2))) == hashmap(:a, 2)   # sobrescreve
        @test into(hashmap(), hashmap(:a, 1, :b, 2)) == hashmap(:a, 1, :b, 2)
        @test into(hashmap(), nothing) == hashmap()
        @test_throws ArgumentError into(hashmap(), vector(vector(1, 2, 3)))
        @test_throws ArgumentError into(hashmap(), vector(nothing))
        @test_throws ArgumentError into(vector(), 5)
        # não muta os argumentos
        s = hashset(1); into(s, vector(2)); @test s == hashset(1)
        m = hashmap(:a, 1); into(m, vector(vector(:b, 2))); @test m == hashmap(:a, 1)
        l = list(1); into(l, vector(2)); @test l == list(1)
        src = vector(1, 2); into(vector(), src); @test src == vector(1, 2)
    end

    @testset "count" begin
        @test count(range_(7)) == 7
        @test count(map_(identity, range_(7))) == 7
        @test count(filter_(iseven, range_(7))) == 4
    end
end

@testset "fastpaths via eval-string" begin
    ev(s) = Clojul.eval_string(s)
    @test ev("(reduce + 0 (map inc (range 5)))") == 15
    @test ev("(count (filter (fn [x] (< x 3)) (range 10)))") == 3
    @test ev("(into [] (map inc [1 2 3]))") == Clojul.vector(2, 3, 4)
    @test ev("(reduce (fn [a x] (if (> x 3) (reduced a) (+ a x))) 0 (range 100))") == 6
    @test ev("(= (range 3) [0 1 2])") == true
end
