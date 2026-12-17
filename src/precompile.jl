# Workload de PrecompileTools: roda o reader, o compilador, eval_form, o
# core e o laço do REPL uma vez na pré-compilação do pacote, para que o
# primeiro uso (TTFX) não pague a inferência/codegen deles.
using PrecompileTools: @setup_workload, @compile_workload

# Durante a pré-compilação só se pode avaliar em módulos do próprio pacote
# (um Module() novo é fechado); o workload usa este, que fica vazio de uso.
module Warmup end

@setup_workload begin
    programa = """
    (defvar *n* 3)
    (defun f (x) "dobra" (let ((y (* x 2))) (cond ((> y 3) y) (t 0))))
    (defmacro unless2 (c &rest body) `(if ,c nil (progn ,@body)))
    (defstruct ponto x y)
    (defmethod area ((p ponto)) (* (ponto-x p) (ponto-y p)))
    (let ((v (mapcar #'f '(1 2 3))) (m (make-hash-table)))
      (setf (gethash :a m) (reduce #'+ v))
      (list v (gethash :a m) (unless2 nil (area (make-ponto :x 2 :y 3)))))
    (mapcar (lambda (a b) (+ a b)) #(1 2 3) #(4 5 6))
    (sort (remove-if-not #'evenp (list 5 4 3 2 1)) #'<)
    (format nil "~a ~s" "oi" 'sym)
    (list (+ 1.5 2 #c(1 2) #x10) #\\a)
    (aref (make-array 3) 1)
    """
    entrada = "(defun g (x) (* x 2))\n(mapcar (function g) (list 1 2 3))\n(+ 1\n 2)\n(car nil\n"
    @compile_workload begin
        env = new_env(Warmup)
        for f in read_all(programa)
            try
                print_str(eval_form(f, env))
            catch e
                get(ENV, "LIA_PRECOMPILE_DEBUG", "") == "1" && @warn "workload" f e
            end
        end
        eval_string("(+ 1 2)", env)
        repl(IOBuffer(entrada), IOBuffer(); prompt=true, env=new_env(Warmup))
    end
end
