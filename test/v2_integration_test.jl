# v2 integration: features that the per-feature tests cover only on their own, together.
using Test
using Lia

@testset "v2 integration" begin
    ev(src, env=Lia.new_env()) = Lia.eval_string(src, env)
    stacks_empty() = all(k -> !haskey(task_local_storage(), k) || isempty(task_local_storage(k)), (:lia_handlers, :lia_restarts))

    @testset "with-open-file + handler-case + unwind-protect" begin
        mktempdir() do d
            p = joinpath(d, "a.txt")
            q(s) = replace(s, "PATH" => repr(p))
            env = Lia.new_env()
            # the error leaves with-open-file: the file is closed (flushed) and the handler runs
            @test ev(q("""(handler-case
                            (with-open-file (s PATH :direction :output)
                              (write-line "antes" s)
                              (error "boom"))
                            (error (c) 'caught))"""), env) === :caught
            @test read(p, String) == "antes\n"
            # unwind-protect cleanup runs inside with-open-file, in order, before the handler
            ev("(defvar *log* (vector 'start))", env)
            r = ev(q("""(handler-case
                          (with-open-file (s PATH :direction :output)
                            (unwind-protect
                              (progn (write-line "x" s) (error "boom"))
                              (push! *log* 'inner)))
                          (error () (push! *log* 'handler)))"""), env)
            @test ev("*log*", env) == [:start, :inner, :handler]
            # an outer unwind-protect also sees the file closed
            @test ev(q("""(let ((n nil))
                            (handler-case
                              (unwind-protect
                                (with-open-file (s PATH :direction :output) (write-line "abc" s) (error "e"))
                                (setq n (length (read-file PATH))))
                              (error () nil))
                            n)"""), env) == 4
            # return-from through with-open-file (BUG lead-margaret-0md; @test_broken until fixed)
            write(p, "abc\n")
            ev(q("(defun firstline () (with-open-file (s PATH) (return-from firstline (read-line s))) 'no)"), env)
            @test_broken ev("(firstline)", env) == "abc"
            compiles = try
                ev(q("(defun firstline2 () (block b (with-open-file (s PATH) (return-from b (read-line s))) 'no))"), env); true
            catch
                false
            end
            @test_broken compiles
            # the same exits through handler-case and unwind-protect work
            ev("(defun hc () (handler-case (return-from hc 1) (error () 2)) 'no)", env)
            @test ev("(hc)", env) == 1
            ev("(defun up () (unwind-protect (return-from up 1) 2) 'no)", env)
            @test ev("(up)", env) == 1
            # the file is readable/writable again (no leaked handle blocking it on any OS)
            @test ev(q("(progn (write-file PATH \"z\") (read-file PATH))"), env) == "z"
            @test stacks_empty()
        end
    end

    @testset "loop inside block with return-from" begin
        env = Lia.new_env()
        ev("(defun find-first (pred v) (block found (loop for x in v do (when (pred x) (return-from found x))) nil))", env)
        @test ev("(find-first #'evenp (vector 1 3 4 5))", env) == 4
        @test ev("(find-first #'evenp (vector 1 3 5))", env) === nothing
        @test ev("(block outer (loop for i from 1 to 3 do (loop for j from 1 to 3 do (when (= (* i j) 6) (return-from outer (list i j))))) 'none)", env) == Expr(:list, 2, 3)
        # loop's own return leaves only the loop; the block continues
        @test ev("(block b (loop for i from 1 to 5 do (when (= i 3) (return i))) 'after)", env) === :after
        @test ev("(+ 1 (block b (loop for i from 1 do (when (> i 4) (return-from b i)))))", env) == 6
        # collect results are still returned when the block does not exit early
        @test ev("(block b (loop for i from 1 to 3 collect i))", env) == [1, 2, 3]
    end

    @testset "multiple-value-bind over values in a loop" begin
        env = Lia.new_env()
        ev("(defun quorem (n) (divrem n 3))", env)
        @test ev("(loop for n from 1 to 4 collect (multiple-value-bind (q r) (quorem n) (+ (* 10 q) r)))", env) == [1, 2, 10, 11]
        @test ev("(let ((acc 0)) (dolist (n (vector 3 7)) (multiple-value-bind (q r) (quorem n) (setq acc (+ acc q r)))) acc)", env) == 4
        @test ev("(block b (loop for n from 1 to 9 do (multiple-value-bind (q r) (quorem n) (when (and (= q 2) (= r 1)) (return-from b n)))))", env) == 7
        @test ev("(loop for n from 1 to 3 collect (multiple-value-list (quorem n)))", env) == [[0, 1], [0, 2], [1, 0]]
        @test ev("(loop for n from 1 to 3 sum (nth-value 1 (quorem n)))", env) == 3
    end

    @testset "special let with Tasks and restarts" begin
        env = Lia.new_env()
        Core.eval(env.mod, :(spawn_f(f) = fetch(Threads.@spawn f())))
        ev("(declaim (special *x*)) (defvar *x* 1) (defun f () *x*)", env)
        @test ev("(let ((*x* 7)) (spawn-f #'f))", env) == 7
        @test ev("(spawn-f #'f)", env) == 1
        # restart invoked from a handler: the let binding is restored on unwinding
        @test ev("""(list (restart-case
                             (let ((*x* 9))
                               (handler-bind ((error (lambda (c) (invoke-restart 'r (f)))))
                                 (error "e")))
                             (r (v) v))
                           (f))""", env) == Expr(:list, 9, 1)
        # handler-case unwinds out of a special let
        @test ev("(list (handler-case (let ((*x* 5)) (error \"e\")) (error () (f))) (f))", env) == Expr(:list, 1, 1)
        # a task spawned in the handler sees the binding of its spawner
        @test ev("(let ((*x* 3)) (handler-case (error \"e\") (error () (spawn-f #'f))))", env) == 3
        # unwind-protect cleanup sees the dynamic binding of the protected form's scope
        @test ev("(let ((*x* 2) (seen nil)) (handler-case (unwind-protect (let ((*x* 8)) (error \"e\")) (setq seen (f))) (error () nil)) seen)", env) == 2
        @test stacks_empty()
    end

    @testset "restarts with special variables (ScopedValue)" begin
        env = Lia.new_env()
        ev("(declaim (special *depth*)) (defvar *depth* 0)", env)
        ev("(defun deep (n) (let ((*depth* n)) (if (< n 3) (deep (+ n 1)) (restart-case (error \"bottom\") (give (v) (+ v *depth*))))))", env)
        @test ev("(handler-bind ((error (lambda (c) (invoke-restart 'give 100)))) (deep 0))", env) == 103
        @test ev("*depth*", env) == 0
        @test stacks_empty()
    end

    @testset "#+ and #. inside loaded files" begin
        mktempdir() do tmp
            write(joinpath(tmp, "feat.lisp"), """
                (defun plat () #+linux 'linux #-linux 'other)
                (defun jl () #+(and julia lia) 1 #+nope 2)
                (defvar k #.(+ 20 22))
                """)
            env = Lia.new_env()
            # #. in a loaded file follows *read-eval*, not the REPL's interactive default
            @test_throws Exception Lia.with_interactive_read_eval(() -> ev("(load $(repr(joinpath(tmp, "feat"))))", Lia.new_env()))
            old = Lia.READ_EVAL[]; Lia.READ_EVAL[] = true
            try ev("(load $(repr(joinpath(tmp, "feat"))))", env) finally Lia.READ_EVAL[] = old end
            @test ev("(jl)", env) == 1
            @test ev("(plat)", env) == (Sys.islinux() ? :linux : :other)
            @test ev("k", env) == 42
        end
    end

    @testset "lia--add in an isolated environment" begin
        mktempdir() do tmp
            tmp = realpath(tmp)
            root = dirname(@__DIR__)
            lia = joinpath(root, "bin", "lia")
            hashes() = [hash(read(joinpath(root, f))) for f in ("Project.toml", "Manifest.toml") if isfile(joinpath(root, f))]
            before = hashes()
            pkg = joinpath(tmp, "Bar"); mkpath(joinpath(pkg, "src"))
            uuid = "22222222-3333-4444-5555-666666666666"
            write(joinpath(pkg, "Project.toml"), "name = \"Bar\"\nuuid = \"$uuid\"\nversion = \"0.1.0\"\n")
            write(joinpath(pkg, "src", "Bar.jl"), "module Bar\nanswer() = 42\nend\n")
            git(args...) = run(pipeline(`git -C $pkg -c user.name=t -c user.email=t@t $args`; stdout=devnull))
            git("init", "-q"); git("add", "-A"); git("commit", "-qm", "init")
            proj = joinpath(tmp, "proj"); mkpath(proj)
            depot = joinpath(tmp, "depot"); mkpath(depot)
            run_lia(code) = withenv("JULIA_DEPOT_PATH" => join([depot; DEPOT_PATH], Sys.iswindows() ? ";" : ":"), "JULIA_LOAD_PATH" => nothing,
                                    "JULIA_PROJECT" => proj, "JULIA_PKG_OFFLINE" => "true") do
                readchomp(`$lia -e $code`)
            end
            # package added, used, and combined with other v2 forms in the same run
            out = run_lia("(lia--add Bar :path $(repr(pkg))) (using Bar) (block b (loop for i from 1 to 3 do (when (= i 2) (return-from b (+ i (Bar:answer))))))")
            @test last(split(out, '\n')) == "44"
            @test hashes() == before   # Lia's own environment untouched
            @test isfile(joinpath(proj, "Project.toml"))
        end
    end
end
