using Lia

@testset "user setf edge cases" begin
    ev(src) = Lia.eval_string(src)
    @testset "setf returns the new value, extra args in order" begin
        @test ev("""(progn (defvar *n* 0)
                      (defun (setf cell) (v a b) (incf *n*) (list v a b))
                      (list (setf (cell 1 2) 9) *n*))""") == ev("(list 9 1)")
        @test ev("""(progn (defvar *r* nil)
                      (defun (setf trio) (v a b) (setf *r* (list v a b)))
                      (setf (trio :x :y) :new)
                      *r*)""") == ev("(list :new :x :y)")
    end
    @testset "defsetf updater takes args then new value" begin
        @test ev("""(progn (defvar *r* nil)
                      (defun getter (a b) 0)
                      (defun upd (a b v) (setf *r* (list a b v)))
                      (defsetf getter upd)
                      (setf (getter 1 2) 3)
                      *r*)""") == ev("(list 1 2 3)")
    end
    @testset "setf with several pairs and user place" begin
        @test ev("""(progn (defvar *h* (make-hash-table))
                      (defun (setf slot) (v k) (setf (gethash k *h*) v))
                      (setf (slot :a) 1 (slot :b) 2)
                      (list (gethash :a *h*) (gethash :b *h*)))""") == ev("(list 1 2)")
    end
    @testset "redefinition replaces the writer" begin
        @test ev("""(progn (defvar *r* nil)
                      (defun (setf w) (v) (setf *r* (list :old v)))
                      (defun (setf w) (v) (setf *r* (list :new v)))
                      (setf (w) 1)
                      *r*)""") == ev("(list :new 1)")
    end
    @testset "incf/decf" begin
        @test ev("(let ((x 1)) (incf x))") == 2
        @test ev("(let ((x 1)) (decf x 3))") == -2
        @test ev("(let ((x 1.5)) (incf x 0.5))") == 2.0
        @test ev("""(let ((h (make-hash-table)))
                      (setf (gethash :k h) 1)
                      (incf (gethash :k h) 4)
                      (decf (gethash :k h))
                      (gethash :k h))""") == 4
        @test ev("""(progn (defstruct (ctr (:mutable t)) (n 0))
                      (let ((c (make-ctr))) (incf (ctr-n c) 3) (ctr-n c)))""") == 3
        @test ev("""(progn (defvar *s* 0)
                      (defun (setf store) (v) (setf *s* v))
                      (defun store () *s*)
                      (incf (store) 5)
                      *s*)""") == 5
    end
    @testset "errors" begin
        @test_throws Lia.CompileError ev("(defsetf)")
        @test_throws Lia.CompileError ev("(defsetf a)")
        @test_throws Lia.CompileError ev("(defsetf 1 2)")
        @test_throws Lia.CompileError ev("(defun (setf f) () 1)")
        @test_throws Lia.CompileError ev("(setf (nosuchplace 1) 2)")
        @test_throws Lia.CompileError ev("(progn (defstruct pnt x) (setf (pnt-x (make-pnt :x 1)) 2))")
        @test_throws Lia.CompileError ev("(define-setf-expander)")
    end
end
