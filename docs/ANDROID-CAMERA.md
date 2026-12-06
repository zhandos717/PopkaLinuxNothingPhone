# Android (Waydroid) и камеры телефона в нём

## Android в оболочке

Waydroid (образ LineageOS 20, VANILLA) — строка «Android» на главном экране. Окно Android — одно, во весь экран
программы (`waydroid show-full-ui`), сессию оболочка поднимает при первом открытии.

| Что | Где |
|---|---|
| окно Android узнаётся по cgroup процесса (`lxc.payload.waydroid`) | `mainline_stubs.h` (`AndroidStub`), `qml/Main.qml` |
| масштаб: Waydroid сам ставит слоям размер в точках вывода — окно не уменьшается второй раз | `qml/ShellView.qml` (`appSurface`) |
| касания × плотность: Waydroid считает точку касания пикселями экрана Android | `shell_touch.cpp` (`androidScale`) |
| мышь мимо Android: наведение из пальца Qt Quick делало мышь «активной», Android 13 выбрасывал движения пальца | `shell_touch.cpp` (`ShellPointer`) |
| сессия от прошлой оболочки гасится при запуске: новый сокет Wayland контейнер не видит | `mainline_stubs.h` |

На телефоне, один раз: `apk add waydroid`, `waydroid init -s VANILLA`, `waydroid prop set persist.waydroid.width 1080`,
`... height 2202`, плотность `waydroid shell wm density 440`. Сеть Android — правило `/etc/nftables.d/52_waydroid.nft`
(таблица `inet filter` системы режет DHCP и пересылку с `waydroid0`).

## Камеры внутри Android

Android работает с камерами сам, через те же драйверы ядра, что и оболочка: libcamera с прослойкой Android HAL
(`camera.libcamera.so`), загрузчик HAL `android.hardware.camera.provider@2.4` (legacy). Все три камеры, уровень
LIMITED. Сборка и раскладка — `device/android-camera/build.sh` (Mac), затем `build.sh deploy`.

| Файл | Что |
|---|---|
| `device/android-camera/0001-android-hal-softisp-waydroid.patch` | правки libcamera поверх v0.8.0 и `device/libcamera/01xx` |
| `device/android-camera/android-arm64.ini.in` | кросс-сборка NDK r27, Android 13 arm64 |
| `device/android-camera/overlay/` | rc загрузчика (пути IPA, журнал в logcat), выключенный USB-провайдер, `camera_hal.yaml` |
| `device/android-camera/patch-waydroid.py` | правки Waydroid на телефоне (ниже) |
| `device/android-camera/lclist.cpp` | список камер из Android-окружения, для проверки |

Правки libcamera (патч):

- softISP отдаёт NV12 (Android без YUV камеру не принимает): debayer в XRGB, затем `libyuv::ARGBToNV12`;
- один обработанный поток softISP на всё: меньшие YUV-потоки (превью) уменьшаются из большого, JPEG кодируется
  из него же (`mergeProcessedStreams`);
- потоки медленнее 30 кадров/с не выбрасываются (задние камеры — 24); диапазон FPS не бывает «от 2 до 0»;
- не шире 4096: gralloc Waydroid (minigbm) шире не выделяет и молча режет — основная работает в режиме 3712 × 2784;
- раскладка буферов minigbm (выровненные шаги, отдельный fd области метаданных) — из целых чисел дескриптора;
- 8-битные режимы сенсора не берутся, если есть 10-битные: IMX766 в 8 битах кадров не отдаёт;
- поправка только цветового пространства — не отказ конфигурации; `pthread_setaffinity_np` нет в bionic.
- автофокус патча 0101 — в Camera2: режимы AUTO/CONTINUOUS у камер с `AfMode`, OFF + `LENS_FOCUS_DISTANCE` (0–10
  диоптрий) → ручное `LensPosition`; состояние фокуса у libcamera нет — нажатие «сфокусировать» сразу отвечается
  «зафиксировано».

Waydroid (`patch-waydroid.py`, стирается обновлением пакета `waydroid`):

- в контейнер — `/dev/media*`, `/dev/v4l-subdev*`, `/dev/udmabuf` и права на них;
- `/dev/dma_heap/*` Waydroid больше не открывает всем: иначе libcamera оболочки уходила в CMA на 24 МБ — «нет памяти
  под кадры»;
- `ro.hardware.camera=libcamera`; `config_nodes` пересоздаёт только `waydroid upgrade --offline`.

Грабли:

- загрузчик HAL — из образа эмулятора `system-images;android-33;default;arm64-v8a`, а HIDL-интерфейсы к нему — из
  `/system/lib64` самого Waydroid: эмуляторные падают с его `libhidlbase` (вызов по таблице с −0x20);
- имя службы `vendor.camera-provider-2-4` уже занято в образе — у нас `vendor.camera-provider-libcamera`;
- `legacy/0` дописан в `manifest.xml` vendor: отдельный фрагмент конфликтует с объявленным провайдером;
- архив overlay с Mac — только `COPYFILE_DISABLE=1`: файлы `._*` ломают VINTF всего vendor;
- новые файлы overlay Android видит только после перезапуска сессии.

## Не сделано

- RAW и ручное управление в HAL — без них GCam не даст HDR+ (нужны `AeEnable`/`AwbEnable` off и RAW-поток рядом с
  обработанным);
- превью растягивается, если его стороны не 4:3 (уменьшение без обрезки);
- обработка кадра — на процессоре: превью с задержкой;
- падение при смене камеры: `PipelineHandler::stop` с запросами в работе (служба перезапускается сама).

## HDR+ в оболочке

Снимок «Камеры» — сразу из видоискателя, следом — серия 8 сырых кадров (поток Raw рядом с видоискателем,
`camera_device.cpp`); `device/camera/rawpipe.py` (numpy) выравнивает их по тайлам, складывает с отбраковкой
плохо совпавших мест, делает баланс белого и тон и заменяет файл снимка. Не хватило памяти под сырой поток —
снимок без HDR+.
