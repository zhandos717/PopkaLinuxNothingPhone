// «Настройки». Вид выбран владельцем из десяти макетов 1 декабря 2026 (docs/mockups/settings-mockups.html,
// docs/SETTINGS.md): сверху панель «для вида» (тема «Витрина» — спина телефона со сносками, тема «Кольца» — три
// кольца), снизу, под большим пальцем, — девять разделов. Тему и цвет акцента выбирают в разделе «Темы» (Theme.look).
//
// Три уровня: главная → раздел (section: net, display, sound, themes, desk, browser, battery, system, about) → экран внутри
// «Сети» (sub: wifi, bluetooth) или «Батареи» (sub: protect, health, limits), «Тем» (sub: wall — подгонка обоев). Переходы вбок — Naomi.Ui Axis: secAx между главной и разделом, subAx между «Сетью»
// и её экраном. «Назад» (back()) — лист Wi-Fi/Bluetooth, потом экран, потом раздел, потом выход из «Настроек»
// (это решает оболочка). Жест «назад» оболочки ведёт закрытие пальцем: backKind() / backBegin / backMove / backEnd.
// Из шторки приходят старые имена: openSection("wifi" | "bluetooth" | "screens").
//
// Данные: органы — naomiPhone (служба naomid), naomiPower, naomiDisplay; справка — naomiSystem (system_stats.h),
// страница просит замер раз в 5 с, и только когда всё стоит и на экране то, что его показывает (главная, «Экран», «Батарея»,
// «Система», «О телефоне»). Опрос в начале перехода стоил пропущенных кадров (docs/SMOOTH.md).
// Страница живёт всё время (ShellView, settingsLoader): закрыли — спрятана; открыли с главного экрана — с главной
// страницы (ShellView.openApp сбрасывает раздел).
// Все разделы созданы заранее и только показываются: при открытии ничего не собирается.
import QtQuick
import Naomi.Ui

