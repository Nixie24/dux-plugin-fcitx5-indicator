import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    pluginId: "fcitx5Indicator"
    pluginService: PluginService

    readonly property real iconScale: {
        const raw = pluginData.iconScale;
        if (raw === undefined || raw === null || raw === "")
            return 1.0;
        const percent = Number(raw);
        if (!isFinite(percent))
            return 1.0;
        return Math.max(0.5, Math.min(2.0, percent / 100));
    }

    // 0 = input method closed, 1 = inactive, 2 = active.
    property int fcitxState: 1
    property bool fcitxRunning: true
    property int failedPolls: 0
    property bool pollingStopped: false
    property string imUnique: ""
    property string imLang: ""
    property bool rimeAscii: false
    property bool inlineKeyboardOpen: PluginService.getGlobalVar("inlineKeyboard", "open", false)

    readonly property bool isRime: imUnique === "rime"
    readonly property bool active: fcitxRunning && (isRime ? !rimeAscii : fcitxState === 2)

    // Hide the pill while the inlineKeyboard plugin's on-screen keyboard is open
    function syncVisibility() {
        setVisibilityOverride(!root.inlineKeyboardOpen);
        if (root.inlineKeyboardOpen)
            root.closePopout();
    }
    onInlineKeyboardOpenChanged: syncVisibility()

    Connections {
        target: PluginService
        function onGlobalVarChanged(pluginId, varName) {
            if (pluginId === "inlineKeyboard" && varName === "open")
                root.inlineKeyboardOpen = PluginService.getGlobalVar("inlineKeyboard", "open", false);
        }
    }
    readonly property color stateColor: active ? Theme.primary : Theme.surfaceVariantText
    readonly property int glyphSize: Theme.barIconSize(barThickness, -4, barConfig?.maximizeWidgetIcons, (barConfig?.iconScale ?? 1.0) * iconScale)

    readonly property var languageIcons: ({
            "zh": {
                "default": "language_pinyin",
                "wubi": "language_chinese_wubi",
                "cangjie": "language_chinese_cangjie",
                "dayi": "language_chinese_dayi",
                "array": "language_chinese_array",
                "quick": "language_chinese_quick",
                "shuangpin": "language_chinese_pinyin",
                "pinyin": "language_chinese_pinyin"
            },
            "en": {
                "default": "language_us",
                "keyboard-gb": "language_gb_english",
                "dvorak": "language_us_dvorak",
                "colemak": "language_us_colemak",
                "intl": "language_international"
            },
            "es": {
                "default": "language_spanish"
            },
            "fr": {
                "default": "language_french"
            },
            "ja": {
                "default": "language_japanese_kana"
            },
            "ko": {
                "default": "language_korean_latin"
            }
        })

    readonly property string iconName: {
        if (!fcitxRunning)
            return "language";

        const unique = (imUnique || "").toLowerCase();
        const lang = isRime ? (rimeAscii ? "en" : "zh") : (imLang || "").toLowerCase().split(/[-_]/)[0];

        if (!lang)
            return "language";

        const icons = languageIcons[lang];
        if (!icons)
            return "language_international";

        for (const engine in icons) {
            if (engine !== "default" && unique.indexOf(engine) !== -1)
                return icons[engine];
        }

        return icons["default"];
    }

    property var trayItem: null

    function bindTrayItem() {
        const items = SystemTray.items.values;
        for (let i = 0; i < items.length; i++) {
            const item = items[i];
            if (item && item.id === "Fcitx") {
                if (item !== root.trayItem)
                    root.trayItem = item;
                return true;
            }
        }
        root.trayItem = null;
        return false;
    }

    Connections {
        target: SystemTray.items
        function onValuesChanged() {
            root.bindTrayItem();
        }
    }

    Connections {
        target: root.trayItem
        ignoreUnknownSignals: true
        function onTooltipTitleChanged() {
            root.poll();
        }
        function onIconChanged() {
            root.poll();
        }
        function onStatusChanged() {
            root.poll();
        }
    }

    // Fallback for missed tray signals. The connections above drive updates;
    // polling only runs while the bar is visible and stops after 10 failed
    // polls, so a stopped fcitx5 does not keep spawning processes.
    Timer {
        interval: root.fcitxRunning ? 10000 : 3000
        running: root.conditionVisible && root._barRevealed && !root.pollingStopped
        repeat: true
        triggeredOnStart: true
        onTriggered: root.poll()
    }

    Component.onCompleted: {
        root.bindTrayItem();
        root.syncVisibility();
    }

    function poll() {
        Proc.runCommand("fcitx5Indicator.pollState", ["fcitx5-remote"], (stdout, exitCode) => root.applyState(stdout, exitCode), 40, 3000, root);

        Proc.runCommand("fcitx5Indicator.pollInputMethod", ["busctl", "--user", "--json=short", "call", "org.fcitx.Fcitx5", "/controller", "org.fcitx.Fcitx.Controller1", "CurrentInputMethodInfo"], (stdout, exitCode) => root.applyInputMethod(stdout, exitCode), 40, 3000, root);
    }

    function applyState(stdout, exitCode) {
        const state = parseInt((stdout || "").trim());
        if (exitCode !== 0 || !stdout || isNaN(state)) {
            markUnavailable();
            return;
        }
        root.fcitxRunning = true;
        root.fcitxState = state;
        root.failedPolls = 0;
        root.pollingStopped = false;
    }

    function markUnavailable() {
        root.fcitxRunning = false;
        root.fcitxState = 0;
        root.failedPolls++;
        if (root.failedPolls >= 10)
            root.pollingStopped = true;
    }

    function applyInputMethod(stdout, exitCode) {
        if (exitCode !== 0 || !stdout)
            return;
        try {
            // CurrentInputMethodInfo is a positional D-Bus tuple:
            // (uniqueName, name, nativeName, icon, label, languageCode, addon, configurable, layout, properties).
            // from https://github.com/fcitx/fcitx5/blob/master/src/modules/dbus/dbusmodule.cpp#L724-L733
            const im = JSON.parse(stdout).data;
            root.imUnique = im[0] || "";
            root.imLang = im[5] || "";
            if (root.imUnique === "rime") {
                // Rime handles both Chinese and English in one input method; CurrentInputMethodInfo cannot tell them apart, so query rime ascii_mode instead
                Proc.runCommand("fcitx5Indicator.pollRimeAscii", ["busctl", "--user", "call", "org.fcitx.Fcitx5", "/rime", "org.fcitx.Fcitx.Rime1", "IsAsciiMode"], (out, code) => root.applyRimeAscii(out, code), 40, 3000, root);
            } else {
                root.rimeAscii = false;
            }
        } catch (e) {
            // Keep the last known input method if the payload is malformed.
        }
    }

    function applyRimeAscii(stdout, exitCode) {
        if (exitCode !== 0 || !stdout)
            return;
        root.rimeAscii = /\btrue\b/.test(stdout);
    }

    popoutWidth: Theme.iconButtonSize * 8
    popoutHeight: 0

    popoutContent: Component {
        PopoutComponent {
            id: popRoot

            property var parentPopout: null
            property var groupNames: []
            property string activeGroup: ""
            property var groupItems: []
            property var catalog: ({})

            function refresh() {
                if (!Fcitx5Service.configurable)
                    return;
                Fcitx5Service.request("availableIMs", null, (result, error) => {
                    if (error || !result)
                        return;
                    const map = {};
                    for (const im of result.inputMethods)
                        map[im.uniqueName] = im;
                    popRoot.catalog = map;
                }, true);
                Fcitx5Service.request("getGroups", null, (result, error) => {
                    if (error || !result)
                        return;
                    popRoot.groupNames = result.groups;
                    popRoot.activeGroup = result.current;
                    popRoot.loadGroup(result.current);
                }, true);
            }

            function loadGroup(name) {
                Fcitx5Service.request("getGroup", {
                    "name": name
                }, (result, error) => {
                    if (error || !result)
                        return;
                    popRoot.groupItems = result.items;
                }, true);
            }

            function imName(unique) {
                return Fcitx5Service.displayName(catalog[unique]?.name, unique);
            }

            function selectIM(name) {
                Fcitx5Service.request("setCurrentIM", {
                    "name": name
                }, (result, error) => {
                    if (error)
                        return;
                    Fcitx5Service.currentIM = name;
                    popRoot.closePopout?.();
                });
            }

            function selectGroup(name) {
                if (name === popRoot.activeGroup)
                    return;
                Fcitx5Service.request("switchGroup", {
                    "name": name
                }, (result, error) => {
                    if (error)
                        return;
                    popRoot.refresh();
                    Fcitx5Service.resolve();
                });
            }

            // fcitx5 only exports its status area actions (e.g. schema switches) in the tray menu, after the IMs and before
            // the fixed Restart / Settings / Exit entries.
            readonly property var menuEntries: menuOpener.children ? menuOpener.children.values : []
            readonly property var actionEntries: menuEntries.slice(0, Math.max(0, menuEntries.length - 3)).filter(entry => !entry.isSeparator && !entry.hasChildren && entry.buttonType !== 2)

            Component.onCompleted: refresh()

            Connections {
                target: popRoot.parentPopout
                ignoreUnknownSignals: true
                function onOpened() {
                    popRoot.refresh();
                }
            }

            QsMenuOpener {
                id: menuOpener

                menu: (popRoot.parentPopout?.shouldBeVisible ?? false) ? (Fcitx5Service.fcitxItem?.menu ?? null) : null
            }

            Column {
                id: contentColumn

                width: parent.width
                spacing: PopoutMetrics.contentGap

                DDropdown {
                    width: parent.width
                    dropdownWidth: width
                    visible: popRoot.groupNames.length > 1
                    options: popRoot.groupNames
                    optionValues: popRoot.groupNames
                    currentValue: popRoot.activeGroup
                    Accessible.name: I18n.tr("Group", "fcitx5 input method group")
                    onValueChanged: value => popRoot.selectGroup(value)
                }

                Column {
                    id: imList

                    width: parent.width
                    spacing: Theme.groupedListGap

                    Repeater {
                        id: imRepeater

                        model: popRoot.groupItems

                        DListItem {
                            required property var modelData
                            required property int index

                            width: imList.width
                            isSelected: modelData.name === Fcitx5Service.currentIM
                            firstInGroup: index === 0
                            lastInGroup: index === imRepeater.count - 1
                            Accessible.name: popRoot.imName(modelData.name)
                            onClicked: popRoot.selectIM(modelData.name)

                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Theme.spacingL
                                anchors.rightMargin: Theme.spacingL
                                anchors.verticalCenter: parent.verticalCenter
                                text: popRoot.imName(parent.modelData.name)
                                font.pixelSize: Theme.fontSizeMedium
                                color: parent.contentColor
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                Column {
                    id: actionList

                    width: parent.width
                    visible: popRoot.actionEntries.length > 0
                    spacing: Theme.groupedListGap

                    Repeater {
                        id: actionRepeater

                        model: popRoot.actionEntries

                        DListItem {
                            required property var modelData
                            required property int index

                            width: actionList.width
                            enabled: modelData.enabled
                            isSelected: modelData.buttonType !== 0 && modelData.checkState === 2
                            firstInGroup: index === 0
                            lastInGroup: index === actionRepeater.count - 1
                            Accessible.name: modelData.text
                            onClicked: modelData.triggered()

                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: Theme.spacingL
                                anchors.rightMargin: Theme.spacingL
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.text
                                font.pixelSize: Theme.fontSizeMedium
                                color: parent.contentColor
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                DListItem {
                    width: parent.width
                    visible: Fcitx5Service.configurable
                    Accessible.name: I18n.tr("Input method settings", "button in the input method bar popout")
                    onClicked: {
                        popRoot.closePopout?.();
                        PopoutService.openSettingsWithTab("fcitx5");
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingL
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingS

                        DIcon {
                            name: "settings"
                            size: Theme.iconSizeSmall
                            color: parent.parent.contentColor
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: I18n.tr("Input method settings", "button in the input method bar popout")
                            font.pixelSize: Theme.fontSizeMedium
                            color: parent.parent.contentColor
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }
    }

    property Component indicatorPill: Component {
        DIcon {
            name: root.iconName
            size: root.glyphSize
            color: root.stateColor
        }
    }

    horizontalBarPill: indicatorPill
    verticalBarPill: indicatorPill
}
