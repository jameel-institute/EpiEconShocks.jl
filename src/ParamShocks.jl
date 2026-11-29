export ParameterShock

using NamedArrays

"""
    ParameterShock(parameter, selection, scale)

A multiplicative shock to an exogenous variable in `model.data`: the selected
elements are multiplied by `scale` (a GEMPACK shock of x% is `scale = 1 + x/100`).
Each variable may appear in only one `ParameterShock` per run.

# Fields
- `parameter::String`: name of the variable in `model.data`, e.g. `"γ_qintva"`, `"txs"`.
- `selection::Tuple`: one entry per dimension of the variable, each a name, a vector
  of names, or `:` for the whole dimension. `(:, :)` selects every element of a
  2-dimensional variable; use `()` for a variable with no dimensions.
- `scale`: a number (the same factor for every selected element), or a `NamedArray`
  whose names in each dimension are exactly the selected names (in any order).

# Examples
```julia
ParameterShock("γ_qintva", (["manufac"], ["gbr"]), 2.0)
ParameterShock("txs", (["manufac"], ["gbr"], ["row"]), 1.1)
ParameterShock("tm", (:, :), 1.05)
ParameterShock("pop", (["gbr"],), 0.99)
```
"""
struct ParameterShock
    parameter::String
    selection::Tuple
    scale::Union{Real, NamedArray}

    function ParameterShock(parameter, selection, scale)
        selection isa Tuple ||
            throw(ArgumentError("`selection` must be a tuple with one entry per dimension of `$parameter`, e.g. (:, :) for every element"))
        scale isa Real || scale isa NamedArray ||
            throw(ArgumentError("`scale` must be a number or a NamedArray with named dimensions, got $(typeof(scale))"))
        any(scale .< 0.0) &&
            throw(ArgumentError("All values of scale must be >= 0.0, got $scale"))
        new(parameter, selection, scale)
    end
end