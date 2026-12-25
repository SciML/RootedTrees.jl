"""
    ark_trees(num_partitions, order)

Return all non-equivalent [`ColoredRootedTree`](@ref)s with `order` nodes whose
nodes are colored by the integers `1:num_partitions`. These are the trees of the
order conditions of an [`AdditiveRungeKuttaMethod`](@ref) with `num_partitions`
partitions, where the color `i` selects the `i`-th Runge-Kutta method.

# Arguments

- `num_partitions`: Number of partitions (node colors), at least one.
- `order`: Number of nodes of the trees, at least one.

# Returns

- `Vector{<:ColoredRootedTree}`: Trees in canonical representation without
  duplicates.

See also [`nprk_trees`](@ref).
"""
function ark_trees(num_partitions::Integer, order::Integer)
    _check_tree_generator_arguments(num_partitions, order)
    return _colored_trees(order, 1:num_partitions, 1:num_partitions)
end

"""
    nprk_trees(num_partitions, order)

Return all non-equivalent [`ColoredRootedTree`](@ref)s with `order` nodes that
represent the order conditions of an NPRK method with `num_partitions`
partitions. The color of node `k > 1` is the color of the edge connecting `k` to
its parent and takes the values `0:num_partitions-1`. The color of the root is
fixed to `0` and carries no information.

# Arguments

- `num_partitions`: Number of partitions (edge colors), at least one.
- `order`: Number of nodes of the trees, at least one.

# Returns

- `Vector{<:ColoredRootedTree}`: Trees in canonical representation without
  duplicates.

See also [`ark_trees`](@ref), [`elementary_weight_nprk2`](@ref).
"""
function nprk_trees(num_partitions::Integer, order::Integer)
    _check_tree_generator_arguments(num_partitions, order)
    return _colored_trees(order, 0:0, 0:(num_partitions - 1))
end

function _check_tree_generator_arguments(num_partitions, order)
    num_partitions < 1 &&
        throw(DomainError(num_partitions, "`num_partitions` must be at least 1."))
    order < 1 && throw(DomainError(order, "`order` must be at least 1."))
    return nothing
end

function _colored_trees(order, root_colors, colors)
    trees = ColoredRootedTree{Int, Vector{Int}, Vector{Int}}[]
    nonroot_colors = Iterators.product(ntuple(_ -> colors, order - 1)...)
    for tree in RootedTreeIterator(order), root in root_colors, rest in nonroot_colors
        push!(trees, rootedtree(copy(tree.level_sequence), Int[root, rest...]))
    end
    return unique(trees)
end

"""
    is_multi_colored(t::ColoredRootedTree, root_color_fixed::Bool)

Check whether `t` uses more than one color. If `root_color_fixed` is `true`, `t`
is interpreted as an NPRK tree (see [`nprk_trees`](@ref)), the root color is
ignored, and the colors of the edges are compared. Otherwise, the colors of all
nodes are compared, as for the ARK trees of [`ark_trees`](@ref).

# Arguments

- `t::ColoredRootedTree`: Tree to inspect.
- `root_color_fixed::Bool`: Whether to ignore the color of the root.

# Returns

- `Bool`: `true` if at least two of the considered colors differ.
"""
function is_multi_colored(t::ColoredRootedTree, root_color_fixed::Bool)
    colors = root_color_fixed ? view(t.color_sequence, 2:lastindex(t.color_sequence)) :
        t.color_sequence
    return !allequal(colors)
end

# Index of the parent of node `node_index` in a level sequence, i.e., the
# closest preceding node one level up. The root has no parent, which is
# indicated by `0`.
function get_parent_index(level_sequence::AbstractVector, node_index::Integer)
    parent_level = level_sequence[node_index] - 1
    for i in (node_index - 1):-1:firstindex(level_sequence)
        level_sequence[i] == parent_level && return i
    end
    return 0
end

