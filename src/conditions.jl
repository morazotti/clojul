# Condition system: error, warn, signal, handler-case, handler-bind, restart-case,
# with-simple-restart, invoke-restart, ignore-errors, unwind-protect, assert,
# define-condition. A condition is an exception. `signal`/`error` first walk the stack
# of handler clusters (innermost first) calling the matching handlers at the point of the
# signal, without unwinding; handler-case is a cluster whose handler throws, so a
# try/catch (testing the clause types in order, rethrowing if none matches) does the
# unwinding. invoke-restart throws a RestartInvoke that the restart-case that
# established the restart catches. The two stacks are task-local vectors (not
# ScopedValue: bodies stay in the same Julia body, so return-from still works through them).
#
# Condition types are named by CL symbols (snake_case here). Julia exceptions are
# mapped to those names (DivideError -> division-by-zero -> arithmetic-error -> error ...);
# conditions of define-condition are structs <: Exception made by the defstruct
# path, with their parents recorded in COND_PARENTS (Julia structs have no
# concrete inheritance, so the test walks this table instead of subtyping).

# Parent names of each builtin condition type.
const BUILTIN_PARENTS = Dict{Symbol,Vector{Symbol}}(
    :serious_condition => [:condition], :error => [:serious_condition],
    :warning => [:condition], :simple_condition => [:condition],
    :simple_error => [:simple_condition, :error], :simple_warning => [:simple_condition, :warning],
    :storage_condition => [:serious_condition],
    :type_error => [:error], :program_error => [:error], :control_error => [:error],
    :arithmetic_error => [:error], :division_by_zero => [:arithmetic_error],
    :floating_point_overflow => [:arithmetic_error],
    :cell_error => [:error], :unbound_variable => [:cell_error], :undefined_function => [:cell_error],
    :index_error => [:error], :file_error => [:error], :stream_error => [:error],
    :end_of_file => [:stream_error])

# define-condition: Lisp name -> parents; Julia type name -> Lisp name.
const COND_PARENTS = Dict{Symbol,Vector{Symbol}}()
const COND_TYPE_NAME = Dict{Symbol,Symbol}()

"Condition built by `(error 'name ...)` / `(warn 'name ...)` for a builtin type with no Julia exception."
struct BuiltinCondition <: Exception
    kind::Symbol
    msg::String
    datum::Any
end
Base.showerror(io::IO, e::BuiltinCondition) = print(io, e.msg)

"Warning built by `warn` with a string; handler-case clauses `warning`/`simple-warning` match it."
struct LiaWarning <: Exception
    msg::String
end
Base.showerror(io::IO, e::LiaWarning) = print(io, e.msg)

# Lisp name of the condition for a Julia exception (the most specific one).
_cl_name(e::BuiltinCondition) = e.kind
_cl_name(::LiaWarning) = :simple_warning
_cl_name(::ErrorException) = :simple_error
_cl_name(::Union{TypeError,MethodError}) = :type_error
_cl_name(::DivideError) = :division_by_zero
_cl_name(::Union{OverflowError,DomainError,InexactError}) = :arithmetic_error
_cl_name(::BoundsError) = :index_error
_cl_name(::Union{KeyError}) = :cell_error
_cl_name(::Union{UndefVarError,UndefinedSymbolError}) = :unbound_variable
_cl_name(::CompileError) = :program_error
_cl_name(::Union{StackOverflowError,OutOfMemoryError}) = :storage_condition
_cl_name(::Union{SystemError,Base.IOError}) = :file_error
_cl_name(::EOFError) = :end_of_file
_cl_name(e) = get(COND_TYPE_NAME, nameof(typeof(e)), :error)

function _add_ancestors!(acc::Set{Symbol}, n::Symbol)
    n in acc && return acc
    push!(acc, n)
    for p in get(COND_PARENTS, n, get(BUILTIN_PARENTS, n, Symbol[]))
        _add_ancestors!(acc, p)
    end
    acc
end

"Is the exception `e` of the condition type `name` (snake_case symbol)? `t` matches everything."
function condition_is(e, name::Symbol)
    (e isa InterruptException || e isa RestartInvoke) && return false
    name === :t && return true
    name in _add_ancestors!(Set{Symbol}(), _cl_name(e))
