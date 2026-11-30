export ParameterShock

using NamedArrays

"""
    ParameterShock(parameter, selection, scale; swap_with = nothing)

A multiplicative shock to a variable in `model.data`: the selected elements are
multiplied by `scale` (a GEMPACK shock of x% is `scale = 1 + x/100`).

Without `swap_with`, the selected elements must be exogenous. With `swap_with`, they
must be endogenous: they are made exogenous at their scaled values, and the elements
named in `swap_with` are made endogenous in exchange. The number of existing elements
on each side must match.

Each variable may appear only once per run, as either a shocked variable or a swap partner.

# Fields
- `parameter::String`: name of the variable in `model.data`, e.g. `"γ_qintva"`, `"qpd"`.
- `selection::Tuple`: one entry per dimension, each a name, a vector of names, or `:`
  for the whole dimension. Use `()` for a variable with no dimensions.
- `scale`: a number (the same factor for every selected element), or a `NamedArray`
  whose names in each dimension are exactly the selected names (in any order).
- `swap_with`: `nothing`, or `(variable, selection)` where `selection` is either a
  tuple as above or a vector of element tuples, e.g. `[("hosp", "hosp", "gbr")]`.

# Examples
```julia
# Exogenous variable: double UK manufacturing productivity
ParameterShock("γ_qintva", (["manufac"], ["gbr"]), 2.0)

# Swap: UK household purchases of domestic hospitality down 10%, achieved by the tax
ParameterShock("qpd", (["hosp"], ["gbr"]), 0.9; swap_with = ("tpd", (["hosp"], ["gbr"])))

# Swap with a different shape: UK output of every commodity down 5%, via the output tax
ParameterShock("qc", (:, ["gbr"]), 0.95; swap_with = ("to", [(c, c, "gbr") for c in comm]))
```
"""
struct ParameterShock
    parameter::String
    selection::Tuple
    scale::Union{Real, NamedArray}
    swap_with::Union{Nothing, Tuple}

    function ParameterShock(parameter, selection, scale; swap_with = nothing)
        selection isa Tuple ||
            throw(ArgumentError("`selection` must be a tuple with one entry per dimension of `$parameter`, e.g. (:, :) for every element"))
        scale isa Real || scale isa NamedArray ||
            throw(ArgumentError("`scale` must be a number or a NamedArray with named dimensions, got $(typeof(scale))"))
        any(scale .< 0.0) &&
            throw(ArgumentError("All values of scale must be >= 0.0, got $scale"))
        if !isnothing(swap_with)
            (swap_with isa Tuple && length(swap_with) == 2 && swap_with[1] isa String &&
             (swap_with[2] isa Tuple || swap_with[2] isa Vector{<:Tuple})) ||
                throw(ArgumentError("`swap_with` must be (variable, selection), e.g. (\"tpd\", ([\"hosp\"], [\"gbr\"])) or (\"to\", [(\"hosp\", \"hosp\", \"gbr\")])"))
            swap_with[1] == parameter &&
                throw(ArgumentError("`$parameter` cannot be swapped with itself"))
        end
        new(parameter, selection, scale, swap_with)
    end
end