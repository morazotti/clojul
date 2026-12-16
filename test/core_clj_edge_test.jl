# Casos de borda de src/core.cljl (clojure.core em Clojure). Valores esperados
# seguem Clojure, salvo as limitações conhecidas (seqs eager, sem destructuring).
using Test
using Clojul

@testset "core.cljl bordas" begin
    reset_namespaces!()
    ev(s) = Clojul.print_str(eval_string(s))

    @testset "macros: curto-circuito e formas vazias" begin
        @test ev("(and nil (/ 1 0))") == "nil"
        @test ev("(or 1 (/ 1 0))") == "1"
        @test ev("(and false)") == "false"
        @test ev("(or false)") == "false"
        @test ev("(and 1 false 2)") == "false"
        @test ev("(or nil nil)") == "nil"
        @test ev("(and 1 (or nil (and 2 3)))") == "3"
        @test ev("(cond)") == "nil"
        @test ev("(cond true)") == "nil"
        @test ev("(cond nil 1 :else 2)") == "2"
        @test ev("(when true)") == "nil"
        @test ev("(when false (/ 1 0))") == "nil"
        @test ev("(when-not true 1)") == "nil"
        @test ev("(if-let [x false] 1 2)") == "2"
        @test ev("(if-let [x 0] x 2)") == "0"
        @test ev("(when-let [x nil] 1)") == "nil"
        @test ev("(when-let [x 1])") == "nil"
        @test ev("(while false 1)") == "nil"
        @test ev("(dotimes [i 0] (/ 1 0))") == "nil"
        @test ev("(let [x 1] (and x (or nil x)))") == "1"
        @test ev("(let [or 5] or)") == "5"
        @test ev("(let [when 5] when)") == "5"
    end

    @testset "threading" begin
        @test ev("(-> 1)") == "1"
        @test ev("(->> 1)") == "1"
        @test ev("(-> [1 2] first)") == "1"
        @test ev("(-> 5 (- 2))") == "3"
        @test ev("(->> 5 (- 2))") == "-3"
        @test ev("(->> [1 2 3] (map inc) (filter even?))") == "(2 4)"
        @test ev("(-> \"a\" (str \"b\") (str \"c\"))") == "\"abc\""
        @test ev("(-> [1 2 3] (conj 4) count)") == "4"
        @test ev("(->> [3 1 2] sort (take 2))") == "(1 2)"
    end

    @testset "defn" begin
        @test ev("(defn f0 [] 1) (f0)") == "1"
        @test ev("(defn fv [& a] a) (fv)") == "nil"
        @test ev("(defn fv2 [& a] a) (fv2 1 2)") == "(1 2)"
        @test_throws MethodError eval_string("(defn f1 [x] x) (f1)")
        @test_throws MethodError eval_string("(defn f2 ([x] x)) (f2 1 2)")
        @test ev("(defn lp [n] (if (= n 0) 0 (recur (dec n)))) (lp 1000000)") == "0"
        @test ev("(defn sm [n] (loop [i 0 acc 0] (if (< i n) (recur (inc i) (+ acc i)) acc))) (sm 100000)") == "4999950000"
    end

    @testset "namespaces" begin
        @test ev("(ns foo) (defn f [x] (when x (-> x inc))) (f 1)") == "2"
        @test ev("(ns bar) (and 1 2)") == "2"
        @test ev("(in-ns 'user) (when true 1)") == "1"
    end

    @testset "take/drop/partition" begin
        @test ev("(take -1 [1 2])") == "()"
        @test ev("(take 2 nil)") == "()"
        @test ev("(take 2 {:a 1 :b 2 :c 3})") == "([:a 1] [:b 2])"
        @test ev("(take 2 \"abc\")") == "(\\a \\b)"
        @test ev("(drop -1 [1 2])") == "(1 2)"
        @test ev("(drop 1 nil)") == "()"
        @test ev("(drop 0 [1])") == "(1)"
        @test ev("(drop 1 \"abc\")") == "(\\b \\c)"
        @test ev("(take-while even? [])") == "()"
        @test ev("(take-while even? nil)") == "()"
        @test ev("(drop-while even? [2 4])") == "()"
        @test ev("(partition 2 [1 2 3 4 5])") == "((1 2) (3 4))"
        @test ev("(partition 2 [])") == "()"
        @test ev("(partition 3 [1 2])") == "()"
        @test ev("(partition 1 [1 2])") == "((1) (2))"
        @test ev("(count (take 100000 (range 200000)))") == "100000"
    end

    @testset "map/filter derivados" begin
        @test ev("(remove even? nil)") == "()"
        @test ev("(mapv + [1 2] [10 20 30])") == "[11 22]"
        @test ev("(mapv inc nil)") == "[]"
        @test ev("(mapv (fn [a b] [a b]) [1 2] [3 4])") == "[[1 3] [2 4]]"
        @test ev("(filterv even? [1 2 3 4])") == "[2 4]"
        @test ev("(mapcat identity [])") == "()"
        @test ev("(mapcat (fn [x] [x]) nil)") == "()"
        @test ev("(mapcat list [1 2] [3 4])") == "(1 3 2 4)"
        @test ev("(mapcat reverse [[1 2] [3 4]])") == "(2 1 4 3)"
        @test ev("(keep identity [1 nil false 2])") == "(1 false 2)"
        @test ev("(repeat 3 :a)") == "(:a :a :a)"
        @test ev("(repeat 0 :a)") == "()"
        @test ev("(repeatedly 2 (fn [] 1))") == "(1 1)"
    end

    @testset "predicados sobre coleções" begin
        @test ev("(some even? nil)") == "nil"
        @test ev("(some identity [nil false])") == "nil"
        @test ev("(some identity [nil 3])") == "3"
        @test ev("(some (fn [x] (and (even? x) x)) [1 2 3])") == "2"
        @test ev("(every? even? [])") == "true"
        @test ev("(every? even? nil)") == "true"
        @test ev("(not-any? even? [1 3])") == "true"
        @test ev("(not-every? even? [2 3])") == "true"
    end

    @testset "flatten/butlast/interleave/distinct" begin
        @test ev("(butlast [1 2 3])") == "(1 2)"
        @test ev("(butlast [1])") == "nil"
        @test ev("(butlast [])") == "nil"
        @test ev("(butlast nil)") == "nil"
        @test ev("(flatten [])") == "()"
        @test ev("(flatten nil)") == "()"
        @test ev("(flatten [1 [2 [3 [4]]]])") == "(1 2 3 4)"
        @test ev("(flatten [[] [[]]])") == "()"
        @test ev("(flatten '(1 (2 3)))") == "(1 2 3)"
        @test ev("(flatten [1 {:a 2}])") == "(1 {:a 2})"
        @test ev("(flatten [\"ab\" [1]])") == "(\"ab\" 1)"
        @test ev("(interleave [1 2 3] [:a :b])") == "(1 :a 2 :b)"
        @test ev("(interleave [] [1])") == "()"
        @test ev("(distinct [1 2 1 3 2])") == "(1 2 3)"
        @test ev("(distinct [])") == "()"
        @test ev("(distinct nil)") == "()"
        @test ev("(distinct [[1] [1]])") == "([1])"
        @test ev("(distinct [1 1.0])") == "(1 1.0)"
        @test ev("(count (distinct (range 500)))") == "500"
        @test ev("(count (flatten (repeat 1000 [1 [2]])))") == "2000"
    end

    @testset "sort-by/group-by/frequencies" begin
        @test ev("(sort-by - [1 3 2])") == "(3 2 1)"
        @test ev("(sort-by count [[1 2] [1] []])") == "([] [1] [1 2])"
        @test ev("(sort-by first > [[1] [3] [2]])") == "([3] [2] [1])"
        @test ev("(sort-by identity [])") == "()"
        @test ev("(group-by even? [1 2 3 4])") == "{false [1 3], true [2 4]}"
        @test ev("(group-by count [])") == "{}"
        @test ev("(group-by identity \"aba\")") == "{\\a [\\a \\a], \\b [\\b]}"
        @test ev("(frequencies [1 1 2])") == "{1 2, 2 1}"
        @test ev("(frequencies [])") == "{}"
        @test ev("(frequencies nil)") == "{}"
        @test ev("(frequencies \"aab\")") == "{\\a 2, \\b 1}"
    end

    @testset "mapas" begin
        @test ev("(zipmap [:a :b] [1 2])") == "{:a 1, :b 2}"
        @test ev("(zipmap [:a :b] [1])") == "{:a 1}"
        @test ev("(zipmap [] [1])") == "{}"
        @test ev("(zipmap [:a :a] [1 2])") == "{:a 2}"
        @test ev("(select-keys {:a 1 :b 2} [:a :z])") == "{:a 1}"
        @test ev("(select-keys {} [:a])") == "{}"
        @test ev("(select-keys nil [:a])") == "{}"
        @test ev("(merge)") == "nil"
        @test ev("(merge nil nil)") == "nil"
        @test ev("(merge {:a 1} nil {:b 2})") == "{:a 1, :b 2}"
        @test ev("(merge {:a 1} {:a 2})") == "{:a 2}"
        @test ev("(merge nil {:a 1})") == "{:a 1}"
        @test ev("(get-in {:a {:b 1}} [:a :b])") == "1"
        @test ev("(get-in {:a {:b 1}} [:a :c])") == "nil"
        @test ev("(get-in {:a {:b 1}} [:a :c] :d)") == ":d"
        @test ev("(get-in {:a nil} [:a :b] :d)") == ":d"
        @test ev("(get-in {:a {:b nil}} [:a :b] :d)") == "nil"
        @test ev("(get-in {:a 1} [])") == "{:a 1}"
        @test ev("(get-in [[1 2] [3 4]] [1 0])") == "3"
        @test ev("(get-in {:a [1 {:b 2}]} [:a 1 :b])") == "2"
        @test ev("(get-in nil [:a])") == "nil"
        @test ev("(assoc-in {} [:a :b] 1)") == "{:a {:b 1}}"
        @test ev("(assoc-in {:a {:c 2}} [:a :b] 1)") == "{:a {:c 2, :b 1}}"
        @test ev("(assoc-in [1 2] [0] 9)") == "[9 2]"
        @test ev("(assoc-in nil [:a] 1)") == "{:a 1}"
        @test_throws ArgumentError eval_string("(assoc-in {:a 1} [:a :b] 2)")
        @test ev("(update {:a 1} :a inc)") == "{:a 2}"
        @test ev("(update {:a 1} :a + 5 6)") == "{:a 12}"
        @test ev("(update {:a 1} :b (fn [x] (if x 1 0)))") == "{:a 1, :b 0}"
        @test ev("(update-in {:a {:b 1}} [:a :b] inc)") == "{:a {:b 2}}"
        @test ev("(update-in {} [:a :b] (fn [x] (if x x 0)))") == "{:a {:b 0}}"
        @test ev("(update-in {:a [1 2]} [:a 0] + 10)") == "{:a [11 2]}"
    end

    @testset "utilidades" begin
        @test ev("(not= 1 2)") == "true"
        @test ev("(not= 1 1)") == "false"
        @test ev("(not= 1)") == "false"
        @test ev("(boolean nil)") == "false"
        @test ev("(boolean 0)") == "true"
        @test ev("(boolean \"\")") == "true"
        @test ev("((constantly 5) 1 2 3)") == "5"
        @test ev("((constantly 5))") == "5"
        @test ev("((complement even?) 1)") == "true"
        @test ev("((complement +))") == "false"
        @test ev("(ffirst [[1 2]])") == "1"
        @test ev("(ffirst nil)") == "nil"
        @test ev("(fnext [1 2])") == "2"
        @test ev("(nnext [1 2 3])") == "(3)"
        @test ev("(nfirst [[1 2]])") == "(2)"
        @test ev("(max 1)") == "1"
        @test ev("(max 1 3 2)") == "3"
        @test ev("(max 1 2.5)") == "2.5"
        @test ev("(min 3 1 2)") == "1"
        @test ev("(min 5 4 3.5)") == "3.5"
        @test ev("(abs -3)") == "3"
        @test ev("(abs -2.5)") == "2.5"
        @test ev("((comp) 7)") == "7"
        @test ev("((comp inc) 1)") == "2"
        @test ev("((comp inc inc inc) 1)") == "4"
        @test ev("((comp str +) 1 2)") == "\"3\""
        @test ev("((comp first rest) [1 2 3])") == "2"
        @test ev("((partial +) 1 2)") == "3"
        @test ev("((partial + 1) 2)") == "3"
        @test ev("((partial + 1 2 3) 4 5)") == "15"
        @test ev("((partial str 1 2 3 4) 5)") == "\"12345\""
    end

    @testset "natives novos: apply/list*/concat/reverse/sort/subvec" begin
        @test ev("(apply + 1 2 [3 4])") == "10"
        @test ev("(apply + [])") == "0"
        @test ev("(apply + nil)") == "0"
        @test ev("(list* 1 [2])") == "(1 2)"
        @test ev("(list* [1])") == "(1)"
        @test ev("(list* 1 2 nil)") == "(1 2)"
        @test ev("(concat)") == "()"
        @test ev("(concat nil)") == "()"
        @test ev("(reverse nil)") == "()"
        @test ev("(sort [3 1 2])") == "(1 2 3)"
        @test ev("(sort > [1 3 2])") == "(3 2 1)"
        @test ev("(subvec [1 2 3] 1)") == "[2 3]"
        @test ev("(subvec [1 2 3] 1 2)") == "[2]"
        @test ev("(reduce + [])") == "0"
        @test ev("(reduce + 5 [])") == "5"
        @test ev("(range 5 0 -2)") == "(5 3 1)"
        @test ev("(reduce + (range 100001))") == "5000050000"
    end

    @testset "limitações documentadas" begin
        @test_throws AnalyzerError eval_string("(defn fd [{:keys [a]}] a)")
        @test_throws AnalyzerError eval_string("(if-let [[a b] [1 2]] a 0)")
        # seqs eager: map sobre elemento que lança falha mesmo com take 1
        @test_throws DivideError eval_string("(take 1 (map (fn [x] (/ 1 x)) [1 0]))")
    end
end

# Divergências do Clojure (falham hoje).
@testset "core.cljl divergências do Clojure" begin
    reset_namespaces!()
    ev(s) = Clojul.print_str(eval_string(s))

    # keyword/set como função nas posições de threading e de função de ordem superior
    @test ev("(-> {:a 1} :a)") == "1"
    @test ev("(map :a [{:a 1} {:a 2}])") == "(1 2)"
    @test ev("(sort-by :a [{:a 2} {:a 1}])") == "({:a 1} {:a 2})"
    @test ev("(some #{1} [3 1])") == "1"

    # macroexpand deve repetir até a forma não ser mais macro (aqui para em (user/-> ...))
    @test ev("(macroexpand '(-> x (f 1) g))") == "(g (f x 1))"
    @test ev("(macroexpand '(->> x (f 1) g))") == "(g (f 1 x))"

    # defn de um nome que é macro do core deve substituir a macro
    @test ev("(ns baz) (defn when [x] x) (when 3)") == "3"
end
