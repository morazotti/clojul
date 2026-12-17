module LiaDemo

using Lia

# Compiled at package precompilation; changing a .lisp invalidates the cache.
@include_lisp "lisp/main.lisp"

export fib, soma_quadrados

end
