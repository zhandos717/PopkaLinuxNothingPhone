// «Настройки» → Экран: яркость и автояркость, гашение экрана, AOD. На Nothing Phone (1) своего драйвера экрана нет
// (naomiDisplay.renderSize пустой): частоту 60 / 90 / 120 Гц выбирает eglfs_kms при запуске оболочки, разрешение —
// справкой. Выбор разрешения 720p / 1080p показывается только там, где драйвер есть (Pixel).
// С AOD гашение уводит в AOD — та же полоса называется «AOD через»; это и автоблокировка.
import QtQuick
import Naomi.Ui

SetPage {
    id: page
    readonly property var timeouts: [10, 30, 60, 300, 600, 0]   // с; 0 — не гасить (30 с вместо 3 мин — просьба владельца, 2 декабря 2026)
    property var sys
    readonly property bool driver: naomiDisplay.renderSize.width > 0     // свой драйвер экрана: разрешение можно менять
    readonly property int pixels: driver ? naomiDisplay.renderSize.width : sys.screen.width
    readonly property bool full: naomiDisplay.renderSize.width >= naomiDisplay.panelSize.width
    title: Lang.t("Экран", "Display")
    note: Math.round(naomiDisplay.refreshHz) + Lang.t(" Гц", " Hz") + (pixels > 0 ? " · " + pixels + "p" : "")

    SetFat {
        icon: "light_mode"
        label: Lang.t("Яркость", "Brightness")
        note: Math.round(naomiPower.brightness * 100) + "%"
        value: naomiPower.brightness
        onMoved: (v) => naomiPower.brightness = v
    }
    Item { width: 1; height: 10 }
    SetSwitchRow {
        title: Lang.t("Автояркость", "Auto brightness")
        sub: !naomiPower.autoBrightness ? "" : naomiPower.ambientLux >= 0 ? Lang.t("вокруг ", "ambient ") + naomiPower.ambientLux + Lang.t(" лк", " lx") : ""
        on: naomiPower.autoBrightness
        onToggled: naomiPower.autoBrightness = !naomiPower.autoBrightness
    }
    SetChoice {   // 720 — дисплей растягивает на панель; смена — перезапуск оболочки (≈ 2 с)
        visible: page.driver
        title: Lang.t("Разрешение", "Resolution")
        note: Lang.t("смена перезапустит оболочку", "changing it restarts the shell")
        options: ["720p", "1080p"]
        current: page.full ? 1 : 0
        onPicked: (i) => { if ((i === 1) !== page.full) naomiDisplay.setRenderWidth(i === 1 ? 1080 : 720) }
    }
    SetChoice {   // режим панели для eglfs_kms; смена — перезапуск оболочки (≈ 2 с)
        visible: !page.driver
        title: Lang.t("Частота", "Refresh rate")
        note: Lang.t("смена перезапустит оболочку", "changing it restarts the shell")
        options: Lang.en ? ["60 Hz", "90 Hz", "120 Hz"] : ["60 Гц", "90 Гц", "120 Гц"]
        current: [60, 90, 120].indexOf(naomiDisplay.panelHz)
        onPicked: (i) => naomiDisplay.setPanelHz([60, 90, 120][i])
    }
    SetInfo {
        visible: !page.driver
        key: Lang.t("Панель", "Panel")
        value: (page.sys.screen.width > 0 ? page.sys.screen.width + " × " + page.sys.screen.height + " · " : "")
               + Math.round(naomiDisplay.refreshHz) + Lang.t(" Гц", " Hz")
    }
    SetChoice {
        title: naomiPower.aod ? Lang.t("AOD через", "AOD after") : Lang.t("Гасить экран", "Screen timeout")
        options: Lang.en ? ["10 s", "30 s", "1 m", "5 m", "10 m", "never"] : ["10 с", "30 с", "1 м", "5 м", "10 м", "нет"]
        current: page.timeouts.indexOf(naomiPower.screenTimeout)
        onPicked: (i) => naomiPower.screenTimeout = page.timeouts[i]
    }
    SetChoice {   // вкл — через 20 минут без движения панель уходит в малое питание; «без экономии» — не уходит
        title: "Always On"
        options: Lang.en ? ["off", "on", "full power"] : ["выкл", "вкл", "без экономии"]
        current: !naomiPower.aod ? 0 : naomiPower.aodDeep ? 1 : 2
        onPicked: (i) => {
            if (i === 0) { naomiPower.aod = false; return }
            naomiPower.aodDeep = i === 1
            naomiPower.aod = true
        }
    }
}
