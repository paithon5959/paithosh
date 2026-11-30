import QtQuick
import Quickshell
import Quickshell.Io
import "."
import "components"

ShellRoot {
    id: harnessRoot

    ListModel {
        id: mockSessionModel
        property int lastIndex: 0
        ListElement { name: "Paithosh"; file: "paisho.desktop" }
        ListElement { name: "Hyprland"; file: "hyprland.desktop" }
        ListElement { name: "Hyprland (uwsm)"; file: "hyprland-uwsm.desktop" }
        ListElement { name: "KDE Plasma"; file: "plasma.desktop" }
        ListElement { name: "Long Custom Compositor Session Name Exceeding Pill Width"; file: "custom-x11.desktop" }
    }

    ListModel {
        id: mockUserModel
        property int lastIndex: 0
        property string lastUser: "paithon"
        ListElement { name: "paithon"; realName: "Paithon" }
        ListElement { name: "guest"; realName: "Guest User" }
    }

    FloatingWindow {
        id: win
        title: "Paithosh SDDM Preview"
        implicitWidth: 1280
        implicitHeight: 720
        visible: true

        LoginView {
            id: loginView
            anchors.fill: parent
            sessionsModel: mockSessionModel
            usersModel: mockUserModel
            barPosition: "top"
            dimOpacity: 36

            onLoginRequested: function(user, password, sessionIndex) {
                if (password === "paithosh") {
                    loginView.triggerAuthSuccess();
                } else {
                    loginView.triggerAuthError();
                }
            }
            onSuspendRequested: console.log("[sddm-preview] suspendRequested")
            onRebootRequested: console.log("[sddm-preview] rebootRequested")
            onPowerOffRequested: console.log("[sddm-preview] powerOffRequested")
        }
    }

    IpcHandler {
        target: "sddm"

        function setInputOpen(open: bool): void {
            loginView.setInputOpen(open);
        }

        function setPassword(pw: string): void {
            loginView.setPasswordText(pw);
        }

        function submit(): void {
            loginView.submitCurrentPassword();
        }

        function triggerError(): void {
            loginView.triggerAuthError();
        }

        function triggerSuccess(): void {
            loginView.triggerAuthSuccess();
        }

        function toggleSessionPopover(): void {
            loginView.toggleSessionPopover();
        }

        function selectSession(idx: int): void {
            loginView.selectSession(idx);
        }

        function togglePowerPopover(): void {
            loginView.togglePowerPopover();
        }

        function toggleUserPopover(): void {
            loginView.toggleUserPopover();
        }

        function selectUser(name: string): void {
            loginView.selectUser(name);
        }

        function setBarPosition(pos: string): void {
            loginView.barPosition = pos;
        }

        function setPreset(name: string): void {
            SddmTheme.applyPreset(name);
        }

        function setReduceMotion(val: bool): void {
            SddmTheme.reduceMotion = val;
        }

        function reset(): void {
            SddmTheme.applyPreset("OLED Pure");
            SddmTheme.reduceMotion = false;
            loginView.barPosition = "top";
            loginView.resetState();
        }

        function getState(): string {
            return JSON.stringify({
                inputOpen: loginView.inputOpen,
                sessionPopoverOpen: loginView.sessionPopoverOpen,
                powerPopoverOpen: loginView.powerPopoverOpen,
                userPopoverOpen: loginView.userPopoverOpen,
                selectedSessionIndex: loginView.selectedSessionIndex,
                activeSession: loginView.activeSessionName(),
                activeUser: loginView.activeUserName(),
                isError: loginView.isError,
                loginSuccess: loginView.loginSuccess,
                barPosition: loginView.barPosition,
                preset: SddmTheme.activePreset,
                reduceMotion: SddmTheme.reduceMotion
            });
        }
    }
}