end

# ---- handler and restart stacks -------------------------------------------------

struct Handler
    test::Any    # condition -> Bool
    fn::Any      # condition -> any; returning means "decline"
end

struct Restart
    name::Symbol
    frame::Any   # identity of the restart-case that established it
    index::Int   # clause number in that restart-case
    report::Any  # string, function of a stream, or nothing
    test::Any    # condition -> Bool, or nothing
end
Base.show(io::IO, r::Restart) = print(io, "#<restart ", replace(String(r.name), "_" => "-"), ">")

"Thrown by invoke-restart; the restart-case that owns `restart` catches it and runs the clause."
struct RestartInvoke <: Exception
    restart::Restart
    args::Vector{Any}
end
Base.showerror(io::IO, e::RestartInvoke) = print(io, "restart ", e.restart, " invoked outside its restart-case")

_stack(key::Symbol, ::Type{T}) where T = get!(() -> T[], task_local_storage(), key)::Vector{T}
_hstack() = _stack(:lia_handlers, Vector{Handler})
_rstack() = _stack(:lia_restarts, Restart)

# enter/leave a dynamic extent: push `item`, and truncate back on leaving
_enter!(st, item) = (n = length(st); push!(st, item); (st, n))
_leave!(tok) = (resize!(tok[1], tok[2]); nothing)
_enter_handlers!(cluster) = _enter!(_hstack(), cluster)
_enter_restarts!(rs) = (st = _rstack(); n = length(st); append!(st, rs); (st, n))

"Calls the matching handlers, innermost cluster first, each with only the outer ones active."
function _signal(c)
    st = _hstack()
    for i in length(st):-1:1
        task_local_storage(:lia_handlers, st[1:i-1])
        try
            for h in st[i]
                h.test(c) && h.fn(c)
            end
        finally
            task_local_storage(:lia_handlers, st)
        end
    end
    nothing
end

_rname(x::Symbol) = kebab_to_snake(x)
_rname(x::QuoteNode) = _rname(x.value)
_rname(x) = throw(ArgumentError("restart name expected, got " * print_str(x)))

_applicable(r::Restart, c) = r.test === nothing || c === nothing || truthy(r.test(c))

function _compute_restarts(c=nothing)
    [r for r in reverse(_rstack()) if _applicable(r, c)]
end

function _find_restart(name, c=nothing)
    name isa Restart && return name
    n = _rname(name)
    for r in reverse(_rstack())
        r.name === n && _applicable(r, c) && return r
    end
    nothing
end

_restart_text(r::Restart) =
    r.report isa AbstractString ? r.report : r.report isa Function ? sprint(r.report) :
    replace(String(r.name), "_" => "-")

function _invoke_restart(r, args...)
    rs = _find_restart(r)
    if rs === nothing
        avail = join((replace(String(x.name), "_" => "-") for x in _compute_restarts()), ", ")
        throw(BuiltinCondition(:control_error, "invoke-restart: no restart named " *
            (r isa Union{Symbol,QuoteNode} ? replace(String(_rname(r)), "_" => "-") : print_str(r)) *
            " is active" * (isempty(avail) ? "" : " (available: $avail)"), r))
    end
    throw(RestartInvoke(rs, Any[args...]))
end

# (use-value v), (continue) ...: invoke the restart if active, otherwise return nil
function _std_restart(name::Symbol, args...)
    r = _find_restart(name)
    r === nothing && return nothing
    throw(RestartInvoke(r, Any[args...]))
end
function _abort(args...)
    r = _find_restart(:abort)
    r === nothing && throw(BuiltinCondition(:control_error, "abort: no restart named abort is active", nothing))
    throw(RestartInvoke(r, Any[args...]))
end

# The restarts active when an error went unhandled, for the REPL to list (it prints after unwinding).
const LAST_UNHANDLED = Ref{Any}((nothing, Restart[]))
function _unhandled(c)
    LAST_UNHANDLED[] = (c, _compute_restarts(c))
    nothing
