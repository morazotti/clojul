using Lia

@testset "user setf" begin
    ev(src) = Lia.eval_string(src)
    @testset "defsetf" begin
        @test ev("""(progn (defstruct (box (:mutable t)) (v 0))
                      (defvar *b* (make-box))
                      (defun box-val (b) (box-v b))
                      (defun set-box-val (b n) (setf (box-v b) (* n 2)))
                      (defsetf box-val set-box-val)
                      (list (setf (box-val *b*) 5) (box-val *b*)))""") == ev("(list 5 10)")
        @test_throws Lia.CompileError ev("(defsetf foo (a) (v) 1)")
    end
    @testset "defun (setf acc)" begin
        @test ev("""(progn (defvar *h* (make-hash-table))
                      (defun reg (k) (gethash k *h*))
                      (defun (setf reg) (v k) (setf (gethash k *h*) (list v)))
                      (setf (reg :a) 3)
                      (reg :a))""") == ev("(list 3)")
        @test ev("(progn (defun (setf twice) (v) v) (setf (twice) 4))") == 4
    end
    @testset "defstruct slot" begin
        @test ev("(progn (defstruct (pt (:mutable t)) (x 0)) (let ((p (make-pt))) (setf (pt-x p) 7) (pt-x p)))") == 7
    end
    @testset "incf/decf" begin
        @test ev("(let ((x 1)) (incf x) (incf x 5) (decf x 2) x)") == 5
        @test ev("(let ((v (vector 1 2))) (incf (aref v 2) 10) (aref v 2))") == 12
    end
    @testset "define-setf-expander" begin
        err = try ev("(define-setf-expander foo (x) x)"); nothing catch e e end
        @test err isa Lia.CompileError && occursin("defsetf", err.msg)
    end
end
