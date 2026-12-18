# `lia new NAME`: scaffolds a Lia project (like `lein new`).
#
# The project is a folder with a Project.toml, so running `lia` from it makes it the
# user's environment (see docs/packages.md).

const NEW_NAME_RE = r"^[A-Za-z][A-Za-z0-9_-]*$"

# A random (version 4) UUID, as Pkg.generate makes.
function _new_uuid()
    u = rand(UInt128)
    u &= 0xffffffffffff0fff3fffffffffffffff
    u |= 0x00000000000040008000000000000000
    string(Base.UUID(u))
end

function _new_files(name::AbstractString)
    Pair{String,String}[
        "Project.toml" => """
        name = "$name"
        uuid = "$(_new_uuid())"
        version = "0.1.0"
        """,
        joinpath("src", "main.lisp") => """
        (defun main ()
          (println "Hello from $(name)!"))

        (main)
        """,
        ".gitignore" => "Manifest.toml\n",
        "README.md" => """
        # $name

        ```
        lia src/main.lisp          # runs the project
        lia                        # REPL with this folder's packages
        ```

        Add packages with `(lia--add Plots)` in the REPL; they go in this folder's
        `Project.toml`.
        """,
    ]
end

"""
    new_project(path) -> String

Creates the project in `path` (its basename is the project name) and returns the
absolute path. Errors if the name is invalid or the folder exists and is not empty.
"""
function new_project(path::AbstractString)
    dir = abspath(path)
    name = basename(dir)
    occursin(NEW_NAME_RE, name) ||
        error("invalid project name \"$name\": use letters, digits, _ and -, starting with a letter")
    isfile(dir) && error("$dir exists and is a file")
    isdir(dir) && !isempty(readdir(dir)) && error("$dir already exists and is not empty")
    for (rel, text) in _new_files(name)
        file = joinpath(dir, rel)
        mkpath(dirname(file))
        write(file, text)
    end
    dir
end

function new_main(args::AbstractVector{<:AbstractString})
    if length(args) != 1 || startswith(args[1], "-")
        println(stderr, "usage: lia new NAME")
        return 2
    end
    try
        dir = new_project(args[1])
        println("Created project ", basename(dir), " in ", dir)
        println("  cd ", args[1], " && lia src/main.lisp")
        return 0
    catch e
        e isa ErrorException || rethrow()
        println(stderr, "lia new: ", e.msg)
        return 1
    end
end
