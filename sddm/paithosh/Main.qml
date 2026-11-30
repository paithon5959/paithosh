import QtQuick
import SddmComponents 2.0
import "components"

Item {
    id: sddmRoot
    width: 1920
    height: 1080

    Component.onCompleted: {
        SddmTheme.applyPreset(config.Preset || "OLED Pure");
        SddmTheme.reduceMotion = String(config.ReduceMotion || "false") === "true";
        const spd = Number(config.SpeedMultiplier || 1.0);
        if (!isNaN(spd) && spd > 0) SddmTheme.speedMultiplier = spd;
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            loginView.triggerAuthError();
        }
        function onLoginSucceeded() {
            loginView.triggerAuthSuccess();
        }
    }

    LoginView {
        id: loginView
        anchors.fill: parent
        sessionsModel: sessionModel
        usersModel: userModel
        backgroundSource: config.Background ? String(config.Background) : ""
        barPosition: config.BarPosition ? String(config.BarPosition) : "top"
        dimOpacity: config.DimOpacity !== undefined ? Number(config.DimOpacity) : 36

        onLoginRequested: function(user, password, sessionIndex) {
            sddm.login(user, password, sessionIndex);
        }
        onSuspendRequested: sddm.suspend()
        onRebootRequested: sddm.reboot()
        onPowerOffRequested: sddm.powerOff()
    }
}
