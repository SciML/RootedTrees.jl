module RootedTreesChainRulesCoreExt

using ChainRulesCore: ChainRulesCore

using RootedTrees: RootedTrees

function ChainRulesCore.rrule(
        config::ChainRulesCore.RuleConfig{>:ChainRulesCore.HasReverseMode},
        ::typeof(RootedTrees.dense_derivative_weight),
        t, method, stages
    )
    value, pullback = ChainRulesCore.rrule_via_ad(
        config, RootedTrees._generic_derivative_weight, t, method
    )
    function dense_weight_pullback(tangent)
        _, _, dmethod = pullback(tangent)
        return (ChainRulesCore.NoTangent(), ChainRulesCore.NoTangent(), dmethod, ChainRulesCore.NoTangent())
    end
    return value, dense_weight_pullback
end

end # module
