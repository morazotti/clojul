# Condition system (basic): error, warn, handler-case, ignore-errors, unwind-protect,
# assert, define-condition. No restarts or handler-bind: a condition is an exception
# that handler-case catches with a try/catch, testing the clause types in order and
# rethrowing if none matches.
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
    e isa InterruptException && return false
    name === :t && return true
    name in _add_ancestors!(Set{Symbol}(), _cl_name(e))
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

"(error \"fmt\" args...) or (error condition): signals the error (throws)."
_error(x::AbstractString, args...) = throw(ErrorException(_format(x, args...)))
_error(x::Exception, args...) = throw(x)
_error(x, args...) = throw(ArgumentError("error: expected a format string or a condition, got " * print_str(x)))

"(warn \"fmt\" args...) or (warn condition): prints the warning to stderr; returns nil."
function _warn(x, args...)
    msg = x isa AbstractString ? _format(x, args...) :
          x isa Exception ? sprint(showerror, x) :
          throw(ArgumentError("warn: expected a format string or a condition, got " * print_str(x)))
    println(stderr, "WARNING: ", msg)
    nothing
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
    form = compile_form(a[1], e)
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
    ev = _gensym("condition")
    Expr(:try, _body_or_nil(a, e), ev,
         Expr(:block, Expr(:if, Expr(:call, _R(@__MODULE__, :condition_is), ev, QuoteNode(:error)),
                           nothing, Expr(:call, :rethrow))))
end

@special "unwind-protect" a e begin
    _arity("unwind-protect", a, 1, typemax(Int))
    Expr(:try, compile_form(a[1], e), false, false, _body_or_nil(a[2:end], e))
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
