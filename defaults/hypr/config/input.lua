-- Input & gestures

hl.config({
    input = {
        kb_layout     = "us",
        kb_variant    = "",
        kb_model      = "",
        kb_options    = "",
        kb_rules      = "",
        repeat_delay  = 600,
        repeat_rate   = 25,

        follow_mouse  = 1,
        sensitivity   = 0,
        accel_profile = "adaptive",

        touchpad = {
            natural_scroll       = false,
            tap_to_click         = true,
            disable_while_typing = true,
            scroll_factor        = 1.0,
        },
    },
})

hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})
