-- Autostart processes

local function shellQuote(s)
    return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local paithosh = require("config.paithosh")

hl.on("hyprland.start", function ()
    hl.exec_cmd('test "${PAISHO_MANAGED:-0}" = "1" || QS_NO_RELOAD_POPUP=1 qs -p ' .. shellQuote(paithosh.root .. "/shell"))
    hl.exec_cmd("dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDPH_SHARE_PICKER HYPRCURSOR_THEME HYPRCURSOR_SIZE XCURSOR_THEME XCURSOR_SIZE QT_QPA_PLATFORMTHEME QT_IM_MODULE XMODIFIERS SDL_IM_MODULE")
    hl.exec_cmd("command -v fcitx5 >/dev/null 2>&1 && fcitx5 -d --replace")
end)
