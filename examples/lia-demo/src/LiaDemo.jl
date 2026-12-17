module LiaDemo

using Lia

# Compilado na precompilação do pacote; mudar um .lisp invalida o cache.
@include_lisp "lisp/main.lisp"

export fib, soma_quadrados

end
