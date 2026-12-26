# Fcitx5 Indicator

An indicator that shows the active Fcitx5 input method as a Material Symbols language icon in DankBar.

## Requirements

* Dux Shell (DMS) ≥ 2.0
* `fcitx5` (provides `fcitx5-remote`)
* `busctl` (systemd)

The plugin runs `StartupCheck.qml` before it is enabled and refuses to load if either tool is missing.

The pill hides itself while the **inlineKeyboard** plugin's on-screen keyboard is open and reappears when it closes.

## Installation

Copy or symlink this directory into the DMS plugin directory:

```bash
# create a symlink
ln -s "$PWD" ~/.config/dms/plugins/fcitx5Indicator
# or just
cp "$PWD" ~/.config/dms/plugins/fcitx5Indicator
```

Then:

1. Settings → Plugins → Scan for Plugins
2. Enable **Fcitx5 Indicator** and change the icon size if you want
3. Settings → DankBar → Add widget → **Fcitx5 Indicator** 

## How it works

The widget polls `fcitx5-remote` for the active/inactive state and `org.fcitx.Fcitx.Controller1.CurrentInputMethodInfo` for the current input method's unique name and language code.

When the active input method is Rime (`rime`), the widget also queries `org.fcitx.Fcitx.Rime1.IsAsciiMode` on `/rime`, so the icon follows Rime's own Chinese/English mode: Chinese shows `language_pinyin`, English (Rime's ASCII mode) shows `language_us`. This supports a single-IM setup where Rime handles both languages and Ctrl+Space toggles Rime's `ascii_mode` instead of switching Fcitx input methods. The icon is tinted with the primary color in Chinese mode and the muted color in English mode.

Updates normally arrive through Fcitx's tray item ( `NewIcon` / `NewToolTip` ), so switching input methods or toggling Rime's ASCII mode is immediate. A slow fallback poll (10 s while fcitx5 is running, 3 s while it is not responding) covers missed signals. After 10 consecutive failures — for example when fcitx5 is not running — polling stops and the widget shows `language` .

### Popout menu

Clicking the widget opens a popout menu ported from DMS's built-in input method widget:

* Input method group selector (only shown when more than one group exists)
* Input methods in the current group
* Fcitx5 status area actions (for example Rime schema switches such as `¥→$`, `简→繁`, `💀→😄`, `半角→全角`, `正常→单字`)
* An **Input method settings** button that opens the Fcitx5 tab in DMS settings

### Icon mapping

| Detected | Icon |
| --- | --- |
| Chinese pinyin / shuangpin | `language_chinese_pinyin` |
| Chinese wubi | `language_chinese_wubi` |
| Chinese cangjie | `language_chinese_cangjie` |
| Chinese dayi | `language_chinese_dayi` |
| Chinese not detected | `language_pinyin` |
| Rime in Chinese mode | `language_pinyin` |
| Rime in ASCII mode | `language_us` |
| array | `language_chinese_array` |
| quick | `language_chinese_quick` |
| English (US) | `language_us` |
| English (US Dvorak) | `language_us_dvorak` |
| English (US Colemak) | `language_us_colemak` |
| English (UK) | `language_gb_english` |
| English (international layout) | `language_international` |
| Spanish | `language_spanish` |
| French | `language_french` |
| Japanese | `language_japanese_kana` |
| Korean | `language_korean_latin` |
| Any other known language | `language_international` |
| fcitx5 not running | `language` |
| Unknown / empty | `language` |

## Settings

| Key | Default | Description |
| --- | --- | --- |
| `iconScale` | `100` | Icon size as a percentage of the bar's default icon size (50–200) |

## Hiding Fcitx's tray icon

Add `DMS_HIDE_TRAYIDS=Fcitx` to your environment variables.

The variable is **overwritten** , not appended: to hide several items use
`DMS_HIDE_TRAYIDS=Fcitx,OtherId` .

[Reference](https://duxlabs.dev/docs/dms/advanced-configuration#dms_hide_trayids)

## License

MIT — see [LICENSE](LICENSE).
