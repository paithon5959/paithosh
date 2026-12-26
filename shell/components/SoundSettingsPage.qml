import QtQuick
import QtQuick.Layouts
import "../services"
import "ui" as UI

ColumnLayout {
    id: root
    Layout.fillWidth: true
    spacing: 12

    property bool spotlightActive: false
    property var matchesSpotlightFn: null

    function isSpotlightActive() {
        return root.spotlightActive;
    }

    function matchesSpotlight(title, subtitle, extraKeywords) {
        return root.matchesSpotlightFn ? root.matchesSpotlightFn(title, subtitle, extraKeywords) : true;
    }

    component SettingGroup: UI.SettingGroup {}

    component SettingRow: UI.SettingRow {
        spotlightActive: root.spotlightActive
        spotlightMatched: !spotlightActive || root.matchesSpotlight(title, subtitle, searchKeywords)
    }

    component CtrlSwitch: UI.Toggle {}

    component CtrlSlider: UI.Slider {}

    component CtrlBtn: UI.Button {
        property bool ghost: false
        variant: danger ? "danger" : (ghost ? "secondary" : "primary")
        active: !ghost
    }

    // Output (Default Sink + All Output Devices)
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: AudioService.muted ? "volume-x" : "volume"
            title: "Output"
            subtitle: AudioService.hasLiveSink
                ? (AudioService.deviceDisplayName(AudioService.sink) + " • " + (AudioService.muted ? "Muted" : (AudioService.volumePct + "%")))
                : "No default output device"
            CtrlSwitch {
                checked: !AudioService.muted
                enabled: AudioService.hasLiveSink
                onToggled: (_) => AudioService.toggleMute()
            }
        }
        SettingRow {
            iconName: "volume"
            title: "Output volume"
            subtitle: "Master playback volume"
            CtrlSlider {
                from: 0; to: 100
                value: AudioService.volumePct
                unit: "%"
                onMoved: (v) => AudioService.setVolume(v, false)
            }
        }
        SettingRow {
            iconName: "sliders"
            title: "Loudness normalization"
            subtitle: !AudioService.normalizeAvailable
                ? "Audio limiter unavailable"
                : (AudioService.normalizeError !== ""
                    ? AudioService.normalizeError
                    : "Balances loud spikes and quiet audio across all volumes")
            searchKeywords: "normalization loud volume limiter compressor spike anti-startle night"
            CtrlSwitch {
                checked: AudioService.normalizeEnabled
                enabled: (AudioService.normalizeAvailable && AudioService.hasLiveSink) || AudioService.normalizeEnabled
                onToggled: (v) => AudioService.setNormalizeEnabled(v)
            }
        }
        SettingRow {
            iconName: "volume"
            title: "Normalization ceiling"
            subtitle: "Maximum peak ceiling • " + AudioService.normalizeLimitDb + " dB"
            searchKeywords: "normalization ceiling limit db threshold loud"
            CtrlSlider {
                from: -20; to: -3
                value: AudioService.normalizeLimitDb
                unit: " dB"
                enabled: AudioService.normalizeEnabled && AudioService.normalizeAvailable
                opacity: (AudioService.normalizeEnabled && AudioService.normalizeAvailable) ? 1.0 : 0.45
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                onMoved: (v) => AudioService.setNormalizeLimitDb(v)
            }
        }
    }

    // System Sound (Independent SFX Volume)
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: (!SoundService.enabled || SoundService.volumePct === 0) ? "bell-off" : "bell"
            title: "System Sound"
            subtitle: SoundService.enabled
                ? ("UI & alert effects • " + SoundService.volumePct + "%")
                : "Muted • Independent from app audio"
            searchKeywords: "system sound sfx effects ui notification alert volume mute"
            CtrlSwitch {
                checked: SoundService.enabled
                onToggled: (v) => SoundService.setEnabled(v)
            }
        }
        SettingRow {
            iconName: "sliders"
            title: "System sound volume"
            subtitle: "Independent SFX level for UI, alerts & feedback"
            searchKeywords: "system sound sfx volume slider effects ui independent"
            RowLayout {
                spacing: 8
                CtrlBtn {
                    text: "Test"
                    ghost: true
                    enabled: SoundService.enabled && SoundService.volumePct > 0
                    onClicked: SoundService.playSystemPreview(true)
                }
                CtrlSlider {
                    from: 0; to: 100
                    value: SoundService.volumePct
                    unit: "%"
                    enabled: SoundService.enabled
                    opacity: SoundService.enabled ? 1.0 : 0.45
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    onMoved: (v) => {
                        SoundService.setVolumePct(v);
                        SoundService.playSystemPreview(false);
                    }
                }
            }
        }
    }

    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "headphones"
            title: "Output devices"
            subtitle: AudioService.outputDevices.length + (AudioService.outputDevices.length === 1 ? " device available" : " devices available")
        }
        Repeater {
            model: AudioService.outputDevices
            delegate: SettingRow {
                required property var modelData
                readonly property bool isDefault: AudioService.sink && modelData.id === AudioService.sink.id
                readonly property bool devMuted: AudioService.isDeviceMuted(modelData)
                readonly property int devVol: AudioService.deviceVolumePct(modelData)
                iconName: isDefault ? "circle-dot" : "circle"
                title: AudioService.deviceDisplayName(modelData)
                subtitle: (isDefault ? "Default • " : "") + (devMuted ? "Muted" : (devVol + "%"))
                RowLayout {
                    spacing: 8
                    CtrlBtn {
                        text: isDefault ? "Default" : "Use"
                        ghost: isDefault
                        enabled: !isDefault
                        onClicked: AudioService.setDefaultOutput(modelData)
                    }
                    CtrlBtn {
                        text: devMuted ? "Unmute" : "Mute"
                        ghost: !devMuted
                        onClicked: AudioService.toggleDeviceMute(modelData)
                    }
                    CtrlSlider {
                        Layout.preferredWidth: 150
                        from: 0; to: 100
                        value: devVol
                        unit: "%"
                        onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                    }
                }
            }
        }
        SettingRow {
            visible: AudioService.outputDevices.length === 0
            iconName: "minus"
            title: "No output devices found"
            subtitle: "Connect speakers or headphones"
        }
    }

    // Applications (Per-App Playback Streams)
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "volume"
            title: "Applications"
            subtitle: AudioService.appPlaybackStreams.length === 0
                ? "No active audio streams"
                : (AudioService.appPlaybackStreams.length + (AudioService.appPlaybackStreams.length === 1 ? " app playing" : " apps playing"))
            searchKeywords: "application app volume mixer stream playback per-app"
        }
        Repeater {
            model: AudioService.appPlaybackStreams
            delegate: SettingRow {
                required property var modelData
                readonly property bool appMuted: AudioService.isDeviceMuted(modelData)
                readonly property int appVol: AudioService.deviceVolumePct(modelData)
                readonly property string appName: AudioService.streamAppName(modelData)
                readonly property string mediaName: AudioService.streamMediaName(modelData)
                iconName: "music"
                title: appName
                subtitle: (mediaName !== "" ? (mediaName + " • ") : "") + (appMuted ? "Muted" : (appVol + "%"))
                searchKeywords: "application app volume mixer stream " + appName + " " + mediaName
                RowLayout {
                    spacing: 8
                    CtrlBtn {
                        text: appMuted ? "Unmute" : "Mute"
                        ghost: !appMuted
                        onClicked: AudioService.toggleDeviceMute(modelData)
                    }
                    CtrlSlider {
                        Layout.preferredWidth: 150
                        from: 0; to: 100
                        value: appVol
                        unit: "%"
                        onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                    }
                }
            }
        }
        SettingRow {
            visible: AudioService.appPlaybackStreams.length === 0
            iconName: "music"
            title: "No active applications"
            subtitle: "Apps playing audio will appear here"
            searchKeywords: "application app volume mixer stream"
        }
    }

    // Input (Default Source + All Input Devices)
    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: AudioService.inputMuted ? "mic-off" : "mic"
            title: "Input"
            subtitle: AudioService.hasLiveSource
                ? (AudioService.deviceDisplayName(AudioService.source) + " • " + (AudioService.inputMuted ? "Muted" : (AudioService.inputVolumePct + "%")))
                : "No default input device"
            CtrlSwitch {
                checked: !AudioService.inputMuted
                enabled: AudioService.hasLiveSource
                onToggled: (_) => AudioService.toggleInputMute()
            }
        }
        SettingRow {
            iconName: "sliders"
            title: "Input volume"
            subtitle: "Master microphone gain"
            CtrlSlider {
                from: 0; to: 100
                value: AudioService.inputVolumePct
                unit: "%"
                onMoved: (v) => AudioService.setInputVolume(v)
            }
        }
    }

    SettingGroup {
        SettingRow {
            showDivider: false
            iconName: "mic"
            title: "Input devices"
            subtitle: AudioService.inputDevices.length + (AudioService.inputDevices.length === 1 ? " device available" : " devices available")
        }
        Repeater {
            model: AudioService.inputDevices
            delegate: SettingRow {
                required property var modelData
                readonly property bool isDefault: AudioService.source && modelData.id === AudioService.source.id
                readonly property bool devMuted: AudioService.isDeviceMuted(modelData)
                readonly property int devVol: AudioService.deviceVolumePct(modelData)
                iconName: isDefault ? "circle-dot" : "circle"
                title: AudioService.deviceDisplayName(modelData)
                subtitle: (isDefault ? "Default • " : "") + (devMuted ? "Muted" : (devVol + "%"))
                RowLayout {
                    spacing: 8
                    CtrlBtn {
                        text: isDefault ? "Default" : "Use"
                        ghost: isDefault
                        enabled: !isDefault
                        onClicked: AudioService.setDefaultInput(modelData)
                    }
                    CtrlBtn {
                        text: devMuted ? "Unmute" : "Mute"
                        ghost: !devMuted
                        onClicked: AudioService.toggleDeviceMute(modelData)
                    }
                    CtrlSlider {
                        Layout.preferredWidth: 150
                        from: 0; to: 100
                        value: devVol
                        unit: "%"
                        onMoved: (v) => AudioService.setDeviceVolume(modelData, v)
                    }
                }
            }
        }
        SettingRow {
            visible: AudioService.inputDevices.length === 0
            iconName: "minus"
            title: "No input devices found"
            subtitle: "Connect a microphone"
        }
    }
}