end
function restart_note(e)
    c, rs = LAST_UNHANDLED[]
    (c === e && !isempty(rs)) || return ""
    "\nRestarts available when it was signaled:" *
        join(("\n  $i: ($(replace(String(r.name), "_" => "-"))) $(_restart_text(r))" for (i, r) in enumerate(rs)))
end

# ---- error / warn ---------------------------------------------------------------

_format(ctl, args...) = Prelude.format(nothing, ctl, args...)

function _builtin_condition(kind::Symbol; format_control=nothing, format_arguments=nothing, datum=nothing, kws...)
    msg = format_control === nothing ? "condition of type $(replace(String(kind), "_" => "-"))" :
          _format(format_control, (format_arguments === nothing ? () : Prelude._items(format_arguments))...)
    kind === :simple_error && return ErrorException(msg)
    kind === :division_by_zero && return DivideError()
    BuiltinCondition(kind, msg, datum)
end

"(error \"fmt\" args...) or (error condition): signals the condition (handlers run first), then throws."
_error(x::AbstractString, args...) = _error(ErrorException(_format(x, args...)))
function _error(x::Exception)
    _signal(x)
    _unhandled(x)
    throw(x)
end
_error(x::Exception, args...) = _error(x)
_error(x, args...) = throw(ArgumentError("error: expected a format string or a condition, got " * print_str(x)))

"(warn \"fmt\" args...) or (warn condition): signals the warning under a muffle-warning restart; if no handler muffles it, prints it to stderr; returns nil."
function _warn(x, args...)
    w = x isa AbstractString ? LiaWarning(_format(x, args...)) :
        x isa Exception ? x :
        throw(ArgumentError("warn: expected a format string or a condition, got " * print_str(x)))
    fr = Ref(0)
    r = Restart(:muffle_warning, fr, 1, "Skip warning.", nothing)
    tok = _enter_restarts!([r])
    try
        try
            _signal(w)
        finally
            _leave!(tok)
        end
    catch ev
        ev isa RestartInvoke && ev.restart === r && return nothing
        rethrow()
    end
    println(stderr, "WARNING: ", sprint(showerror, w))
    nothing
end

"(signal condition) or (signal \"fmt\" args...): calls the matching handlers; returns nil if they all decline."
function _signal_cond(x, args...)
    c = x isa Exception ? x :
        x isa AbstractString ? BuiltinCondition(:simple_condition, _format(x, args...), nothing) :
        throw(ArgumentError("signal: expected a format string or a condition, got " * print_str(x)))
    _signal(c)
end

_quoted_name(x) = x isa Expr && x.head === :quote && x.args[1] isa Symbol ? x.args[1] : nothing
_quoted_name(x::QuoteNode) = x.value isa Symbol ? x.value : nothing

# the condition object (or format string) of `(error 'name :slot v ...)`
function _signal_args(who, a, e)
    isempty(a) && throw(CompileError("($who ...): expected a format string, a condition or 'type"))
    name = _quoted_name(a[1])
    name === nothing && return Any[compile_form(x, e) for x in a]
    snake = kebab_to_snake(name)
    if !haskey(COND_PARENTS, snake) && haskey(BUILTIN_PARENTS, snake)
        iseven(length(a) - 1) || throw(CompileError("($who '$name ...): odd number of key arguments"))
        kws = [Expr(:kw, kebab_to_snake(a[i].value), compile_form(a[i+1], e))
               for i in 2:2:length(a) if a[i] isa QuoteNode]
        length(kws) == (length(a) - 1) ÷ 2 || throw(CompileError("($who '$name ...): key expected"))
        return Any[Expr(:call, _R(@__MODULE__, :_builtin_condition), Expr(:parameters, kws...), QuoteNode(snake))]
    end
    Any[compile_form(Expr(:list, Symbol("make-", name), a[2:end]...), e)]
end

@special "error" a e Expr(:call, _R(@__MODULE__, :_error), _signal_args("error", a, e)...)
@special "warn" a e Expr(:call, _R(@__MODULE__, :_warn), _signal_args("warn", a, e)...)
@special "signal" a e Expr(:call, _R(@__MODULE__, :_signal_cond), _signal_args("signal", a, e)...)

# ---- handler-case -------------------------------------------------------------

