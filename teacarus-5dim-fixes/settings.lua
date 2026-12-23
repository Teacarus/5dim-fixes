data:extend({
    {
        type = "bool-setting",
        name = "5dim-fusion-flow-fix-enabled",
        setting_type = "startup",
        default_value = true,
        order = "a-a"
    },
    {
        type = "double-setting",
        name = "5dim-fusion-flow-fix-multiplier",
        setting_type = "startup",
        default_value = 1.0,
        minimum_value = 0.1,
        maximum_value = 10.0,
        order = "a-b"
    }
})
