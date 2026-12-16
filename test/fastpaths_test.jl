using Clojul: PRange, range_, map_, filter_, reduce_, into, reduced, count, nth, first, print_str, list, vector, hashmap, hashset, PList, PVector

@testset "fastpaths" begin
    @testset "range" begin
        @test print_str(range_(5)) == "(0 1 2 3 4)"
        @test print_str(range_(2, 5)) == "(2 3 4)"
        @test print_str(range_(0, 10, 3)) == "(0 3 6 9)"
        @test print_str(range_(5, 0, -2)) == "(5 3 1)"
        @test print_str(range_(0, 1, 0.25)) == "(0.0 0.25 0.5 0.75)"
        @test count(range_(0)) == 0
        @test count(range_(-3)) == 0
        @test count(range_(3, 3)) == 0
        @test count(range_(5, 0)) == 0
        @test range_(3).r isa UnitRange{Int}
        @test range_(0, 10, 2).r isa StepRange{Int,Int}
        @test_throws ArgumentError range_(0, 5, 0)
        @test range_(3) == list(0, 1, 2)
        @test list(0, 1, 2) == range_(3)
        @test range_(3) == vector(0, 1, 2)
        @test hash(range_(3)) == hash(list(0, 1, 2))
        @test first(range_(3)) == 0
        @test first(range_(0)) === nothing
        @test nth(range_(5), 2) == 2
        @test nth(range_(5), 9, :d) == :d
    end

    @testset "map/filter" begin
        v = vector(1, 2, 3, 4)
        @test print_str(map_(x -> x * 2, v)) == "(2 4 6 8)"
        @test print_str(map_(+, v, range_(10, 100, 10))) == "(11 22 33 44)"
        @test print_str(map_(+, v, range_(2))) == "(1 3)"
        @test print_str(map_(identity, nothing)) == "()"
        @test print_str(filter_(iseven, v)) == "(2 4)"
        @test print_str(filter_(x -> x === nothing ? false : x, vector(1, nothing, false, 2))) == "(1 2)"
        @test print_str(filter_(iseven, map_(x -> x + 1, range_(6)))) == "(2 4 6)"
        @test count(filter_(iseven, range_(10))) == 5
        @test nth(map_(x -> x * x, range_(10)), 3) == 9
        @test map_(x -> x + 1, range_(3)) == list(1, 2, 3)
        @test isempty(filter_(x -> false, range_(5)))
        @test !isempty(map_(identity, range_(1)))
        # preguiça: não chama f até ser percorrido
        n = Ref(0)
        m = map_(x -> (n[] += 1; x), range_(5))
        @test n[] == 0
        @test first(m) == 0
        @test_throws ArgumentError map_(identity, 42)
    end

    @testset "reduce" begin
        @test reduce_(+, 0, range_(101)) == 5050
        @test reduce_(+, range_(101)) == 5050
        @test reduce_(+, vector(1, 2, 3)) == 6
        @test reduce_((a=0, b=0) -> a + b, vector()) == 0
        @test reduce_(+, vector(7)) == 7
        @test reduce_(+, 10, nothing) == 10
        @test reduce_(+, 0, filter_(iseven, map_(x -> x * 3, range_(10)))) == 3 * (0 + 2 + 4 + 6 + 8)
        @test reduce_((a, x) -> x > 3 ? reduced(a) : a + x, 0, range_(100)) == 6
        @test reduce_((a, x) -> x > 3 ? reduced(a) : a + x, range_(100)) == 6
        @test reduce_((a, x) -> a + x.items[2], 0, hashmap(:a, 1, :b, 2)) == 3
        @test reduce_(+, 0, hashset(1, 2, 3)) == 6
    end

    @testset "into" begin
        @test into(vector(), range_(3)) == vector(0, 1, 2)
        @test into(vector(9), map_(inc -> inc + 1, vector(1, 2))) == vector(9, 2, 3)
        @test into(nothing, range_(3)) == list(2, 1, 0)
        @test into(list(9), vector(1, 2)) == list(2, 1, 9)
        @test into(hashset(), vector(1, 1, 2)) == hashset(1, 2)
        @test into(hashmap(), vector(vector(:a, 1), vector(:b, 2))) == hashmap(:a, 1, :b, 2)
        @test into(hashmap(), map_(x -> vector(x, x), range_(2))) == hashmap(0, 0, 1, 1)
        @test into(vector(), hashmap(:a, 1)) == vector(vector(:a, 1))
        @test into(vector(), nothing) == vector()
        @test_throws ArgumentError into(hashmap(), vector(1))
        orig = vector(1)
        into(orig, range_(3))
        @test orig == vector(1)   # persistência
    end

    @testset "sem alocação por elemento" begin
        f(n) = reduce_(+, 0, filter_(iseven, map_(x -> x * 3, range_(n))))
        f(10)
        @test (@allocated f(100_000)) < 2000
    end
end