# Test expression of a clause type on the caught exception `ev`.
function _handler_test(spec, ev, e)
    if spec isa Symbol
        s = kebab_to_snake(spec)
        isuppercase(first(String(spec))) && return Expr(:call, :isa, ev, s)   # Julia type
        return Expr(:call, _R(@__MODULE__, :condition_is), ev, QuoteNode(s))
    elseif _islist(spec) && _head(spec) === :or && length(spec.args) > 1
        return Expr(:||, (_handler_test(s, ev, e) for s in spec.args[2:end])...)
    elseif spec isa Expr && spec.head === :.
        return Expr(:call, :isa, ev, julia_type(spec))
    end
    throw(CompileError("handler-case: invalid type specifier $(print_str(spec))"))
end

# clause (type (var) body...) -> (test, var-or-nothing, body forms)
function _handler_clause(cl)
    _islist(cl) && length(cl.args) >= 2 && _islist(cl.args[2]) && length(cl.args[2].args) <= 1 &&
        all(x -> x isa Symbol, cl.args[2].args) ||
        throw(CompileError("handler-case: invalid clause $(print_str(cl)); expected (type (var) body...)"))
    cl.args[1], isempty(cl.args[2].args) ? nothing : kebab_to_snake(cl.args[2].args[1]), cl.args[3:end]
end

function _bind_body(var, val, body, e)
    var === nothing && return _body_or_nil(body, e)
    Expr(:let, Expr(:block, Expr(:(=), var, val)), _body_or_nil(body, _bind(e, [var])))
end

# Handler cluster of a handler-case: a handler that throws, so the enclosing try/catch unwinds to it.
function _catch_cluster(clauses, e)
    c = _gensym("c")
    test = Expr(:||, (_handler_test(_handler_clause(cl)[1], c, e) for cl in clauses)...)
    isempty(clauses) && (test = false)
    Expr(:ref, _R(@__MODULE__, :Handler), Expr(:call, _R(@__MODULE__, :Handler), Expr(:->, c, test), _R(Base, :throw)))
end

# `mk()` compiles a body inside a dynamic extent entered by `enter` (an expression giving the
# token). The extent is left on normal exit, on an exception and on a return-from out of it.
function _in_extent(mk, enter)
    tok, v, ev = _gensym("tok"), _gensym("v"), _gensym("ex")
    push!(EXTENT_TOKENS, tok)
    body = try mk() finally pop!(EXTENT_TOKENS) end
    leave = Expr(:call, _R(@__MODULE__, :_leave!), tok)
    Expr(:let, Expr(:block, Expr(:(=), tok, enter)),
         Expr(:block, Expr(:local, v),
              Expr(:try, Expr(:(=), v, body), ev, Expr(:block, leave, Expr(:call, :rethrow))),
              leave, v))
end
_in_handlers(mk, cluster) = _in_extent(mk, Expr(:call, _R(@__MODULE__, :_enter_handlers!), cluster))

@special "handler-case" a e begin
    _arity("handler-case", a, 1, typemax(Int))
    clauses = a[2:end]
    noerr = findall(c -> _islist(c) && _head(c) === QuoteNode(Symbol("no-error")), clauses)
    length(noerr) <= 1 && (isempty(noerr) || noerr[1] == length(clauses)) ||
        throw(CompileError("handler-case: :no-error must be the last clause, and only one"))
    hcl = isempty(noerr) ? clauses : clauses[1:end-1]
    ev = _gensym("condition")
    chain = Expr(:call, :rethrow)
    for cl in reverse(hcl)
        type, var, body = _handler_clause(cl)
        chain = Expr(:if, _handler_test(type, ev, e), _bind_body(var, ev, body, e), chain)
    end
    form = _in_handlers(() -> compile_form(a[1], e), _catch_cluster(hcl, e))
    if isempty(noerr)
        Expr(:try, form, ev, Expr(:block, chain))
    else
        nc = clauses[end]
        _islist(nc) && length(nc.args) >= 2 && _islist(nc.args[2]) && all(x -> x isa Symbol, nc.args[2].args) ||
            throw(CompileError("handler-case: invalid :no-error clause; expected (:no-error (var...) body...)"))
        vars = [kebab_to_snake(x) for x in nc.args[2].args]
        ok, val = _gensym("ok"), _gensym("value")
        r = _gensym("result")
        tr = Expr(:try, Expr(:block, Expr(:(=), r, form), Expr(:(=), ok, true), r), ev, Expr(:block, chain))
        names = vars
        noe = Expr(:let, Expr(:block, (Expr(:(=), v, i == 1 ? val : nothing) for (i, v) in enumerate(names))...),
                   _body_or_nil(nc.args[3:end], _bind(e, names)))
        Expr(:let, Expr(:block, Expr(:(=), ok, false)),
             Expr(:block, Expr(:(=), val, tr), Expr(:if, ok, noe, val)))
    end
