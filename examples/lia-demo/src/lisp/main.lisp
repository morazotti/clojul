(load "util")

(defun fib (n)
  (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))

(defun soma-quadrados (v)
  (reduce + (mapv quadrado v)))
