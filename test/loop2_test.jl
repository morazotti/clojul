# loop, phase 2: with/and, destructuring, hash-keys/hash-values, count, maximize, minimize, append,
# always/never/thereis, named, on.
using Test
using Lia

@testset "loop phase 2" begin
    env = Lia.new_env()
    ev(src) = Lia.eval_string(src, env)
    cerr(src) = try; ev(src); nothing; catch e; e isa Lia.CompileError ? e.msg : rethrow(); end

    @testset "with" begin
        @test ev("(loop with a = 2 and b = 3 for i from 1 to 3 collect (* a b i))") == [6, 12, 18]
        @test ev("(loop with (a b) = (vector 1 2) return (+ a b))") == 3
        @test ev("(loop with x for i from 1 to 2 do (setq x i) finally (return x))") == 2
    end

    @testset "across and destructuring" begin
        @test ev("(loop for x across (vector 1 2 3) sum x)") == 6
        @test ev("(loop for (a b) in (vector (vector 1 2) (vector 3 4)) collect (+ a b))") == [3, 7]
        @test ev("(loop for (a (b c)) in (vector (vector 1 (vector 2 3))) collect (vector a b c))") == [[1, 2, 3]]
        @test ev("(loop for (a nil c) in (vector (vector 1 2 3)) collect (+ a c))") == [4]
        @test ev("(loop for (a b) in (vector (vector 1)) collect b)") == [nothing]
        ev("(defvar *h2* (make-hash-table))"); ev("(setf (gethash 1 *h2*) 1)")
        @test ev("(loop for (k v) in *h2* collect v)") == [1]
    end

    @testset "hash tables" begin
        ev("(defvar *h* (make-hash-table))")
        ev("(setf (gethash 1 *h*) 10)")
        @test ev("(loop for k being the hash-keys of *h* collect k)") == [1]
        @test ev("(loop for v being the hash-values of *h* collect v)") == [10]
        @test ev("(loop for k being each hash-key of *h* using (hash-value v) collect (+ k v))") == [11]
        @test ev("(loop for v being the hash-values in *h* using (hash-key k) collect (vector k v))") == [[1, 10]]
        @test ev("(loop for (k v) being the hash-keys of *h* collect (+ k v))") == [11]
        @test ev("(loop for k being the hash-keys of nil collect k)") == []
        @test occursin("hash-keys", cerr("(loop for k being the elements of *h* collect k)"))
        @test occursin("using", cerr("(loop for k being the hash-keys of *h* using (foo v) collect k)"))
    end

    @testset "count maximize minimize append" begin
        @test ev("(loop for x across (vector 1 2 3 4) count (evenp x))") == 2
        @test ev("(loop for x across (vector 1 2 3 4) count (evenp x) into n finally (return (* 10 n)))") == 20
        @test ev("(loop for x across (vector 3 9 2) maximize x)") == 9
        @test ev("(loop for x across (vector 3 9 2) minimize x)") == 2
        @test ev("(loop for x across (vector) maximize x)") === nothing
        @test ev("(loop for x across (vector 3 9 2) maximize x into m minimize x into n finally (return (vector m n)))") == [9, 2]
        @test ev("(loop for x across (vector 1 2) append (vector x x))") == [1, 1, 2, 2]
        @test ev("(loop for x across (vector 1 2) nconc (vector x))") == [1, 2]
        @test ev("(loop for x across (vector 1 2) append (vector x) into r finally (return r))") == [1, 2]
        @test ev("(loop for x across (vector 1 2) collect x append (vector 9))") == [1, 9, 2, 9]
        @test ev("(loop for x across (vector 1 2) count t sum x)") == 5
        @test occursin("mix", cerr("(loop for x across (vector 1 2) maximize x minimize x)"))
    end

    @testset "always never thereis" begin
        @test ev("(loop for x across (vector 2 4) always (evenp x))") == true
        @test ev("(loop for x across (vector 2 3) always (evenp x))") === nothing
        @test ev("(loop for x across (vector 1 3) never (evenp x))") == true
        @test ev("(loop for x across (vector 1 2) never (evenp x))") === nothing
        @test ev("(loop for x across (vector 1 4 6) thereis (and (evenp x) x))") == 4
        @test ev("(loop for x across (vector 1 3) thereis (evenp x))") === nothing
        @test ev("(loop for x across (vector) always nil)") == true
        @test ev("(loop for x across (vector 1 2) always (< x 2) finally (return 99))") === nothing
        @test occursin("always", cerr("(loop for x across (vector 1) collect x always t)"))
    end

    @testset "named" begin
        @test ev("(loop named outer for i from 1 to 3 do (loop for j from 1 to 3 do (when (= (* i j) 4) (return-from outer (vector i j)))))") == [2, 2]
        @test ev("(loop named foo for i from 1 to 5 do (when (= i 4) (return-from foo i)))") == 4
        @test occursin("named", cerr("(loop for i from 1 to 2 named foo collect i)"))
        @test occursin("no block", cerr("(loop named foo for i from 1 to 2 do (return-from bar 1))"))
    end

    @testset "incompatible clauses" begin
        e = cerr("(loop for x on (vector 1 2) collect x)")
        @test e !== nothing && occursin("on", e) && occursin("linked", e)
        @test occursin("destructuring", cerr("(loop for (a b) from 1 to 3 collect a)"))
        @test occursin("destructuring", cerr("(loop for (a b) = 1 collect a)"))
        @test occursin("pattern", cerr("(loop for 5 in (vector 1) collect 1)"))
    end
end
