# clojure.core em Clojure (src/core.cljl), compilado no boot de cada namespace.
using Test
using Clojul

@testset "core.cljl" begin
    reset_namespaces!()
    ev(s) = Clojul.print_str(eval_string(s))

    @testset "defn" begin
        @test ev("(defn f [x] (* x 2)) (f 4)") == "8"
        @test ev("(defn g \"doc\" [x] (inc x)) (g 1)") == "2"
        @test ev("(defn h ([] 0) ([x] x) ([x & r] (+ x (apply + r)))) [(h) (h 1) (h 1 2 3)]") == "[0 1 6]"
        @test ev("(defn fact [n] (if (< n 2) 1 (* n (fact (dec n))))) (fact 5)") == "120"
        @test ev("(defn- p [] :p) (p)") == ":p"
    end

    @testset "macros" begin
        @test ev("(when true 1 2)") == "2"
        @test ev("(when false 1)") == "nil"
        @test ev("(when-not false 1)") == "1"
        @test ev("(if-not true 1 2)") == "2"
        @test ev("(cond false 1 nil 2 :else 3)") == "3"
        @test ev("(cond false 1)") == "nil"
        @test ev("(-> 5 inc (* 2) (- 1))") == "11"
        @test ev("(->> [1 2 3] (map inc) (reduce +))") == "9"
        @test ev("(and)") == "true"
        @test ev("(and 1 2 3)") == "3"
        @test ev("(and 1 nil 3)") == "nil"
        @test ev("(or)") == "nil"
        @test ev("(or nil false 7)") == "7"
        @test ev("(or false nil)") == "nil"
        @test ev("(let [or# 1] (or nil 2))") == "2"   # sem captura
        @test ev("(if-let [x 5] (inc x) 0)") == "6"
        @test ev("(if-let [x nil] 1 0)") == "0"
        @test ev("(when-let [x 2] (* x x))") == "4"
        @test ev("(defn cnt [n] (loop [i 0] (if (< i n) (recur (inc i)) i))) (cnt 1000)") == "1000"
        @test ev("(dotimes [i 3] i)") == "nil"
    end

    @testset "sequências" begin
        @test ev("(map inc [1 2 3])") == "(2 3 4)"
        @test ev("(filter even? (range 10))") == "(0 2 4 6 8)"
        @test ev("(reduce + (range 5))") == "10"
        @test ev("(reduce + 100 [1 2])") == "103"
        @test ev("(range 3)") == "(0 1 2)"
        @test ev("(take 2 [1 2 3])") == "(1 2)"
        @test ev("(take 5 [1 2])") == "(1 2)"
        @test ev("(take 0 [1 2])") == "()"
        @test ev("(drop 2 [1 2 3])") == "(3)"
        @test ev("(drop 9 [1 2 3])") == "()"
        @test ev("(take-while even? [2 4 5 6])") == "(2 4)"
        @test ev("(drop-while even? [2 4 5 6])") == "(5 6)"
        @test ev("(remove even? [1 2 3 4])") == "(1 3)"
        @test ev("(mapv inc [1 2])") == "[2 3]"
        @test ev("(concat [1 2] [3] nil '(4))") == "(1 2 3 4)"
        @test ev("(mapcat (fn [x] [x x]) [1 2])") == "(1 1 2 2)"
        @test ev("(reverse [1 2 3])") == "(3 2 1)"
        @test ev("(some even? [1 3 4])") == "true"
        @test ev("(some even? [1 3])") == "nil"
        @test ev("(every? even? [2 4])") == "true"
        @test ev("(every? even? [2 3])") == "false"
        @test ev("(repeat 3 :a)") == "(:a :a :a)"
        @test ev("(flatten [1 [2 [3]] 4])") == "(1 2 3 4)"
        @test ev("(distinct [1 2 1 3 2])") == "(1 2 3)"
        @test ev("(sort [3 1 2])") == "(1 2 3)"
        @test ev("(sort > [3 1 2])") == "(3 2 1)"
        @test ev("(sort-by count [[1 2] [1] []])") == "([] [1] [1 2])"
        @test ev("(partition 2 [1 2 3 4 5])") == "((1 2) (3 4))"
        @test ev("(interleave [1 2] [:a :b])") == "(1 :a 2 :b)"
        @test ev("(butlast [1 2 3])") == "(1 2)"
        @test ev("(frequencies [:a :b :a])") == "{:a 2, :b 1}"
        @test ev("(group-by even? [1 2 3])") == "{false [1 3], true [2]}"
    end

    @testset "funções e mapas" begin
        @test ev("((comp inc inc) 1)") == "3"
        @test ev("((partial + 1 2) 3)") == "6"
        @test ev("((complement even?) 1)") == "true"
        @test ev("((constantly 9) 1 2)") == "9"
        @test ev("(max 1 5 3)") == "5"
        @test ev("(min 4 2 8)") == "2"
        @test ev("(not= 1 2)") == "true"
        @test ev("(zipmap [:a :b] [1 2])") == "{:a 1, :b 2}"
        @test ev("(merge {:a 1} {:b 2} {:a 3})") == "{:a 3, :b 2}"
        @test ev("(select-keys {:a 1 :b 2} [:a])") == "{:a 1}"
        @test ev("(get-in {:a {:b 1}} [:a :b])") == "1"
        @test ev("(get-in {:a 1} [:x :y] :d)") == ":d"
        @test ev("(assoc-in {} [:a :b] 1)") == "{:a {:b 1}}"
        @test ev("(update {:a 1} :a inc)") == "{:a 2}"
        @test ev("(update-in {:a {:b 1}} [:a :b] + 10)") == "{:a {:b 11}}"
        @test ev("(doto [1] (conj 2) (count))") == "[1]"
    end

    @testset "boot" begin
        # cada namespace novo recebe o core
        in_ns("other")
        @test ev("(->> [1 2] (map inc))") == "(2 3)"
        @test ev("(defn k [] 1) (k)") == "1"
        in_ns("user")
    end
end