"""
    is_color_branching(t::ColoredRootedTree)

Check whether the NPRK tree `t` (see [`nprk_trees`](@ref)) is color branching,
i.e., whether it has a node with two children whose edges to that node have
different colors. The color of a node other than the root is the color of the
edge to its parent. Order conditions of color branching trees are nonlinear in
the coefficients of an NPRK method.

# Arguments

- `t::ColoredRootedTree`: NPRK tree to inspect.

# Returns

- `Bool`: `true` if `t` is color branching.
"""
function is_color_branching(t::ColoredRootedTree)
    level_sequence = t.level_sequence
    color_sequence = t.color_sequence
    parents = [get_parent_index(level_sequence, i) for i in eachindex(level_sequence)]
    for i in (firstindex(parents) + 1):lastindex(parents),
            j in (i + 1):lastindex(parents)

        if parents[i] == parents[j] && color_sequence[i] != color_sequence[j]
            return true
        end
    end
    return false
end

"""
    elementary_weight_nprk2(A, b, t::ColoredRootedTree)

Compute the elementary weight Φ(`t`) of an NPRK method with two partitions for
the NPRK tree `t` (see [`nprk_trees`](@ref)) with edge colors `0` and `1`.

The method has `s` stages. Its coefficients are the array `A` of size
`(s, s, s)` and the matrix `b` of size `(s, s)`. The weight is the sum over the
stage indices `i₁, j₁, …, iₙ, jₙ` (one pair per node) of

    b[i₁, j₁] * ∏ₖ A[p, iₖ, jₖ]

where the product runs over all nodes `k` other than the root, and `p` is the
stage index `iₗ` of the parent `l` of `k` if the edge to `k` has color `0` and
`jₗ` if it has color `1`.

The weight is computed in the arithmetic of the coefficients, e.g., exactly for
rational coefficients.

# Arguments

- `A`: Array of size `(s, s, s)`.
- `b`: Array of size `(s, s)`.
- `t::ColoredRootedTree`: NPRK tree with edge colors `0` and `1`.

# Returns

- `Number`: Elementary weight of `t`.

# Throws

- `ArgumentError`: If the sizes of `A` and `b` do not match as above, or if
  `t` has an edge color other than `0` or `1`.

See also [`residual_nprk2`](@ref), [`nprk_trees`](@ref).
"""
function elementary_weight_nprk2(
        A::AbstractArray, b::AbstractArray, t::ColoredRootedTree
    )
    s = size(A, 1)
    if s == 0 || size(A) != (s, s, s) || size(b) != (s, s)
        throw(
            ArgumentError(
                lazy"`A` must have size (s, s, s) and `b` size (s, s) with s > 0, got $(size(A)) and $(size(b))."
            )
        )
    end
    T = promote_type(eltype(A), eltype(b))
    isempty(t) && return one(T)

    order = length(t.level_sequence)
    parents = [get_parent_index(t.level_sequence, k) for k in 1:order]
    for k in 2:order
        color = t.color_sequence[k]
        if color != 0 && color != 1
            throw(ArgumentError(lazy"The edge colors must be 0 or 1, got $color."))
        end
    end

    result = zero(T)
    for indices in Iterators.product(ntuple(_ -> Base.OneTo(s), 2 * order)...)
        product = one(T)
        for k in order:-1:2
            parent_stage = indices[2 * parents[k] - 1 + t.color_sequence[k]]
            product *= A[parent_stage, indices[2 * k - 1], indices[2 * k]]
        end
        result += b[indices[1], indices[2]] * product
    end
    return result
end

"""
    residual_nprk2(A, b, t::ColoredRootedTree)

Compute the residual `|Φ(t) - 1/γ(t)|` of the order condition of an NPRK method
with two partitions for the NPRK tree `t`, with the elementary weight
[`elementary_weight_nprk2`](@ref) `Φ(t)` and the [`density`](@ref) `γ(t)`.
The residual is computed in the arithmetic of the coefficients.

# Arguments

- `A`: Array of size `(s, s, s)`.
- `b`: Array of size `(s, s)`.
- `t::ColoredRootedTree`: NPRK tree with edge colors `0` and `1`.

# Returns

- `Number`: Absolute value of the residual.
"""
function residual_nprk2(
        A::AbstractArray, b::AbstractArray, t::ColoredRootedTree
    )
    return abs(elementary_weight_nprk2(A, b, t) - 1 // density(t))
end
