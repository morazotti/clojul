# with-open-file, read-file, write-file, read-lines, read-line, write-line.
using Test
using Lia

@testset "files" begin
    ev(s, env=new_env()) = eval_string(s, env)
    mktempdir() do d
        p = joinpath(d, "a.txt")
        q(s) = replace(s, "PATH" => repr(p))
        @testset "write and read back" begin
            ev(q("(with-open-file (s PATH :direction :output) (write-line \"um\" s) (format s \"~a~%\" 2))"))
            @test read(p, String) == "um\n2\n"
            @test ev(q("(read-file PATH)")) == "um\n2\n"
            @test ev(q("(read-lines PATH)")) == ["um", "2"]
            @test ev(q("(read-lines PATH)")) isa Vector{String}
            @test ev(q("(with-open-file (s PATH) (vector (read-line s) (read-line s) (read-line s)))")) == ["um", "2", nothing]
            @test ev(q("(with-open-file (s PATH :direction :input) 42)")) == 42
        end
        @testset "if-exists" begin
            ev(q("(write-file PATH \"x\")"))
            ev(q("(with-open-file (s PATH :direction :output :if-exists :append) (write-line \"y\" s))"))
            @test read(p, String) == "xy\n"
            ev(q("(with-open-file (s PATH :direction :append) (write-line \"z\" s))"))
            @test read(p, String) == "xy\nz\n"
            ev(q("(with-open-file (s PATH :direction :output :if-exists :supersede) (write-line \"n\" s))"))
            @test read(p, String) == "n\n"
            @test_throws ArgumentError ev(q("(with-open-file (s PATH :direction :output :if-exists :error) 1)"))
            @test ev(q("(with-open-file (s PATH :direction :output :if-exists nil) 1)")) === nothing
            @test read(p, String) == "n\n"
        end
        @testset "errors" begin
            nope = joinpath(d, "nope.txt")
            err = try ev("(with-open-file (s $(repr(nope))) 1)"); nothing catch e; e end
            @test err isa SystemError
            @test occursin(nope, sprint(showerror, err))
            @test_throws SystemError ev("(read-file $(repr(nope)))")
            @test ev("(with-open-file (s $(repr(nope)) :if-does-not-exist nil) 1)") === nothing
            @test_throws Lia.CompileError ev(q("(with-open-file (s PATH :foo) 1)"))
            @test_throws ArgumentError ev(q("(with-open-file (s PATH :bar 1) 1)"))
        end
        @testset "relative paths use the process cwd" begin
            cd(d) do
                ev("(write-file \"rel.txt\" \"r\")")
                @test read(joinpath(d, "rel.txt"), String) == "r"
                @test ev("(read-lines \"rel.txt\")") == ["r"]
            end
        end
        @testset "closes on error" begin
            env = new_env()
            ev(q("(defvar *h* nil)"), env)
            @test_throws ErrorException ev(q("(with-open-file (s PATH :direction :output) (setq *h* s) (error \"boom\"))"), env)
            @test !isopen(ev("*h*", env))
        end
        @testset "return-from leaves with-open-file" begin
            env = new_env()
            ev(q("(write-file PATH \"l1\\nl2\\n\")"), env)
            ev(q("(defvar *h* nil)"), env)
            ev(q("(defun fl () (with-open-file (s PATH) (setq *h* s) (return-from fl (read-line s))) 'no)"), env)
            @test ev("(fl)", env) == "l1"
            @test !isopen(ev("*h*", env))
            ev(q("(defun fl2 () (block b (with-open-file (s PATH) (setq *h* s) (return-from b (read-line s))) 'no))"), env)
            @test ev("(fl2)", env) == "l1"
            @test !isopen(ev("*h*", env))
            ev(q("(defun fl3 () (block b (with-open-file (s PATH) (return-from b (read-line s)))))"), env)
            @test ev("(fl3)", env) == "l1"
            @test ev(q("(dolist (x '(1 2)) (with-open-file (s PATH) (return x)))"), env) == 1
        end
    end
end
