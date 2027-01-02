"""
    ARKTreeIterator(num_partitions, order)

Return a vector with one canonical [`ColoredRootedTree`](@ref) per isomorphism
class of additive Runge-Kutta trees of the given order. Every node, including
the root, is labeled with a partition index in `1:num_partitions`. Use these
trees with [`AdditiveRungeKuttaMethod`](@ref).

Both arguments must be positive integers.
"""
function ARKTreeIterator(num_partitions::Integer, order::Integer)
    return _colored_rk_trees(num_partitions, order, false)
end

"""
    NPRKTreeIterator(num_partitions, order)

Return a vector with one canonical [`ColoredRootedTree`](@ref) per isomorphism
class of nonlinearly partitioned Runge-Kutta trees of the given order. Each
nonroot node stores its incoming edge label in `0:(num_partitions - 1)`.
The root stores a fixed placeholder of zero.

Both arguments must be positive integers.
"""
function NPRKTreeIterator(num_partitions::Integer, order::Integer)
    return _colored_rk_trees(num_partitions, order, true)
end

function _colored_rk_trees(num_partitions, order, root_color_fixed)
    num_partitions > 0 || throw(DomainError(num_partitions, "num_partitions must be positive"))
    order > 0 || throw(DomainError(order, "order must be positive"))

    colors = root_color_fixed ? (0:(num_partitions - 1)) : (1:num_partitions)
    color_ranges = ntuple(i -> root_color_fixed && i == 1 ? (0:0) : colors, order)
    colorings = Iterators.product(color_ranges...)
    trees = ColoredRootedTree[]
    for tree in RootedTreeIterator(order), coloring in colorings
        push!(trees, rootedtree(tree.level_sequence, collect(coloring)))
    end
    return unique(trees)
end

"""
    is_multi_colored(tree, root_color_fixed)

Return whether the tree contains two or more distinct colors. Set
`root_color_fixed` to `true` to compare NPRK edge colors, ignoring the root
placeholder, or to `false` to compare ARK node colors including the root.
"""
function is_multi_colored(tree::ColoredRootedTree, root_color_fixed::Bool)
    colors = tree.color_sequence
    first_color = firstindex(colors) + Int(root_color_fixed)
    first_color < lastindex(colors) || return false
    return any(i -> !isequal(colors[i], colors[first_color]), (first_color + 1):lastindex(colors))
end

function _nprk_parent_index(levels, node)
    # In a depth-first sequence, the parent is the nearest preceding node one level up.
    offset = firstindex(levels) - 1
    parent_level = levels[offset + node] - 1
    for candidate in (node - 1):-1:1
        levels[offset + candidate] == parent_level && return candidate
    end
    return 0
end

"""
    is_color_branching(tree)

Return whether an NPRK tree has two differently colored outgoing edges from
the same parent. These trees give the nonlinear NPRK order conditions.
"""
function is_color_branching(tree::ColoredRootedTree)
    levels, colors = tree.level_sequence, tree.color_sequence
    color_offset = firstindex(colors) - 1
    first_child = zeros(Int, length(levels))
    for node in 2:length(levels)
        parent = _nprk_parent_index(levels, node)
        sibling = first_child[parent]
        if iszero(sibling)
            first_child[parent] = node
        elseif !isequal(colors[color_offset + sibling], colors[color_offset + node])
            return true
        end
    end
    return false
end

"""
    elementary_weight_nprk2(A, b, tree)

Compute the elementary weight of a nonempty, two-partition NPRK tree. For
`s > 0` stages, the one-based coefficient arrays `A` and `b` must have sizes
`(s, s, s)` and `(s, s)`, respectively. Edge colors 0 and 1 select the first
and second stage index of the parent. The root color is ignored.

A malformed tableau, an empty tree or any other edge color raises
`ArgumentError`. Computation uses the coefficient arithmetic. For `s > 1`
and `n > 1` nodes it enumerates `s^(2n)` stage assignments.

# Examples

```jldoctest
julia> tree = only(NPRKTreeIterator(2, 1));

julia> elementary_weight_nprk2(fill(1//2, 1, 1, 1), fill(1//1, 1, 1), tree)
1//1
```
"""
function elementary_weight_nprk2(A::AbstractArray, b::AbstractArray, tree::ColoredRootedTree)
    s = size(A, 1)
    s > 0 && size(A) == (s, s, s) && size(b) == (s, s) ||
        throw(ArgumentError("NPRK coefficients must have sizes (s, s, s) and (s, s) for s > 0"))
    Base.require_one_based_indexing(A, b)

    levels, colors = tree.level_sequence, tree.color_sequence
    isempty(levels) && throw(ArgumentError("An NPRK elementary weight requires a nonempty tree"))
    length(levels) == 1 && return sum(b)

    # Each node owns two stage indices. The edge color selects one of its parent's indices.
    color_offset = firstindex(colors) - 1
    parent_slots = map(2:length(levels)) do node
        parent = _nprk_parent_index(levels, node)
        color = colors[color_offset + node]
        (color == 0) === true && return 2 * parent - 1
        (color == 1) === true && return 2 * parent
        throw(ArgumentError("NPRK edge colors must be 0 or 1"))
    end
    if s == 1
        factors = Iterators.repeated(A[1, 1, 1], length(levels) - 1)
        return foldl(*, factors; init = b[1, 1])
    end
    stage_ranges = ntuple(_ -> Base.OneTo(s), 2 * length(levels))
    return sum(Iterators.product(stage_ranges...)) do stages
        term = b[stages[1], stages[2]]
        for node in length(levels):-1:2
            term *= A[stages[parent_slots[node - 1]], stages[2 * node - 1], stages[2 * node]]
        end
        return term
    end
end

function _nprk_density(levels)
    # Each child has its full subtree size by the time it is added to its parent.
    sizes = ones(Int, length(levels))
    for node in length(levels):-1:2
        sizes[_nprk_parent_index(levels, node)] += sizes[node]
    end
    density = 1
    for size in sizes
        density, overflow = Base.Checked.mul_with_overflow(density, size)
        overflow && return prod(big, sizes)
    end
    return density
end

"""
    residual_nprk2(A, b, tree)

Return the absolute difference between [`elementary_weight_nprk2`](@ref) and
the exact reciprocal of the tree's [`density`](@ref). The result is unscaled
by the tree's symmetry and uses the coefficient arithmetic for subtraction.
The density is widened to `BigInt` if its exact value exceeds `Int`.
"""
function residual_nprk2(A::AbstractArray, b::AbstractArray, tree::ColoredRootedTree)
    weight = elementary_weight_nprk2(A, b, tree)
    return abs(weight - 1 // _nprk_density(tree.level_sequence))
end
