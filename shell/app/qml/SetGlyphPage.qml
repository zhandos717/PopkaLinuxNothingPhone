// «Настройки» → Глиф (naomid, объект Glyph): сверху спина телефона только для вида — включённые зоны янтарные,
// раскрытая — толще. Ниже список зон: касание строки раскрывает её на месте (режим, яркость) и мигает зоной на телефоне.
import QtQuick
import QtQuick.Shapes
import QtCore
import Naomi.Ui

SetPage {
    id: page
    readonly property var g: naomiPhone.glyph
    property string zone: ""
    readonly property var modes: ["off", "on", "charge"]
    readonly property var names: ({
        camera: Lang.t("Камера", "Camera"), diagonal: Lang.t("Диагональ", "Diagonal"), ring: Lang.t("Кольцо", "Ring"),
        strip: Lang.t("Полоса", "Strip"), dot: Lang.t("Точка", "Dot")
    })
    function zoneOf(name) { return (g.zones && g.zones[name]) ? g.zones[name] : { mode: "off", brightness: 42 } }
    function lit(name) { return g.enabled && zoneOf(name).mode !== "off" }
    function pick(name) { zone = zone === name ? "" : name; if (zone !== "") g.call("Flash", [name]) }
    function apply(name, mode, brightness) { g.call("SetZone", [name, mode, brightness]) }
    readonly property var order: ["camera", "diagonal", "dot", "ring", "strip"]
    readonly property var icons: ({ camera: "photo_camera", diagonal: "north_east", dot: "fiber_manual_record",
                                    ring: "radio_button_unchecked", strip: "battery_charging_full" })
    readonly property var modeNames: [Lang.t("выкл", "off"), Lang.t("горит", "on"), Lang.t("зарядка", "charging")]

    title: Lang.t("Глиф", "Glyph")
    note: !g.available ? Lang.t("чип подсветки не найден", "glyph chip not found")
                       : !g.enabled ? Lang.t("выключен", "off")
                       : g.plugged ? Lang.t("на зарядке", "charging")
                       : order.filter(n => zoneOf(n).mode !== "off").length + Lang.t(" из 5 включено", " of 5 on")

    SetSwitchRow {
        title: Lang.t("Подсветка", "Lights")
        on: page.g.enabled
        onToggled: page.g.call("SetEnabled", [!page.g.enabled])
    }

    Item {   // спина Nothing Phone (1) по чертежу: поле 240×496 (четверть пикселей чертежа), ужато до высоты блока
        id: back
        width: parent.width
        height: 210
        opacity: page.g.enabled ? 1 : 0.4

        component Stroke: ShapePath {
            property bool sel
            property bool on
            strokeColor: on ? Theme.amber : Theme.dim
            strokeWidth: sel ? 9 : 6
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
        }

        Item {
            id: art
            width: 240; height: 496
            scale: back.height / height
            transformOrigin: Item.TopLeft
            x: (back.width - width * scale) / 2

            Rectangle {   // корпус
                x: 4; y: 3; width: 232; height: 491
                radius: 24
                color: "#0c0c0b"
                border.color: "#34322d"; border.width: 1.5
            }
            Rectangle { x: 28; y: 26; width: 36; height: 36; radius: 18; color: "#1d1c1a" }   // объективы
            Rectangle { x: 28; y: 73; width: 36; height: 36; radius: 18; color: "#1d1c1a" }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                Stroke {   // камера: овал вокруг двух объективов
                    sel: page.zone === "camera"; on: page.lit("camera")
                    startX: 72; startY: 43
                    PathArc { x: 16; y: 43; radiusX: 28; radiusY: 28; direction: PathArc.Counterclockwise }
                    PathLine { x: 16; y: 87 }
                    PathArc { x: 72; y: 87; radiusX: 28; radiusY: 28; direction: PathArc.Counterclockwise }
                    PathLine { x: 72; y: 43 }
                }
                Stroke {   // диагональ
                    sel: page.zone === "diagonal"; on: page.lit("diagonal")
                    startX: 162; startY: 85
                    PathLine { x: 206; y: 31 }
                }
                Stroke {   // кольцо: слева прямая, сверху и снизу дуги, справа короткая прямая; разрыв справа сверху
                    sel: page.zone === "ring"; on: page.lit("ring")
                    startX: 220; startY: 167
                    PathArc { x: 14; y: 172; radiusX: 128; radiusY: 128; direction: PathArc.Counterclockwise }
                    PathLine { x: 14; y: 322 }
                    PathArc { x: 222; y: 317; radiusX: 126; radiusY: 126; direction: PathArc.Counterclockwise }
                    PathLine { x: 222; y: 251 }
                }
                Stroke {   // нижняя полоса и точка под ней
                    sel: page.zone === "strip"; on: page.lit("strip")
                    startX: 120; startY: 401
                    PathLine { x: 120; y: 455 }
                    PathMove { x: 120; y: 471 }
                    PathLine { x: 120; y: 471.5 }
                }
            }
            Rectangle {   // красная точка справа от низа диагонали
                x: 211 - width / 2; y: 84 - height / 2
                width: page.zone === "dot" ? 12 : 9; height: width; radius: width / 2
                color: "#e0483e"
                opacity: page.lit("dot") ? 1 : 0.45
            }

        }
    }

    Item { width: 1; height: 12 }

    Repeater {
        model: page.order
        Column {
            id: zr
            required property string modelData
            readonly property bool open: page.zone === modelData
            readonly property var cfg: page.zoneOf(modelData)
            width: parent ? parent.width : 0
            SetRow {
                width: parent.width
                icon: page.icons[zr.modelData]
                title: page.names[zr.modelData]
                value: page.modeNames[Math.max(0, page.modes.indexOf(zr.cfg.mode))]
                       + (zr.cfg.mode !== "off" ? " · " + zr.cfg.brightness + "%" : "")
                lit: page.lit(zr.modelData)
                chevron: false
                onOpened: page.pick(zr.modelData)
            }
            Column {
                visible: zr.open
                width: parent.width
                spacing: 10
                topPadding: 6
                bottomPadding: 14
                SetChoice {
                    width: parent.width
                    note: zr.modelData === "strip" ? Lang.t("на зарядке заполняется снизу вверх", "fills bottom to top while charging")
                                                   : Lang.t("на зарядке плавно дышит", "breathes while charging")
                    options: [Lang.t("Выкл", "Off"), Lang.t("Горит", "On"), Lang.t("Зарядка", "Charging")]
                    current: page.modes.indexOf(zr.cfg.mode)
                    faded: !page.g.enabled
                    onPicked: (i) => page.apply(zr.modelData, page.modes[i], zr.cfg.brightness)
                }
                SetFat {
                    width: parent.width
                    visible: zr.cfg.mode !== "off"
                    icon: "flare"
                    label: Lang.t("Яркость", "Brightness")
                    note: zr.cfg.brightness + "%"
                    value: zr.cfg.brightness / 100
                    onMoved: (v) => {
                        page.apply(zr.modelData, zr.cfg.mode, Math.max(1, Math.round(v * 100)))
                        flash.restart()
                    }
                }
            }
        }
    }
    Timer { id: flash; interval: 300; onTriggered: if (page.zone !== "") page.g.call("Flash", [page.zone]) }

    Settings {   // те же ключи читает CameraRing.qml
        id: ringCfg
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/naomi/camera-ring.ini"
        category: "cameraRing"
        property bool onCharge: true
        property bool onNotify: true
    }
    Item { width: 1; height: 24 }
    SetSwitchRow {
        title: Lang.t("Кольцо у камеры: зарядка", "Camera ring: charging")
        sub: Lang.t("светится вокруг фронтальной камеры", "glows around the front camera")
        on: ringCfg.onCharge
        onToggled: ringCfg.onCharge = !ringCfg.onCharge
    }
    SetSwitchRow {
        title: Lang.t("Кольцо у камеры: уведомления", "Camera ring: notifications")
        sub: naomiNotify.unread > 0 ? Lang.t("непрочитанных: ", "unread: ") + naomiNotify.unread
                                    : Lang.t("пульсирует, пока не включите экран", "pulses until you turn the screen on")
        on: ringCfg.onNotify
        onToggled: ringCfg.onNotify = !ringCfg.onNotify
    }
    SetRow {
        width: parent.width
        icon: "open_with"
        title: Lang.t("Подогнать кольцо к камере", "Fit the ring to the camera")
        onOpened: Theme.ringCalibrate = true
    }
}
