# LiaDemo

Julia package with code in `.lisp`, loaded by `@include_lisp`.

    julia --project -e 'using Pkg; Pkg.develop(path="../.."); Pkg.instantiate()'
    julia --project -e 'using LiaDemo; println(fib(10), " ", soma_quadrados([1,2,3]))'