end

@special "ignore-errors" a e begin
    ev, c = _gensym("condition"), _gensym("c")
    cluster = Expr(:ref, _R(@__MODULE__, :Handler), Expr(:call, _R(@__MODULE__, :Handler),
                               Expr(:->, c, Expr(:call, _R(@__MODULE__, :condition_is), c, QuoteNode(:error))),
                               _R(Base, :throw)))
    Expr(:try, _in_handlers(() -> _body_or_nil(a, e), cluster), ev,
         Expr(:block, Expr(:if, Expr(:call, _R(@__MODULE__, :condition_is), ev, QuoteNode(:error)),
                           nothing, Expr(:call, :rethrow))))
end

@special "unwind-protect" a e begin
    _arity("unwind-protect", a, 1, typemax(Int))
    # No try/finally (a goto cannot leave one): the cleanup runs on normal exit, in a catch that
    # rethrows, and, copied by _return_from, before a return-from jumping out of the protected form.
    cleanup = _body_or_nil(a[2:end], e)
    push!(EXTENT_TOKENS, cleanup)
    body = try compile_form(a[1], e) finally pop!(EXTENT_TOKENS) end
    v, ev = _gensym("v"), _gensym("ex")
    Expr(:block, Expr(:local, v),
         Expr(:try, Expr(:(=), v, body), ev, Expr(:block, deepcopy(cleanup), Expr(:call, :rethrow))),
         cleanup, v)
end

# (assert test [(places...)] ["fmt" args...]): the places are accepted and ignored
# (there is no continue restart); with no message, "assertion failed: <test>".
@special "assert" a e begin
    _arity("assert", a, 1, typemax(Int))
    rest = a[2:end]
    !isempty(rest) && (_islist(rest[1]) || rest[1] === nothing) && (rest = rest[2:end])
    msg = isempty(rest) ? Any["assertion failed: " * replace(print_str(a[1]), "~" => "~~")] :
          Any[compile_form(x, e) for x in rest]
    Expr(:if, _test(compile_form(a[1], e)), nothing,
         Expr(:call, _R(@__MODULE__, :_error), msg...))
end

# ---- handler-bind / restarts ------------------------------------------------------

# (handler-bind ((type handler)...) body...): the handlers run at the point of the signal
# and unwind only if they invoke a restart (or throw).
@special "handler-bind" a e begin
    _arity("handler-bind", a, 1, typemax(Int))
    _islist(a[1]) || throw(CompileError("handler-bind: binding list expected, got $(print_str(a[1]))"))
    hs = Any[]
    for b in a[1].args
        _islist(b) && length(b.args) == 2 ||
            throw(CompileError("handler-bind: invalid binding $(print_str(b)); expected (type handler)"))
        c = _gensym("c")
        push!(hs, Expr(:call, _R(@__MODULE__, :Handler), Expr(:->, c, _handler_test(b.args[1], c, e)),
                       compile_form(b.args[2], e)))
    end
    _in_handlers(() -> _body_or_nil(a[2:end], e), Expr(:ref, _R(@__MODULE__, :Handler), hs...))
end

# clause (name lambda-list [:report r] [:test f] [:interactive i] body...)
function _restart_clause(cl, e)
    _islist(cl) && length(cl.args) >= 2 && cl.args[1] isa Symbol && _islist(cl.args[2]) &&
        all(x -> x isa Symbol, cl.args[2].args) ||
        throw(CompileError("restart-case: invalid clause $(print_str(cl)); expected (name (var...) body...)"))
    report = test = nothing
    body = cl.args[3:end]
    while length(body) >= 2 && body[1] isa QuoteNode && body[1].value in (:report, :test, :interactive)
        k, v = body[1].value, body[2]
        k === :report && (report = compile_form(v, e))
        k === :test && (test = compile_form(v, e))
        body = body[3:end]
    end
    kebab_to_snake(cl.args[1]), cl.args[2].args, report, test, body
