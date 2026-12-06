#!/usr/bin/env python3
# Правки Waydroid под камеры через libcamera (docs/ANDROID-CAMERA.md). Запуск на телефоне от root; повторный
# запуск ничего не ломает. Обновление пакета waydroid правки стирает — запустить снова.
import configparser

LXC = '/usr/lib/waydroid/tools/helpers/lxc.py'
CM = '/usr/lib/waydroid/tools/actions/container_manager.py'
CFG = '/var/lib/waydroid/waydroid.cfg'


def patch(path, old, new, marker):
    s = open(path).read()
    if marker in s:
        return
    if s.count(old) != 1:
        raise SystemExit(f'{path}: не нашлось место правки, версия Waydroid другая')
    open(path, 'w').write(s.replace(old, new))
    print('исправлено:', path)


# граф media, сенсоры и память кадров softISP — в контейнер
patch(LXC, '''    for n in glob.glob("/dev/video*"):
        make_entry(n)
''', '''    for n in glob.glob("/dev/video*"):
        make_entry(n)
    # naomi: камеры через libcamera (Android HAL) — граф media и сенсоры, память кадров softISP
    for n in glob.glob("/dev/media*") + glob.glob("/dev/v4l-subdev*") + ["/dev/udmabuf"]:
        make_entry(n)
''', 'v4l-subdev')

# dma_heap Android не нужен (графика — через renderD128), а открытый всем он уводит libcamera оболочки в CMA
# на 24 МБ: «нет памяти под кадры»
patch(LXC, '''    for n in glob.glob("/dev/dma_heap/*"):
        make_entry(n)
''', '', 'naomi-no-dma-heap-entry') if '/dev/dma_heap/*' in open(LXC).read() else None
patch(CM, '''        perm_list.extend(glob.glob("/dev/dma_heap/*"))
''', '''        pass  # naomi: dma_heap не трогаем — иначе камера оболочки берёт крошечную CMA
''', 'naomi: dma_heap')

# права на узлы камеры для cameraserver внутри Android
patch(CM, '''        perm_list.extend(glob.glob("/dev/video*"))
''', '''        perm_list.extend(glob.glob("/dev/video*"))
        # naomi: камеры через libcamera (Android HAL)
        perm_list.extend(glob.glob("/dev/media*") + glob.glob("/dev/v4l-subdev*") + ["/dev/udmabuf"])
''', 'naomi: камеры')

cfg = configparser.ConfigParser()
cfg.read(CFG)
if cfg['properties'].get('ro.hardware.camera') != 'libcamera':
    cfg['properties']['ro.hardware.camera'] = 'libcamera'
    with open(CFG, 'w') as f:
        cfg.write(f)
    print('исправлено:', CFG)

print('дальше: waydroid upgrade --offline && systemctl restart waydroid-container')
