# namespaces e eval de ponta a ponta: string -> forma -> AST -> Expr -> valor.
#
# Cada namespace é um módulo Julia (sem Base) mais o Env do analyzer, cujos
# globais são as vars definidas. Resolução simples: só nomes não qualificados.

mutable struct Namespace
    name::Sym
    mod::Module
    env::Env
end

const NAMESPACES = Dict{Sym,Namespace}()
const CURRENT_NS = Ref{Namespace}()

# Funções mínimas de runtime visíveis em todo namespace, até o clojure.core existir.
_numfold(op, init) = (xs...) -> isempty(xs) ? init : foldl(op, xs)
_cmpchain(op) = (xs...) -> all(i -> op(xs[i], xs[i+1]), 1:length(xs)-1)

const BUILTINS = Pair{String,Any}[
    "+" => _numfold(+, 0),
    "*" => _numfold(*, 1),
    "-" => (x, xs...) -> isempty(xs) ? -x : foldl(-, xs; init=x),
    "/" => (x, xs...) -> isempty(xs) ? 1 // 1 * inv(x) : foldl(/, xs; init=x),
    "<" => _cmpchain(<), ">" => _cmpchain(>),
    "<=" => _cmpchain(<=), ">=" => _cmpchain(>=),
    "=" => _cmpchain(==),
    "inc" => x -> x + 1, "dec" => x -> x - 1,
    "not" => x -> !truthy(x),
    "gensym" => (p="G__",) -> Sym(string(p, (_gensym_counter[] += 1))),
    "range" => range_, "map" => map_, "filter" => filter_, "reduce" => reduce_,
    "into" => into, "reduced" => reduced, "reduced?" => reduced_p, "count" => count,
    "list" => (xs...) -> list(xs...),
    "vector" => (xs...) -> vector(xs...),
    "str" => (xs...) -> join((x === nothing ? "" : x isa AbstractString ? x : print_str(x) for x in xs)),
    "println" => (xs...) -> (println(join((x isa AbstractString ? x : print_str(x) for x in xs), " ")); nothing),
]

# Valor inicial de *print-length* nos namespaces novos: nil, exceto no REPL.
const DEFAULT_PRINT_LENGTH = Ref{Any}(nothing)

function _install_builtins!(ns::Namespace)
    ns.env.mod[] = ns.mod
    env = ns.env
    for (n, f) in [BUILTINS; collect(CORE);
                   "macroexpand-1" => (f -> macroexpand_1(f, env));
                   "macroexpand" => (f -> macroexpand(f, env))]
        Core.eval(ns.mod, Expr(:global, Expr(:(=), Symbol(n), f)))
        push!(ns.env.globals, Sym(n))
    end
    for (n, v) in ("*print-length*" => DEFAULT_PRINT_LENGTH[], "*print-level*" => nothing)
        Core.eval(ns.mod, Expr(:global, Expr(:(=), Symbol(n), v)))
        push!(ns.env.globals, Sym(n))
    end
    _load_core_cljl!(ns)
end

# core.cljl é lido uma vez; cada namespace novo compila as formas em si mesmo
# (macros de syntax-quote qualificam com o nome do próprio ns).
const CORE_CLJL = joinpath(@__DIR__, "core.cljl")
const CORE_FORMS = Ref{Vector{Any}}()

function _load_core_cljl!(ns::Namespace)
    isassigned(CORE_FORMS) || (CORE_FORMS[] = read_all(read(CORE_CLJL, String)))
    for f in CORE_FORMS[]
        eval_form(f, ns.mod, ns.env)
    end
end

"Namespace de nome `name`, criado (com os builtins) se ainda não existir."
function create_ns(name::Sym)
    Base.get!(NAMESPACES, name) do
        ns = Namespace(name, new_namespace(Symbol(_qname(name.ns, name.name))), Env(; ns=name))
        _install_builtins!(ns)
        ns
    end
end
create_ns(name::AbstractString) = create_ns(Sym(name))

find_ns(name::Sym) = Base.get(NAMESPACES, name, nothing)

"Namespace corrente (`user` por padrão)."
current_ns() = isassigned(CURRENT_NS) ? CURRENT_NS[] : (CURRENT_NS[] = create_ns("user"))

"Troca o namespace corrente, criando-o se preciso."
in_ns(name::Sym) = (CURRENT_NS[] = create_ns(name))
in_ns(name::AbstractString) = in_ns(Sym(name))

"Zera o registro de namespaces (para testes e REPL)."
function reset_namespaces!()
    empty!(NAMESPACES)
    CURRENT_NS[] = create_ns("user")
    nothing
end

# (in-ns 'foo) e (ns foo ...) mudam o namespace corrente; o resto de `ns`
# (:require etc.) é ignorado por enquanto. Devolve (é_ns, valor).
function _ns_form(form)
    form isa PList && length(form) >= 2 || return false, nothing
    h = form.items[1]
    h isa Sym && h.ns === nothing || return false, nothing
    arg = form.items[2]
    arg isa WithMeta && (arg = arg.form)
    if h.name == "in-ns"
        q = arg
        q isa PList && length(q) == 2 && q.items[1] == Sym("quote") && (q = q.items[2])
        q isa Sym || throw(AnalyzerError("in-ns espera um símbolo com quote"))
        return true, in_ns(q).name
    elseif h.name == "ns"
        arg isa Sym || throw(AnalyzerError("ns espera um símbolo como nome"))
        return true, in_ns(arg).name
    end
    false, nothing
end

"""
    eval_form(form, ns::Namespace) -> valor

Avalia uma forma lida no namespace dado, tratando `in-ns` e `ns`.
"""
function eval_form(form, ns::Namespace)
    isns, v = _ns_form(form)
    isns && return v
    eval_form(form, ns.mod, ns.env)
end

"""
    eval_string(s) -> valor

Lê e avalia todas as formas de `s` no namespace corrente (que `in-ns`/`ns`
podem mudar no meio); devolve o valor da última (nil se vazio). Vars criadas
por `def` persistem entre chamadas.
"""
function eval_string(s::AbstractString)
    r = nothing
    for f in read_all(s)
        r = eval_form(f, current_ns())
    end
    r
end

"""
    compile_string(s) -> Vector{Expr}

Compila as formas de `s` para Expr do Julia sem avaliá-las. `def` registra o
nome no ambiente (para formas seguintes resolverem), mas não cria o valor.
"""
function compile_string(s::AbstractString)
    ns = current_ns()
    # literais emitem não-Expr; embrulha em :block para manter Vector{Expr}
    Expr[(e = emit(analyze(f, ns.env)); e isa Expr ? e : Expr(:block, e))
         for f in read_all(s) if !_ns_form_peek(f)]
end

_ns_form_peek(f) = f isa PList && length(f) >= 2 && f.items[1] isa Sym &&
                   f.items[1].name in ("in-ns", "ns")