Item {
    id: root
    property bool open                  // «Настройки» открыты в оболочке (и пока уходят)
    property bool still                 // открыты, и переход оболочки закончился
    property bool hudOn
    signal hudToggled()
    property real keyboardHeight: 0     // сколько снизу закрывает клавиатура оболочки, точки

    property string section: ""         // раздел; "" — главная
    property string sub: ""             // экран внутри «Сети»: "wifi", "bluetooth"; внутри «Батареи»: "protect", "health", "limits"
    property string shown: ""           // раздел на экране: остаётся, пока он уходит обратно
    property string shownSub: ""
    // «Что нового» и «Известия» лежат внутри «Обновлений»: «назад» из них ведёт туда, а не в «Систему»
    readonly property bool updChild: sub === "updlist" || sub === "updnews"
    property bool instant: false        // смена без перехода (страница спрятана)
    onSectionChanged: {
        if (section !== "") shown = section
        if (instant) { secAx.jump(section !== "" ? 1 : 0); if (section === "") shown = "" }
        else if (section !== "") secAx.goTo(1, 300, false)
        else secAx.goTo(0, 260, true)
    }
    onSubChanged: {
        if (sub !== "") shownSub = sub
        if (instant) { subAx.jump(sub !== "" ? 1 : 0); if (sub === "") shownSub = "" }
        else if (sub !== "") subAx.goTo(1, 300, false)
        else subAx.goTo(0, 260, true)
    }
    // открыть раздел (из шторки): на экране — переходом, спрятанной — сразу (её саму откроет переход оболочки)
    function openSection(s, animated) {
        const deep = s === "wifi" || s === "bluetooth"
        instant = true
        sub = deep ? s : ""
        instant = !animated
        section = deep ? "net" : s === "screens" ? "desk" : s
        instant = false
    }

    Axis { id: secAx; dir: -1; shift: 28; onSettled: (at) => { if (at === 0) root.shown = "" } }       // 0 — главная, 1 — раздел
    Axis { id: subAx; dir: -1; shift: 28; onSettled: (at) => { if (at === 0) root.shownSub = "" } }    // 0 — «Сеть», 1 — её экран

    // для жеста «назад» оболочки: что закроет «назад» — лист, страницу или ничего (тогда — программу)
    property var dragAx: secAx
    function backKind() {
        return wifiPage.sheetMode !== "" || btPage.sheetMode !== "" ? "sheet" : sub !== "" || section !== "" ? "page" : ""
    }
    function backBegin() { dragAx = sub !== "" ? subAx : secAx; dragAx.dragBegin() }
    function backMove(dx) { dragAx.dragMove(-dx) }
    function backEnd(vx) {
        if (dragAx.decide(-vx) !== 0) dragAx.goTo(1, 160, false)
        else if (dragAx === subAx) sub = updChild ? "update" : ""
        else section = ""
    }
    function back() {
        if (wifiPage.back() || btPage.back())
            return true
        if (sub !== "") { sub = updChild ? "update" : ""; return true }
        if (section === "")
            return false
        section = ""
        return true
    }

    // Чтобы числа на главной не менялись на глазах сразу после открытия (замечание владельца, 2 декабря 2026):
    // замер просим в момент, когда «Настройки» начинают открываться, — ответ приходит, пока страница ещё
    // проявляется; и один раз при создании страницы, чтобы к первому открытию данные уже были. Дальше — раз в 5 с,
    // без замера «на старте». На панели — только спокойные числа: градусы целые, сигнал Wi-Fi десятками, у батареи —
    // состояние словом, а не ток (ток прыгает каждую секунду; он есть в разделе «Батарея»).
    onOpenChanged: if (open) naomiSystem.refresh()
    Component.onCompleted: naomiSystem.refresh()
    Timer {
        interval: 5000
        repeat: true
        running: root.still && secAx.atRest && subAx.atRest && root.sub === "" && root.visible && naomiPower.displayOn
                 && ["", "display", "battery", "system", "about"].includes(root.section)
        onTriggered: naomiSystem.refresh()   // замер — в фоне, ответ — onSampled ниже
    }
    Connections {
        target: naomiSystem
        function onSampled(data) { root.sys = data }
    }
    property var sys: ({ memUsed: 0, memTotal: 0, cpuLoad: -1, cores: 0, freqs: [], gpuMhz: 0, model: "", soc: "", os: "", kernel: "",
                         battery: { present: false }, cpuC: -1, skinC: -1, screen: { width: 0, height: 0, hz: 0 },
                         wifi: { ssid: "", signal: 0 }, cell: { state: "unknown", operator: "", signal: 0 } })
    // числа по-русски: десятичная запятая
    function num(v, digits) { return Lang.num(v, digits) }

    // --- главная: разделы и их состояние одним словом -------------------------------------------------------
    readonly property bool rings: Theme.look.settings === "rings"
    readonly property var cats: [
        { id: "net", icon: "wifi", title: Lang.t("Сеть", "Network") },
        { id: "display", icon: "light_mode", title: Lang.t("Экран", "Display") },
        { id: "sound", icon: "volume_up", title: Lang.t("Звук", "Sound") },
        { id: "themes", icon: "contrast", title: Lang.t("Темы", "Themes") },
        { id: "desk", icon: "desktop_windows", title: Lang.t("Рабочий стол", "Desktop") },
        { id: "browser", icon: "language", title: Lang.t("Браузер", "Browser") },
        { id: "battery", icon: "battery_5_bar", title: Lang.t("Батарея", "Battery") },
        { id: "glyph", icon: "flare", title: Lang.t("Глиф", "Glyph") },
        { id: "system", icon: "memory", title: Lang.t("Система", "System") },
        { id: "about", icon: "smartphone", title: Lang.t("О телефоне", "About phone") }
    ]
    readonly property var deskLive: naomiStream.screens.filter(s => s.state === "desk")
    // ширина картинки в пикселях: у своего драйвера экрана — его, иначе — панели из замера
    readonly property int screenPixels: naomiDisplay.renderSize.width > 0 ? naomiDisplay.renderSize.width : sys.screen.width
    readonly property int memPercent: sys.memTotal > 0 ? Math.round(100 * sys.memUsed / sys.memTotal) : 0
    function catValue(id) {
        switch (id) {
        case "net": return naomiPhone.wifi.state === "connected" ? naomiPhone.wifi.ssid : Theme.wifiLabel(naomiPhone.wifi)
        case "display": return Math.round(naomiDisplay.refreshHz) + Lang.t(" гц", " hz")
        case "sound": return naomiPhone.audio.muted ? Lang.t("без звука", "muted") : naomiPhone.audio.volume + "%"
        case "themes": return (rings ? Lang.t("кольца", "rings") : Lang.t("витрина", "showcase")) + (naomiWallpaper.current.toString() !== "" ? Lang.t(" · обои", " · wallpaper") : "")
        case "desk": return !naomiStream.enabled ? Lang.t("выкл", "off") : deskLive.length ? Lang.t("экранов: ", "screens: ") + deskLive.length : Lang.t("ждёт экран", "waiting for a screen")
        case "browser": return naomiWeb.shield ? Lang.t("без рекламы", "ads blocked") : Lang.t("с рекламой", "ads shown")
        case "glyph": return !naomiPhone.glyph.available ? Lang.t("нет", "none") : !naomiPhone.glyph.enabled ? Lang.t("выкл", "off") : Lang.t("вкл", "on")
        case "battery": return sys.battery.present ? sys.battery.percent + "%" : "…"
        case "system": return naomiPhone.update.state === "reboot" ? Lang.t("перезагрузка", "reboot")
                            : naomiPhone.update.count > 0 ? Lang.t("обновлений: ", "updates: ") + naomiPhone.update.count
                            : sys.memTotal > 0 ? Lang.t("память ", "memory ") + memPercent + "%" : "…"
        }
        return ""
    }
    function catLit(id) {
        return id === "net" ? naomiPhone.wifi.state === "connected"
             : id === "desk" ? naomiStream.enabled && deskLive.length > 0
             : id === "system" ? naomiPhone.update.state === "reboot" || naomiPhone.update.count > 0
             : id === "battery" ? sys.battery.present && sys.battery.status === "charging"
             : false
    }

    Rectangle { anchors.fill: parent; color: Theme.canvas }

    Scroll {
        id: mainScroll
        width: parent.width
        height: parent.height - Theme.statusBarHeight
        y: Theme.statusBarHeight
        x: secAx.oldDelta
        opacity: secAx.oldAlpha
        visible: secAx.oldAlpha > 0
        contentHeight: Math.max(height, mainLoader.y + mainLoader.height + 28)
        // название — на той же высоте, что у разделов и галереи (Theme.headTop; просьба владельца 2 декабря 2026)
        SetHead {
            id: mainHead
            x: Theme.pageMargin
            y: Theme.headTop
            width: root.width - 2 * Theme.pageMargin
            title: root.rings ? Lang.t("Настройки", "Settings") : root.sys.model || Lang.t("Настройки", "Settings")
            note: root.rings ? "" : root.sys.os
        }
        Loader {   // тема главного экрана; смена темы собирает его заново — один раз, в «Темах», не на глазах
            id: mainLoader
            x: Theme.pageMargin
            width: root.width - 2 * Theme.pageMargin
            y: Math.max(mainHead.y + mainHead.height + 12, mainScroll.height - height - 28)   // список прижат к низу — под палец
            sourceComponent: root.rings ? ringsMain : showcaseMain
        }
    }

    Component {
        id: showcaseMain
        Column {
            width: parent ? parent.width : 0
            SetHeroPhone {
                x: -Theme.pageMargin
                width: root.width
                wifiValue: naomiPhone.wifi.state === "connected" ? naomiPhone.wifi.ssid : Theme.wifiLabel(naomiPhone.wifi)
                wifiLabel: root.sys.wifi.ssid !== "" ? "wi-fi · " + 10 * Math.round(root.sys.wifi.signal / 10) + "%" : "wi-fi"
                heatValue: root.sys.cpuC < 0 ? "…" : Math.round(root.sys.cpuC) + "°"
                screenValue: Math.round(naomiDisplay.refreshHz) + Lang.t(" Гц", " Hz")
                screenLabel: root.screenPixels > 0 ? Lang.t("экран · ", "display · ") + root.screenPixels + "p" : Lang.t("экран", "display")
                chargeValue: root.sys.battery.present ? root.sys.battery.percent + "%" : "…"
                chargeLabel: root.sys.battery.present
                             ? Lang.t("батарея · ", "") + (({   // по-английски слово состояния длиннее: без «battery · », иначе наезжает на рисунок charging: Lang.t("заряжается", "charging"), discharging: Lang.t("разряд", "discharging"), full: Lang.t("заряжена", "full"),
                                                  idle: Lang.t("не заряжается", "not charging") })[root.sys.battery.status] ?? "")
                             : Lang.t("батарея", "battery")
                charge: root.sys.battery.present ? root.sys.battery.percent / 100 : 0
            }
            Repeater {
                model: root.cats
                delegate: SetRow {
                    required property var modelData
                    icon: modelData.icon
                    title: modelData.title
                    value: root.catValue(modelData.id)
                    lit: root.catLit(modelData.id)
                    onOpened: root.section = modelData.id
                }
            }
        }
    }

    Component {
        id: ringsMain
        Column {
            id: rm
            width: parent ? parent.width : 0
            SetHeroRings {
                width: parent.width
                battery: root.sys.battery.present ? root.sys.battery.percent / 100 : 0
                batteryText: root.sys.battery.present ? root.sys.battery.percent + "%" : "…"
                memory: root.memPercent / 100
                memoryText: root.sys.memTotal > 0 ? root.memPercent + "%" : "…"
                heat: root.sys.cpuC < 0 ? 0 : root.sys.cpuC / 80
                heatText: root.sys.cpuC < 0 ? "…" : Math.round(root.sys.cpuC) + "°"
            }
            Repeater {
                model: Math.ceil(root.cats.length / 3)   // плашки по три раздела
                delegate: Item {
                    id: grp
                    required property int index
                    width: rm.width
                    height: card.height + 10
                    Rectangle {
                        id: card
                        y: 10
                        width: parent.width
                        height: 3 * 56 + 4
                        radius: 24
                        color: Theme.surface
                        Column {
                            x: 18; y: 2
                            width: parent.width - 36
                            Repeater {
                                model: root.cats.slice(grp.index * 3, grp.index * 3 + 3)
                                delegate: SetRow {
                                    required property var modelData
                                    required property int index
                                    card: true
                                    line: index > 0
                                    height: 56
                                    icon: modelData.icon
                                    title: modelData.title
                                    value: root.catValue(modelData.id)
                                    onOpened: root.section = modelData.id
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // --- разделы: созданы заранее, показывается один ---------------------------------------------------------
    Item {
        anchors.fill: parent
        transform: Translate { x: secAx.newDelta + subAx.oldDelta }
        opacity: secAx.newAlpha * subAx.oldAlpha
        visible: opacity > 0
        SetNetPage {
            anchors.fill: parent
            visible: root.shown === "net"
            onBackRequested: root.back()
            onWifiRequested: root.sub = "wifi"
            onBluetoothRequested: root.sub = "bluetooth"
        }
        SetDisplayPage { anchors.fill: parent; visible: root.shown === "display"; sys: root.sys; onBackRequested: root.back() }
        SetSoundPage { anchors.fill: parent; visible: root.shown === "sound"; onBackRequested: root.back() }
        SetThemesPage {
            anchors.fill: parent
            visible: root.shown === "themes"
            onBackRequested: root.back()
            onWallRequested: (file) => { wallPage.file = file; root.sub = "wall" }
        }
        ScreensPage {
            anchors.fill: parent
            visible: root.shown === "desk"
            active: root.open && root.section === "desk"
            inUse: root.shown === "desk"
            onBackRequested: root.back()
        }
        SetBrowserPage { anchors.fill: parent; visible: root.shown === "browser"; onBackRequested: root.back() }
        SetGlyphPage { anchors.fill: parent; visible: root.shown === "glyph"; onBackRequested: root.back() }
        SetBatteryPage {
            anchors.fill: parent
            visible: root.shown === "battery"
            sys: root.sys
            onBackRequested: root.back()
            onProtectRequested: root.sub = "protect"
            onHealthRequested: root.sub = "health"
            onLimitsRequested: root.sub = "limits"
        }
        SetSystemPage {
            anchors.fill: parent
            visible: root.shown === "system"
            sys: root.sys
            hudOn: root.hudOn
            onHudToggled: root.hudToggled()
            onUpdateRequested: root.sub = "update"
            onLangRequested: root.sub = "lang"
            onBackRequested: root.back()
        }
        SetAboutPage { anchors.fill: parent; visible: root.shown === "about"; sys: root.sys; onBackRequested: root.back() }
    }

    WifiPage {
        id: wifiPage
        width: parent.width
        height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "wifi"
        active: root.open && root.sub === "wifi"
        inUse: root.shownSub === "wifi"
        keyboardHeight: root.keyboardHeight
        onBackRequested: root.back()
    }
    BluetoothPage {
        id: btPage
        width: parent.width
        height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "bluetooth"
        active: root.open && root.sub === "bluetooth"
        inUse: root.shownSub === "bluetooth"
        onBackRequested: root.back()
    }
    // экраны внутри «Батареи»: защита, здоровье, свой коридор
    SetChargeProtectPage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "protect"
        onBackRequested: root.back()
    }
    SetBatteryHealthPage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "health"
        onBackRequested: root.back()
    }
    SetChargeLimitsPage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "limits"
        onBackRequested: root.back()
    }
    // экран внутри «Тем»: подгонка обоев главного экрана (на весь экран, под строкой состояния тоже)
    SetWallPage {
        id: wallPage
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "wall"
        active: root.open && root.sub === "wall"
        onBackRequested: root.back()
    }
    // экран внутри «Системы»: язык оболочки
    SetLangPage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "lang"
        onBackRequested: root.back()
    }
    // экраны внутри «Системы»: обновления, их список и известия
    SetUpdatePage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && root.shownSub === "update"
        onBackRequested: root.back()
        onListRequested: root.sub = "updlist"
        onNewsRequested: root.sub = "updnews"
    }
    SetUpdateListPage {
        width: parent.width; height: parent.height
        x: subAx.newDelta
        opacity: subAx.newAlpha
        visible: subAx.newAlpha > 0 && (root.shownSub === "updlist" || root.shownSub === "updnews")
        mode: root.shownSub === "updnews" ? "news" : "list"
        onBackRequested: root.back()
    }
}
