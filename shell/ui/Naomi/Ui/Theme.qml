// НаомиФон — дизайн: палитра и типографика НаомиОС (docs/DESIGN.md там) на телефоне.
// Фон — чистый чёрный (экран AMOLED: чёрная точка не светится), янтарь, подписи капсом с разрядкой.
// Шрифты — Google (мягкие, скруглённые; SIL OFL, ставит tools/naomi fonts, docs/UI.md «Шрифты»).
// Размеры — в dp (логические точки Qt, 393 × 851).
pragma Singleton
import QtQuick
import QtCore

QtObject {
    readonly property color canvas: "#000000"     // фон всех экранов и панелей
    readonly property color surface: "#161614"
    readonly property color surfaceHigh: "#1b1b18"
    readonly property color text: "#ece9e3"
    readonly property color muted: "#a9a49a"
    readonly property color dim: "#7d786e"
    // Вид, который выбирают в «Настройки» → «Темы» (1 декабря 2026); помнится в ~/.config/naomi/look.ini.
    //   accent — цвет акцента: amber (янтарь), teal (бирюза), white (белый). Имя amber осталось: его зовут все экраны.
    //   settings — вид главного экрана «Настроек»: showcase («Витрина») или rings («Кольца»).
    //   homeBlur — размытие в жесте «домой»: 0 — нет, 1…10 — наборы Р1…Р10 (ShellView, blurSets); на пробу владельцу.
    property Settings look: Settings {
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/naomi/look.ini"
        category: "look"
        property string accent: "amber"
        property string settings: "showcase"
        property int homeBlur: 0
        property string lang: "ru"      // язык оболочки: ru | en (Lang.qml, docs/LANG.md)
    }
    readonly property color amber: look.accent === "teal" ? "#63b6b0" : look.accent === "white" ? "#ece9e3" : "#d8b25a"
    readonly property color amberEdge: Qt.rgba(amber.r, amber.g, amber.b, 0.36)
    readonly property color amberFaint: Qt.rgba(amber.r, amber.g, amber.b, 0.12)
    readonly property color teal: "#63b6b0"
    readonly property color bad: "#d9705f"
    readonly property color good: "#7fc98f"

    readonly property string sans: "Google Sans"         // текст и подписи: с кириллицей, насыщенность 400–700
    readonly property string clock: "Google Sans Flex"   // цифры часов: скругление (ROND) и любая насыщенность; кириллицы нет
    readonly property string mono: "Ubuntu Sans Mono"    // цифры столбиком: HUD
    // «Настройки»: мягкий шрифт Google Sans Flex со скруглением (ROND 100) — просьба владельца, 1 декабря 2026.
    // Кириллицы в нём нет: русские буквы берутся из запасного шрифта, латиница и цифры — из него.
    readonly property string soft: "Google Sans Flex"
    readonly property var softAxes: ({ "ROND": 100 })

    readonly property int margin: 22          // поля экрана
    readonly property int pageMargin: 14      // поля «Настроек» — уже (просьба владельца, 1 декабря 2026)
    // полоса выреза камеры сверху (136 пикселей = 49,5 точки): в ней строка состояния (app/qml/StatusBar.qml); окна
    // программ, «Настройки» и шторка начинаются под ней (окно чата — от края: лента идёт под полосу)
    readonly property int statusBarHeight: 50
    // подгонка кольца у камеры пальцем: включает «Настройки» → Глиф, рисует и выключает app/qml/CameraRing.qml
    property bool ringCalibrate: false
    // верх названия страницы («Настройки», «Галерея») от низа строки состояния. Было 24 — название стояло слишком
    // низко (замечание владельца 2 декабря 2026); −4 — буквы начинаются сразу под строкой состояния
    readonly property int headTop: -4

    // состояние сотовой сети (naomiPhone.cell.state, служба naomid) — словом
    function cellLabel(state) {
        return ({ nosim: Lang.t("нет sim", "no sim"), searching: Lang.t("поиск", "searching"), unregistered: Lang.t("нет сети", "no service"), denied: Lang.t("отказ сети", "denied"),
                  off: Lang.t("модем выкл", "modem off"), unknown: Lang.t("неизвестно", "unknown") })[state] ?? state
    }

    // столбики силы сигнала (Bars.level) по 0…100: 0 — ни одного, дальше по четверти
    function signalLevel(strength) { return strength <= 0 ? 0 : Math.min(4, 1 + Math.floor(strength / 25)) }
    // Wi-Fi одним словом (naomiPhone.wifi)
    function wifiLabel(wifi) {
        return !wifi.enabled ? Lang.t("выкл", "off") : wifi.state === "connected" ? Lang.t("подключено", "connected")
             : wifi.state === "connecting" ? Lang.t("подключаюсь", "connecting") : Lang.t("нет сети", "no service")
    }

    // куда идёт звук (naomiPhone.audio.output) — словом
    function outputLabel(output) {
        return ({ speaker: Lang.t("динамик", "speaker"), earpiece: Lang.t("разговорный", "earpiece"), headphones: Lang.t("наушники", "headphones"), bluetooth: "bluetooth",
                  usb: "usb", desk: Lang.t("монитор", "monitor") })[output] ?? Lang.t("звук", "sound")
    }
    // вид устройства Bluetooth по значку BlueZ
    function deviceKind(icon) {
        return ({ "audio-headset": Lang.t("гарнитура", "headset"), "audio-headphones": Lang.t("наушники", "headphones"), "audio-card": Lang.t("колонка", "speaker"),
                  phone: Lang.t("телефон", "phone"), computer: Lang.t("компьютер", "computer"), "input-keyboard": Lang.t("клавиатура", "keyboard"), "input-mouse": Lang.t("мышь", "mouse"),
                  "input-gaming": Lang.t("геймпад", "gamepad"), "input-tablet": Lang.t("планшет", "tablet"), printer: Lang.t("принтер", "printer"),
                  "camera-video": Lang.t("камера", "camera"), "camera-photo": Lang.t("камера", "camera") })[icon] ?? ""
    }

    // движение: открыть быстрее, чем закрыть; кривые без «пружинного» отскока
    readonly property int openMs: 240
    readonly property int closeMs: 200
    readonly property int easing: Easing.OutCubic
}
