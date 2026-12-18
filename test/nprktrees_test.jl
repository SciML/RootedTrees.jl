using Test
using RootedTrees

@testset "NPRK and ARK trees" begin
    @testset "Enumeration" begin
        for partitions in 1:4
            # At order three, a chain has two independent edge colors and a
            # fork has an unordered pair. ARK also colors the root.
            forks = partitions * (partitions + 1) ÷ 2
            @test length(NPRKTreeIterator(partitions, 1)) == 1
            @test length(NPRKTreeIterator(partitions, 2)) == partitions
            @test length(NPRKTreeIterator(partitions, 3)) == partitions^2 + forks
            @test length(ARKTreeIterator(partitions, 1)) == partitions
            @test length(ARKTreeIterator(partitions, 2)) == partitions^2
            @test length(ARKTreeIterator(partitions, 3)) == partitions * (partitions^2 + forks)
            @test all(t -> iszero(root_color(t)), NPRKTreeIterator(partitions, 3))
            @test sort([last(t.color_sequence) for t in NPRKTreeIterator(partitions, 2)]) ==
                collect(0:(partitions - 1))
        end
        @test_throws DomainError NPRKTreeIterator(0, 1)
        @test_throws DomainError ARKTreeIterator(1, 0)

        b = (1 // 3, 2 // 3)
        c = (1 // 4, 3 // 4)
        methods = [RungeKuttaMethod(fill(c[i], 1, 1), [b[i]]) for i in 1:2]
        ark = AdditiveRungeKuttaMethod(methods)
        for t in ARKTreeIterator(2, 1)
            @test elementary_weight(t, ark) == b[root_color(t)]
        end
        for t in ARKTreeIterator(2, 2)
            root, child = t.color_sequence
            @test elementary_weight(t, ark) == b[root] * c[child]
        end
    end

    @testset "Edge colors and topology" begin
        empty_tree = rootedtree(Int[], Int[])
        single_edge = rootedtree([1, 2], [0, 1])
        cousins = rootedtree([1, 2, 3, 2, 3], [0, 0, 0, 0, 1])
        fork = rootedtree([1, 2, 2], [0, 0, 1])
        @test !is_multi_colored(empty_tree, true)
        @test !is_multi_colored(single_edge, true)
        @test is_multi_colored(single_edge, false)
        @test is_multi_colored(fork, true)
        @test !is_color_branching(cousins)
        @test !is_color_branching(single_edge)
        @test is_color_branching(fork)

        A = zeros(Int, 2, 2, 2)
        A[1, 1, 1] = 1
        A[2, 1, 2] = 2
        b = [0 1; 0 0]
        t = rootedtree([1, 2, 3, 2], [0, 0, 1, 1])
        # The nonzero root term fixes stages (1, 2). Its color-0 child has
        # stages (1, 1), then the grandchild uses stage 1 and the sibling stage 2.
        @test elementary_weight_nprk2(A, b, t) === 2

        offset = Base.IdentityUnitRange(0:1)
        offset_tree = ColoredRootedTree(offset, offset, true)
        @test is_multi_colored(offset_tree, false)
        @test !is_multi_colored(offset_tree, true)
        @test !is_color_branching(offset_tree)
        @test elementary_weight_nprk2(fill(1 // 2, 1, 1, 1), fill(1 // 1, 1, 1), offset_tree) == 1 // 2
        @test iszero(residual_nprk2(fill(1 // 2, 1, 1, 1), fill(1 // 1, 1, 1), offset_tree))
    end

    @testset "Tableau dimensions and precision" begin
        one_node = only(NPRKTreeIterator(2, 1))
        two_nodes = rootedtree([1, 2], [0, 1])
        A = fill(1 // 2, 1, 1, 1)
        b = fill(1 // 1, 1, 1)
        @test elementary_weight_nprk2(A, b, one_node) === 1 // 1
        @test elementary_weight_nprk2(A, b, two_nodes) === 1 // 2
        @test elementary_weight_nprk2(view(A, :, :, :), view(b, :, :), two_nodes) === 1 // 2
        A_abstract = reshape(Any[1 // 2], 1, 1, 1)
        b_abstract = reshape(Real[1 // 1], 1, 1)
        @test elementary_weight_nprk2(A_abstract, b_abstract, two_nodes) === 1 // 2
        @test elementary_weight_nprk2(Float32.(A), Float32.(b), two_nodes) === 0.5f0
        @test residual_nprk2(A, b, two_nodes) === 0 // 1
        @test_throws ArgumentError elementary_weight_nprk2(A, b, rootedtree([1, 2], [0, 2]))
        for t in (one_node, two_nodes)
            @test_throws ArgumentError elementary_weight_nprk2(A, [1], t)
            @test_throws ArgumentError elementary_weight_nprk2(A, ones(2, 2), t)
            @test_throws ArgumentError elementary_weight_nprk2(ones(2, 2, 2), b, t)
            @test_throws ArgumentError elementary_weight_nprk2(ones(1, 2, 1), b, t)
            @test_throws ArgumentError elementary_weight_nprk2(zeros(0, 0, 0), zeros(0, 0), t)
        end
        setprecision(BigFloat, 128) do
            perturbation = big"2.0"^(-80)
            b_precise = fill(1 + perturbation, 1, 1)
            @test residual_nprk2(A, b_precise, one_node) == perturbation
        end
        chain = rootedtree(collect(1:21), zeros(Int, 21))
        @test residual_nprk2(zeros(Int, 1, 1, 1), zeros(Int, 1, 1), chain) == 1 // factorial(big(21))
    end

    @testset "Lobatto IIIA-IIIB embeddings" begin
        # Both embeddings satisfy the additive conditions through order three.
        # The diagonal embedding also satisfies the nonlinear mixed-fork condition.
        A1 = [0 0 0; 5 // 24 1 // 3 -1 // 24; 1 // 6 2 // 3 1 // 6]
        A2 = [1 // 6 -1 // 6 0; 1 // 6 1 // 3 0; 1 // 6 5 // 6 0]
        b = [1 // 6, 2 // 3, 1 // 6]
        c = [0, 1 // 2, 1]
        s = length(b)
        A = [A1[i, j] / s + A2[i, k] / s - c[i] / s^2 for i in 1:s, j in 1:s, k in 1:s]
        diagonal = [i == j ? b[i] : 0 // 1 for i in 1:s, j in 1:s]
        dense = [b[i] / s + b[j] / s - 1 // s^2 for i in 1:s, j in 1:s]

        @test count(is_color_branching, NPRKTreeIterator(2, 3)) == 1
        for order in 1:3, t in NPRKTreeIterator(2, order)
            @test iszero(residual_nprk2(A, diagonal, t))
            if is_color_branching(t)
                @test elementary_weight_nprk2(A, diagonal, t) == 1 // 3
                @test elementary_weight_nprk2(A, dense, t) == 1 // 4
                @test residual_nprk2(A, dense, t) == 1 // 12
            else
                @test iszero(residual_nprk2(A, dense, t))
            end
        end
    end
end
