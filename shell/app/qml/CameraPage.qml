// «Камера» (docs/CAMERA.md; просьба владельца 2 декабря 2026). Первый шаг: видоискатель и фото.
// Сверху вниз: строка состояния, кадр видоискателя 4:3 во всю ширину, внизу — последний снимок (касание открывает
// «Галерею»), круглая кнопка съёмки и смена камеры (если камер больше одной).
// Камера (naomiCamera, camera_device.h) включена, только пока страница открыта и экран горит: open.
// Кадр приходит таким, как его видит датчик — лёжа; поворачиваем здесь (rotation), у фронтальной — зеркалим,
// как в зеркале (сам снимок сохраняется незеркальным).
import QtQuick
import Naomi.Ui
import Naomi.Shell

Item {
    id: page
    property bool open: false
    signal openGallery()

    readonly property bool turned: naomiCamera.rotation % 180 !== 0
    readonly property size frame: naomiCamera.frameSize
    // кадр после поворота: ширина и высота
    readonly property real shotW: turned ? frame.height : frame.width
    readonly property real shotH: turned ? frame.width : frame.height
    readonly property real viewH: shotW > 0 ? Math.round(width * shotH / shotW) : Math.round(width * 4 / 3)

    onOpenChanged: naomiCamera.setActive(open)
    Component.onCompleted: naomiCamera.setActive(open)
    Component.onDestruction: naomiCamera.setActive(false)

    function backKind() { return "" }

    Rectangle { anchors.fill: parent; color: "#000000" }

    // ── видоискатель ──
    Item {
        id: finder
        y: Theme.statusBarHeight + 34
        width: parent.width
        height: page.viewH
        clip: true

        CameraView {
            id: view
            camera: naomiCamera
            anchors.centerIn: parent
            width: page.turned ? finder.height : finder.width
            height: page.turned ? finder.width : finder.height
            rotation: naomiCamera.rotation
            transform: Scale {
                origin.x: view.width / 2; origin.y: view.height / 2
                // зеркало слева направо. Qt применяет этот список после поворота (rotation), уже в осях экрана
                // (проверено 2 декабря 2026: отражение по другой оси переворачивало картинку вверх ногами)
                xScale: naomiCamera.front ? -1 : 1
            }
            opacity: naomiCamera.active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }

        // затвор: кадр на миг гаснет
        Rectangle {
            id: blink
            anchors.fill: parent
            color: "#000000"
            opacity: 0
            SequentialAnimation {
                id: blinkAnim
                NumberAnimation { target: blink; property: "opacity"; to: 0.85; duration: 50 }
                NumberAnimation { target: blink; property: "opacity"; to: 0; duration: 180; easing.type: Easing.OutCubic }
            }
        }

        Spinner {
            anchors.centerIn: parent
            visible: naomiCamera.starting
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.margin
            spacing: 8
            visible: naomiCamera.error !== ""
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "no_photography"
                font.family: "Material Symbols Rounded"; font.pixelSize: 44
                color: Theme.dim
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: naomiCamera.error === "none" ? Lang.t("Камера не найдена", "No camera found")
                                                   : Lang.t("Камера не включилась", "The camera did not start")
                font.family: Theme.sans; font.pixelSize: 19; font.weight: Font.Medium
                color: Theme.text
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                visible: text !== ""
                text: page.shotNote
                font.family: Theme.sans; font.pixelSize: 15
                color: Theme.muted
            }
        }
    }

    property string shotNote: ""
    Connections {
        target: naomiCamera
        function onShotSaved(path) { naomiGallery.rescan() }
        function onShotFailed() { failNote.show() }
    }

    // «снимок не сохранён» — ненадолго над кнопкой
    Text {
        id: failNote
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: controls.top; anchors.bottomMargin: 6
        text: Lang.t("Снимок не сохранён", "Photo was not saved")
        font.family: Theme.sans; font.pixelSize: 15
        color: Theme.bad
        opacity: 0
        function show() { opacity = 1; failHide.restart() }
        Behavior on opacity { NumberAnimation { duration: 200 } }
        Timer { id: failHide; interval: 2500; onTriggered: failNote.opacity = 0 }
    }

    // ── низ: последний снимок, кнопка съёмки, смена камеры ──
    Item {
        id: controls
        anchors.left: parent.left; anchors.right: parent.right
        // посередине между кадром и низом экрана, но не ниже 50 точек от края (там жест «домой»)
        y: Math.min(parent.height - height - 50,
                    finder.y + finder.height + (parent.height - finder.y - finder.height - height) / 2)
        height: 84

        // последний снимок → «Галерея»
        Rectangle {
            id: last
            anchors.verticalCenter: parent.verticalCenter
            x: 34
            width: 52; height: 52; radius: 14
            color: "#1b1b18"
            clip: true
            opacity: 1 - 0.4 * lastFlash.level
            TapFlash { id: lastFlash }
            Image {
                anchors.fill: parent
                visible: naomiCamera.lastShot.toString() !== ""
                source: naomiCamera.lastShot
                sourceSize.width: 160; sourceSize.height: 160
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }
            Text {
                anchors.centerIn: parent
                visible: naomiCamera.lastShot.toString() === ""
                text: "photo_library"
                font.family: "Material Symbols Rounded"; font.pixelSize: 24
                color: Theme.muted
            }
            // скруглённые углы поверх картинки: clip у Rectangle режет прямоугольником
            Rectangle {
                anchors.fill: parent; anchors.margins: -4
                radius: 18; color: "transparent"
                border.width: 4; border.color: "#000000"
            }
            TapHandler { margin: 10; onTapped: { lastFlash.go(); page.openGallery() } }
        }

        // кнопка съёмки: кольцо и круг; круг сжимается под пальцем
        Item {
            id: shutter
            anchors.centerIn: parent
            width: 78; height: 78
            enabled: naomiCamera.active && !naomiCamera.shooting
            opacity: naomiCamera.active ? 1 : 0.35
            Rectangle {
                anchors.fill: parent; radius: width / 2
                color: "transparent"
                border.width: 4; border.color: Theme.text
            }
            Rectangle {
                anchors.centerIn: parent
                width: 62; height: 62; radius: 31
                color: Theme.text
                scale: shutterTap.pressed || naomiCamera.shooting ? 0.86 : 1
                Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
            }
            TapHandler {
                id: shutterTap
                onTapped: {
                    blinkAnim.restart()
                    naomiCamera.shoot()
                }
            }
        }

        // основная ↔ сверхширокая
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top; anchors.bottomMargin: 14
            width: 52; height: 52
            visible: !naomiCamera.front && naomiCamera.backCount > 1
            opacity: 1 - 0.4 * wideFlash.level
            TapFlash { id: wideFlash }
            Rectangle { anchors.fill: parent; radius: 26; color: "#1b1b18" }
            Text {
                anchors.centerIn: parent
                text: naomiCamera.index === 1 ? "0.6×" : "1×"
                font.pixelSize: 17; font.weight: Font.DemiBold
                color: Theme.text
            }
            TapHandler { margin: 10; onTapped: { wideFlash.go(); naomiCamera.toggleWide() } }
        }

        // смена камеры
        Item {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right; anchors.rightMargin: 34
            width: 52; height: 52
            visible: naomiCamera.count > 1
            opacity: 1 - 0.4 * flipFlash.level
            TapFlash { id: flipFlash }
            Rectangle { anchors.fill: parent; radius: 26; color: "#1b1b18" }
            Text {
                anchors.centerIn: parent
                text: "cameraswitch"
                font.family: "Material Symbols Rounded"; font.pixelSize: 26
                color: Theme.text
            }
            TapHandler { margin: 10; onTapped: { flipFlash.go(); naomiCamera.flip() } }
        }
    }
}
