// Светящееся кольцо вокруг выреза фронтальной камеры: на зарядке горит цветом темы, при непрочитанных уведомлениях
// (naomiNotify) — белым. Без анимации (см. glow). Слой поверх всего; в AOD не горит. Место выреза и вкл/выкл — в Settings
// «cameraRing» (раздел «Глиф» в «Настройках»); x, y, r — в точках, подгонялись по телефону.
import QtQuick
import QtCore
import Naomi.Ui

Item {
    id: ring
    anchors.fill: parent

    Settings {
        id: cfg
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/naomi/camera-ring.ini"
        category: "cameraRing"
        property bool onCharge: true
        property bool onNotify: true
        property real x: 27.5
        property real y: 24.5
        property real r: 13
        property color tint: "#d8b25a"
    }

    // на кабеле, даже когда naomid держит заряд (holding) или спускает его (draining): вход от кабеля тогда выключен,
    // и батарея пишет «разряжается»
    readonly property bool charging: naomiPhone.battery.charging === true || naomiPhone.charge.state !== "battery"
    readonly property bool notified: naomiNotify.unread > 0
    // в AOD не горит: панель там обновляется частями, и пульсация поверх неё давала мерцающую полосу на высоте выреза
    readonly property bool aod: naomiPower.aodAmount > 0 || naomiPower.dozing
    readonly property bool lit: !Theme.ringCalibrate && !aod && ((cfg.onCharge && charging) || (cfg.onNotify && notified))
    // уведомление — кольцо белое, только зарядка — цвета темы
    readonly property color tone: notified && cfg.onNotify ? "#f2efe8" : cfg.tint

    // включил экран — уведомления увидены
    Connections {
        target: naomiPower
        function onDisplayOnChanged() { if (naomiPower.displayOn && !naomiPower.dozing) naomiNotify.clear() }
    }

    Item {
        id: glow
        x: cfg.x - cfg.r - 12; y: cfg.y - cfg.r - 12
        width: 2 * (cfg.r + 12); height: width
        visible: opacity > 0.01

        // свечение — концентрические полупрозрачные кольца, без MultiEffect: размытие рисует во временный буфер,
        // и в AOD на панель выходила полоса мусора на высоте выреза (снимок экрана её не показывал)
        Repeater {
            model: 5
            Rectangle {
                required property int index
                anchors.centerIn: parent
                width: 2 * cfg.r + 4 * index; height: width
                radius: width / 2
                color: "transparent"
                border.width: 2.5
                border.color: ring.tone
                opacity: 0.32 / (1 + index * 1.4)
            }
        }
        Rectangle {   // тонкий чёткий край поверх свечения
            anchors.centerIn: parent
            width: 2 * cfg.r; height: width
            radius: width / 2
            color: "transparent"
            border.width: 1.2
            border.color: Qt.lighter(ring.tone, 1.25)
        }

        // без анимации: любая перерисовка строк выреза каждый кадр ломала у панели полосу на их высоте (мусор
        // во всю ширину, на тёмном фоне виден) — кольцо рисуется один раз и стоит
        opacity: ring.lit || Theme.ringCalibrate ? 1 : 0
    }

    // подгонка: кольцо горит ровно, его тянут пальцем в любом месте экрана, размер — кнопками
    Rectangle {
        anchors.fill: parent
        visible: Theme.ringCalibrate
        color: Qt.rgba(0, 0, 0, 0.55)
        z: -1
        DragHandler {
            target: null
            property real x0
            property real y0
            onActiveChanged: if (active) { x0 = cfg.x; y0 = cfg.y }
            onTranslationChanged: {
                // палец ведёт кольцо в 4 раза медленнее — так проще попасть точно
                cfg.x = Math.round((x0 + translation.x / 4) * 10) / 10
                cfg.y = Math.round((y0 + translation.y / 4) * 10) / 10
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 18
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: ring.width - 60
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Lang.t("Ведите пальцем в любом месте — кольцо сдвинется. Поставьте его ровно вокруг камеры.",
                             "Drag anywhere to move the ring. Put it right around the camera.")
                color: Theme.text
                font.family: Theme.sans; font.pixelSize: 17
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 14
                NButton { text: Lang.t("Меньше", "Smaller"); onClicked: cfg.r = Math.max(6, cfg.r - 0.5) }
                NButton { text: Lang.t("Больше", "Larger"); onClicked: cfg.r = Math.min(30, cfg.r + 0.5) }
            }
            NButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Lang.t("Готово", "Done"); accent: true
                onClicked: { cfg.sync(); Theme.ringCalibrate = false }
            }
        }
    }
}
