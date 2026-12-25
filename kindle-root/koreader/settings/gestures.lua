-- Hush: only a harmless diagonal-swipe screen refresh; every other gesture is handled by the Hush plugin.
return {
    ["custom_multiswipes"] = {},
    ["gesture_fm"] = {
        ["short_diagonal_swipe"] = {
            ["full_refresh"] = true,
        },
    },
    ["gesture_reader"] = {
        ["short_diagonal_swipe"] = {
            ["full_refresh"] = true,
        },
    },
}