end

# the variables of a restart lambda list bound from the invoke-restart arguments `args`
function _restart_bindings(ll, args, who)
    binds, names, mode = Any[], Symbol[], :req
    i = 0
    for p in ll
        if p === Symbol("&optional"); mode = :opt; continue
        elseif p === Symbol("&rest"); mode = :rest; continue
        end
        v = kebab_to_snake(p); push!(names, v); i += 1
        val = mode === :req ? Expr(:call, _R(@__MODULE__, :_restart_arg), args, i, who) :
              mode === :opt ? Expr(:if, Expr(:call, :<=, i, Expr(:call, :length, args)), Expr(:ref, args, i), nothing) :
              Expr(:call, _R(Base, :getindex), args, Expr(:call, :(:), i, Expr(:call, :length, args)))
        push!(binds, Expr(:(=), v, val))
    end
    binds, names
end
_restart_arg(args, i, who) = i <= length(args) ? args[i] :
    throw(ArgumentError("restart $who: too few arguments ($(length(args)) given)"))

@special "restart-case" a e begin
    _arity("restart-case", a, 1, typemax(Int))
    clauses = [_restart_clause(cl, e) for cl in a[2:end]]
    fr, ev, args = _gensym("frame"), _gensym("condition"), _gensym("args")
    rs = Expr(:vect, (Expr(:call, _R(@__MODULE__, :Restart), QuoteNode(n), fr, i, rep, tst)
                      for (i, (n, _, rep, tst, _)) in enumerate(clauses))...)
    chain = Expr(:call, :rethrow)
    for (i, (n, ll, _, _, body)) in reverse(collect(enumerate(clauses)))
        binds, names = _restart_bindings(ll, args, replace(String(n), "_" => "-"))
        run = Expr(:let, Expr(:block, binds...), _body_or_nil(body, _bind(e, names)))
        chain = Expr(:if, Expr(:call, :(==), Expr(:., Expr(:., ev, QuoteNode(:restart)), QuoteNode(:index)), i), run, chain)
    end
    inner = _in_extent(() -> compile_form(a[1], e), Expr(:call, _R(@__MODULE__, :_enter_restarts!), rs))
    Expr(:let, Expr(:block, Expr(:(=), fr, Expr(:call, _R(Base, :Ref), 0))),
         Expr(:try, inner, ev,
              Expr(:block,
                   Expr(:if, Expr(:&&, Expr(:call, :isa, ev, _R(@__MODULE__, :RestartInvoke)),
                                  Expr(:call, :(===), Expr(:., Expr(:., ev, QuoteNode(:restart)), QuoteNode(:frame)), fr)),
                        Expr(:let, Expr(:block, Expr(:(=), args, Expr(:., ev, QuoteNode(:args)))), Expr(:block, chain)),
                        Expr(:call, :rethrow)))))
end

# (with-simple-restart (name "fmt" args...) body...): invoke-restart name returns nil from the form
@special "with-simple-restart" a e begin
    _arity("with-simple-restart", a, 1, typemax(Int))
    _islist(a[1]) && !isempty(a[1].args) && a[1].args[1] isa Symbol ||
        throw(CompileError("with-simple-restart: expected (name format-control args...), got $(print_str(a[1]))"))
    spec = a[1].args
    report = length(spec) == 1 ? String(spec[1]) : Expr(:list, :format, nothing, spec[2:end]...)
    compile_form(Expr(:list, Symbol("restart-case"), Expr(:list, :progn, a[2:end]...),
                      Expr(:list, spec[1], Expr(:list), QuoteNode(:report), report)), e)
end

