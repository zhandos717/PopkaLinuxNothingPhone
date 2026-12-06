// НаомиФон — корень: Wayland-композитор. Программы — отдельные процессы (клиенты Wayland на сокете
// naomiWaylandSocket); их окна оболочка (ShellView.qml) показывает в своём единственном окне на экране.
// Ввод текста в программы — протоколы text-input: клавиатура оболочки (Keyboard.qml) печатает в окно
// программы так же, как в свои поля.
import QtQuick
import QtQuick.Window
import QtWayland.Compositor
import QtWayland.Compositor.XdgShell
import Naomi.Ui
import Naomi.Shell

// ShellCompositor — WaylandCompositor Qt с общим буфером обмена оболочки и программ (shell_compositor.h)
ShellCompositor {
    id: compositor
    socketName: naomiWaylandSocket

    WaylandOutput {
        sizeFollowsWindow: true
        // Экран погашен или в AOD — программам не говорим «кадр показан»: они перестают рисовать и ждут. Иначе
        // страница браузера двигалась и при тёмном экране (батарея), а оболочка на каждый её кадр пыталась вывести
        // свой на выключенную панель: «Failed to commit atomic request», и после пробуждения вывод оставался
        // сломанным — 4–5 к/с до перезапуска (docs/SMOOTH.md, раздел 6)
        automaticFrameCallback: naomiPower.displayOn
        window: Window {
            visible: true
            color: Theme.canvas
            ShellView { id: shell; anchors.fill: parent }
            // проба «страница внутри оболочки» (docs/SMOOTH.md, раздел 10): только при NAOMI_WEB_INSIDE=АДРЕС
            Loader { anchors.fill: parent; active: naomiWebInside !== ""; source: "WebInside.qml" }
        }
    }

    XdgShell {
        // окно Android (docs/ANDROID.md) — столу; окно программы стола (браузер) — столу, остальные — экрану телефона
        onToplevelCreated: (toplevel, xdgSurface) => {
            const pid = xdgSurface.surface.client.processId
            console.info("naomi: новое окно, процесс", pid, naomiAndroid.isAndroid(pid) ? "(Android)" : "")
            if (naomiAndroid.isAndroid(pid) && naomiAndroid.fullUi)
                shell.addWindow(toplevel, xdgSurface, "android")
            else if (naomiAndroid.isAndroid(pid))
                naomiAndroid.window(toplevel, xdgSurface)
            else if (naomiApps.onDesk(pid))
                naomiApps.deskWindow(toplevel, xdgSurface)
            else
                shell.addWindow(toplevel, xdgSurface)
        }
    }
    TextInputManager {}
    TextInputManagerV3 {}
    QtTextInputMethodManager {}
}
