// Строка состояния в полосе выреза камеры (50 точек). Вид выбран владельцем 1 декабря 2026 из десяти макетов —
// С8 «Glyph» (docs/mockups/settings-mockups.html): время после глазка камеры, справа вместо значков три полоски
// Glyph, как на рисунке телефона в «Настройках»:
//   кольцо — Wi-Fi: светлое — подключён, тусклое — нет;
//   косая — сотовая сеть: длина светлой части — сила сигнала; без сети — вся тусклая;
//   прямая — батарея: длина янтарной части — заряд; ниже 15 % — красная.
// Только для вида: касаний не берёт (шторку тянет зона над ней в ShellView). Всё из прямоугольников; меняется
// раз в минуту (время) и когда меняется заряд или сеть. Данные — naomiPhone (служба naomid).
import QtQuick
import Naomi.Ui

Item {
    id: bar
    property date now
    height: Theme.statusBarHeight

    readonly property color off: "#34322d"
    readonly property bool wifiOn: naomiPhone.wifi.state === "connected"
    readonly property bool cellOn: naomiPhone.cell.state === "registered" || naomiPhone.cell.state === "roaming"
    readonly property real signal: cellOn ? Math.max(0.15, Math.min(1, naomiPhone.cell.strength / 100)) : 0
    readonly property real charge: Math.max(0, Math.min(1, naomiPhone.battery.percent / 100))

    Text {
        x: 72                       // правее глазка камеры (центр 42,9, радиус кольца 13,5 — подогнано на телефоне)
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatTime(bar.now, "HH:mm")
        font.family: Theme.soft
        font.variableAxes: Theme.softAxes
        font.pixelSize: 17
        font.weight: Font.Medium
        color: Theme.text
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: Theme.pageMargin + 2
        anchors.verticalCenter: parent.verticalCenter
        spacing: 13
        Item {   // кольцо с двумя разрывами
            width: 19; height: 19
            anchors.verticalCenter: parent.verticalCenter
            Rectangle { anchors.fill: parent; radius: 9.5; color: "transparent"; border.width: 3; border.color: bar.wifiOn ? Theme.text : bar.off }
            Rectangle { x: 14; y: 1; width: 4; height: 4; color: Theme.canvas; rotation: 40 }
            Rectangle { x: 0.5; y: 12.5; width: 4; height: 4; color: Theme.canvas; rotation: 30 }
        }
        Item {   // косая полоса: сигнал снизу вверх
            width: 12; height: 19
            anchors.verticalCenter: parent.verticalCenter
            Item {
                anchors.centerIn: parent
                width: 3; height: 19
                rotation: 33
                Rectangle { anchors.fill: parent; radius: 1.5; color: bar.off }
                Rectangle {
                    visible: bar.signal > 0
                    width: 3; radius: 1.5
                    height: Math.max(3, parent.height * bar.signal)
                    y: parent.height - height
                    color: Theme.text
                }
            }
        }
        Item {   // прямая полоса: заряд снизу вверх
            width: 3; height: 19
            anchors.verticalCenter: parent.verticalCenter
            Rectangle { anchors.fill: parent; radius: 1.5; color: bar.off }
            Rectangle {
                width: 3; radius: 1.5
                height: Math.max(3, parent.height * bar.charge)
                y: parent.height - height
                color: bar.charge < 0.15 && !naomiPhone.battery.charging ? Theme.bad : Theme.amber
            }
        }
    }
}