# standard restart functions: invoke the restart if active, otherwise return nil (abort: error)
for (nm, kind) in (("continue", :continue), ("muffle-warning", :muffle_warning),
                   ("use-value", :use_value), ("store-value", :store_value))
    @eval @special $nm a e begin
        _arity($nm, a, 0, 2)
        Expr(:call, _R(@__MODULE__, :_std_restart), QuoteNode($(QuoteNode(kind))),
             (compile_form(x, e) for x in a[1:min(end, $(kind in (:use_value, :store_value) ? 1 : 0))])...)
    end
end
@special "abort" a e Expr(:call, _R(@__MODULE__, :_abort))

# ---- define-condition -----------------------------------------------------------

# (define-condition name (parent...) (slot...) options...)
# slot = name | (name :initform v :type T :reader f :accessor f :initarg :name).
# Options: (:report "string" | function of (condition stream)), (:documentation s).
# The condition is a struct <: Exception from the defstruct path: make-NAME, NAME-p and NAME-SLOT.
# :initarg only accepts the slot's own name (the constructor keys are the slot names).
@special "define-condition" a e begin
    _arity("define-condition", a, 3, typemax(Int))
    name = a[1]
    name isa Symbol || throw(CompileError("define-condition: invalid name $(print_str(name))"))
    (_islist(a[2]) && all(x -> x isa Symbol, a[2].args)) ||
        throw(CompileError("define-condition: parent list expected, got $(print_str(a[2]))"))
    _islist(a[3]) || throw(CompileError("define-condition: slot list expected, got $(print_str(a[3]))"))
    parents = Symbol[kebab_to_snake(p) for p in a[2].args]
    isempty(parents) && (parents = [:condition])
    report = nothing
    for o in a[4:end]
        k = _islist(o) ? _head(o) : nothing
        if k === QuoteNode(:report) && length(o.args) == 2
            report = o.args[2]
        elseif k === QuoteNode(:documentation) && length(o.args) == 2
        else
            throw(CompileError("define-condition: unsupported option $(print_str(o))"))
        end
    end
    slots = Any[]
    readers = Tuple{Symbol,Symbol}[]   # (function, field)
    for s in a[3].args
        sname = s isa Symbol ? s : _islist(s) && _head(s) isa Symbol ? _head(s) :
            throw(CompileError("define-condition: invalid slot $(print_str(s))"))
        init, typ = nothing, nothing
        if s isa Expr
            opts = s.args[2:end]
            iseven(length(opts)) || throw(CompileError("define-condition: invalid slot $(print_str(s))"))
            for i in 1:2:length(opts)
                k, v = opts[i], opts[i+1]
                if k === QuoteNode(:initform); init = v
                elseif k === QuoteNode(:type); typ = v
                elseif k === QuoteNode(:initarg)
                    v === QuoteNode(sname) || throw(CompileError(
                        "define-condition: :initarg must be the slot name :$(sname) (the constructor keys are the slot names)"))
                elseif k === QuoteNode(:reader) || k === QuoteNode(:accessor)
                    v isa Symbol || throw(CompileError("define-condition: invalid $(k.value) $(print_str(v))"))
                    push!(readers, (kebab_to_snake(v), kebab_to_snake(sname)))
                elseif k === QuoteNode(:documentation)
                else
                    throw(CompileError("define-condition: unsupported slot option $(print_str(k))"))
                end
            end
        end
        push!(slots, Expr(:list, sname, init, (typ === nothing ? () : (QuoteNode(:type), typ))...))
    end
    COND_PARENTS[kebab_to_snake(name)] = parents
    COND_TYPE_NAME[_camel(name)] = kebab_to_snake(name)
    blk = _defstruct(Any[name, slots...], e; super=:Exception)
    T = _camel(name)
    extra = Any[Expr(:(=), Expr(:call, r, :x), Expr(:., :x, QuoteNode(f))) for (r, f) in readers]
    if report !== nothing
        body = report isa AbstractString ? Expr(:call, :print, :io, report) :
               Expr(:call, compile_form(report, e), :e, :io)
        push!(extra, Expr(:(=), Expr(:call, Expr(:., :Base, QuoteNode(:showerror)),
                                     Expr(:(::), :io, :IO), Expr(:(::), :e, T)), body))
    end
    splice!(blk.args, length(blk.args):length(blk.args)-1, extra)
    blk
end
