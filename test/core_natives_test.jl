# Um testset por função nativa do core (src/core.jl), via eval_string.
using Test
using Clojul

@testset "core nativo, por função" begin
    reset_namespaces!()
    ev(s) = Clojul.print_str(eval_string(s))

    @testset "aritmética e comparação" begin
        @test ev("(<= 1 1 2)") == "true" && ev("(<= 2 1)") == "false"
        @test ev("(> 3 2 1)") == "true" && ev("(> 1 1)") == "false"
        @test ev("(>= 2 2 1)") == "true" && ev("(>= 1 2)") == "false"
        @test ev("(quot 7 2)") == "3" && ev("(quot -7 2)") == "-3"
        @test ev("(rem -7 2)") == "-1"
        @test ev("(mod -7 2)") == "1" && ev("(mod 7 3)") == "1"
        @test ev("[(zero? 0) (zero? 1)]") == "[true false]"
        @test ev("[(pos? 1) (pos? 0)]") == "[true false]"
        @test ev("[(neg? -1) (neg? 0)]") == "[true false]"
        @test ev("[(odd? 3) (odd? 4)]") == "[true false]"
    end

    @testset "predicados" begin
        @test ev("[(nil? nil) (nil? false)]") == "[true false]"
        @test ev("[(some? nil) (some? false)]") == "[false true]"
        @test ev("[(true? true) (true? 1)]") == "[true false]"
        @test ev("[(false? false) (false? nil)]") == "[true false]"
        @test ev("[(not nil) (not 0)]") == "[true false]"
        @test ev("[(number? 1) (number? \"1\")]") == "[true false]"
        @test ev("[(integer? 1) (integer? 1.5)]") == "[true false]"
        @test ev("[(float? 1.5) (float? 1)]") == "[true false]"
        @test ev("[(string? \"a\") (string? :a)]") == "[true false]"
        @test ev("[(keyword? :a) (keyword? 'a)]") == "[true false]"
        @test ev("[(symbol? 'a) (symbol? :a)]") == "[true false]"
        @test ev("[(char? \\a) (char? \"a\")]") == "[true false]"
        @test ev("[(fn? inc) (fn? 1)]") == "[true false]"
        @test ev("[(list? '(1)) (list? [1])]") == "[true false]"
        @test ev("[(vector? [1]) (vector? '(1))]") == "[true false]"
        @test ev("[(map? {}) (map? [])]") == "[true false]"
        @test ev("[(set? #{}) (set? [])]") == "[true false]"
        @test ev("[(coll? [1]) (coll? 1)]") == "[true false]"
        @test ev("[(seq? '(1)) (seq? [1])]") == "[true false]"
        @test ev("[(sequential? [1]) (sequential? #{1})]") == "[true false]"
        @test ev("[(seqable? nil) (seqable? [1]) (seqable? 1)]") == "[true true false]"
        @test ev("[(empty? []) (empty? nil) (empty? [1])]") == "[true true false]"
        @test ev("[(contains? {:a 1} :a) (contains? {:a 1} :b) (contains? #{1} 1) (contains? [5 6] 1)]") == "[true false true true]"
    end

    @testset "construtores e acesso" begin
        @test ev("(vector 1 2)") == "[1 2]"
        @test ev("(vec '(1 2))") == "[1 2]"
        @test ev("(hash-map :a 1 :b 2)") == "{:a 1, :b 2}"
        @test ev("(hash-set 1 2)") == "#{1 2}"
        @test ev("(count (set [1 1 2]))") == "2"
        @test ev("(cons 0 [1 2])") == "(0 1 2)"
        @test ev("(cons 0 nil)") == "(0)"
        @test ev("(into [] '(1 2))") == "[1 2]"
        @test ev("(into #{} [1 1 2])") == "#{1 2}"
        @test ev("(into {} [[:a 1]])") == "{:a 1}"
        @test ev("(get {:a 1} :a)") == "1"
        @test ev("(get {:a 1} :b)") == "nil"
        @test ev("(get {:a 1} :b 9)") == "9"
        @test ev("(get [10 20] 1)") == "20"
        @test ev("(keys {:a 1 :b 2})") == "(:a :b)"
        @test ev("(vals {:a 1 :b 2})") == "(1 2)"
        @test ev("(dissoc {:a 1 :b 2} :a)") == "{:b 2}"
        @test ev("(empty [1 2])") == "[]"
        @test ev("(empty {:a 1})") == "{}"
        @test ev("(identity 5)") == "5"
    end

    @testset "seq" begin
        @test ev("(first [1 2])") == "1" && ev("(first nil)") == "nil"
        @test ev("(second [1 2 3])") == "2"
        @test ev("(rest [1 2 3])") == "(2 3)" && ev("(rest [])") == "()"
        @test ev("(next [1 2])") == "(2)" && ev("(next [1])") == "nil"
        @test ev("(last [1 2 3])") == "3"
        @test ev("(nth [1 2 3] 1)") == "2"
        @test ev("(nth [1 2 3] 5 :d)") == ":d"
        @test ev("(seq [])") == "nil" && ev("(seq [1 2])") == "(1 2)"
        @test ev("(reverse [1 2 3])") == "(3 2 1)"
        @test ev("(sort [3 1 2])") == "(1 2 3)"
        @test ev("(subvec [1 2 3 4] 1 3)") == "[2 3]"
        @test ev("(concat [1] '(2) [3])") == "(1 2 3)"
        @test ev("(list* 1 2 [3 4])") == "(1 2 3 4)"
        @test ev("(apply + 1 2 [3 4])") == "10"
    end

    @testset "reduced" begin
        @test ev("(reduce (fn [a x] (if (> x 2) (reduced a) (+ a x))) 0 [1 2 3 4])") == "3"
        @test ev("[(reduced? (reduced 1)) (reduced? 1)]") == "[true false]"
    end

    @testset "impressão" begin
        @test ev("(pr-str [1 \"a\" :k])") == "\"[1 \\\"a\\\" :k]\""
        out = mktemp() do _, io
            redirect_stdout(io) do
                eval_string("(print 1 2) (println \"x\") (prn \"y\")")
            end
            flush(io); seekstart(io); read(io, String)
        end
        @test out == "1 2x\n\"y\"\n"
    end
end

@testset "captura de nomes em macros do core" begin
    reset_namespaces!()
    ev(s) = Clojul.print_str(eval_string(s))
    # temporários das macros do core não capturam locais do usuário
    @test ev("(let [x 1] (or nil x))") == "1"
    @test ev("(let [or__1 5 x 2] (or nil x))") == "2"
    @test ev("(let [and__1 5 x 2] (and true x))") == "2"
    @test ev("(let [x 3] (doto [] (conj x)))") == "[]"
    @test ev("(let [g 1] (-> g inc))") == "2"
    @test ev("(let [v 4] (if-let [v (inc v)] v :no))") == "5"
    @test ev("(let [i 7] (dotimes [j 2] i) i)") == "7"
    # or/and avaliam a expressão uma só vez
end
