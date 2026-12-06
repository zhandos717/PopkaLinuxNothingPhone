#!/bin/bash
# Камеры телефона внутри Waydroid: libcamera Android HAL (docs/ANDROID-CAMERA.md). Запуск на Mac.
#   device/android-camera/build.sh          — собрать libcamera под Android и разложить overlay в build/android-camera/overlay
#   device/android-camera/build.sh deploy   — положить overlay на телефон (NAOMI_PHONE, NAOMI_SUDO) и перезапустить Android
# Нужны: Android NDK r27 (ANDROID_NDK), sdkmanager, meson/ninja/cmake, e2fsprogs (debugfs), GNU coreutils.
set -euo pipefail
cd "$(dirname "$0")/../.."
HERE=device/android-camera
OUT=build/android-camera
NDK="${ANDROID_NDK:-$HOME/Library/Android/sdk/ndk/27.1.12297006}"
SDK="${ANDROID_SDK:-$HOME/Library/Android/sdk}"
PHONE="${NAOMI_PHONE:-$USER@nothing.local}"
EMU="$SDK/system-images/android-33/default/arm64-v8a"
export PATH="/opt/homebrew/opt/coreutils/libexec/gnubin:$PATH"

build() {
    mkdir -p "$OUT"
    if [ ! -d "$OUT/libcamera" ]; then
        git clone -q --branch v0.8.0 --depth 1 https://git.libcamera.org/libcamera/libcamera.git "$OUT/libcamera"
        for p in device/libcamera/*.patch "$HERE"/0001-android-hal-softisp-waydroid.patch; do
            git -C "$OUT/libcamera" apply "$PWD/$p"
        done
    fi
    sed "s|@NDK@|$NDK|g" "$HERE/android-arm64.ini.in" > "$OUT/android-arm64.ini"
    [ -x "$OUT/venv/bin/meson" ] || { python3 -m venv "$OUT/venv" && "$OUT/venv/bin/pip" -q install meson jinja2 ply pyyaml; }
    export PATH="$PWD/$OUT/venv/bin:$PATH"

    provider
    # libhardware.so — только для линковки: та же, что в VNDK Waydroid (Android 13)
    mkdir -p "$OUT/sysroot-extra"
    [ -e "$OUT/sysroot-extra/libhardware.so" ] || cp "$OUT/provider/system-libs/libhardware.so" "$OUT/sysroot-extra/"

    [ -d "$OUT/build" ] || meson setup "$OUT/build" "$OUT/libcamera" --cross-file "$OUT/android-arm64.ini" \
        --buildtype=release --prefix=/vendor --sysconfdir=/vendor/etc --libdir=lib64 --libexecdir=bin \
        -Dwerror=false -Dlibjpeg-turbo:werror=false -Dlibexif:werror=false -Dyaml:werror=false \
        -Dlibexif:default_library=static -Dlibjpeg-turbo:default_library=static \
        -Dandroid=enabled -Dandroid_platform=generic -Dpipelines=simple -Dipas=softisp -Dsoftisp-gpu=disabled \
        -Dcam=disabled -Dqcam=disabled -Dgstreamer=disabled -Dv4l2=disabled -Dlc-compliance=disabled \
        -Dtest=false -Ddocumentation=disabled -Dudev=disabled -Dtracing=disabled -Dpycamera=disabled
    ninja -C "$OUT/build" src/libcamera/base/libcamera-base.so src/libcamera/libcamera.so \
        src/libcamera/proxy/worker/softisp_ipa_proxy src/android/libcamera-hal.so src/ipa/softisp/ipa_softisp.so

    local O="$OUT/overlay/vendor"
    rm -rf "$OUT/overlay" && mkdir -p "$O/bin/hw" "$O/bin/libcamera" "$O/lib64/hw" "$O/lib64/libcamera/ipa" \
        "$O/etc/init" "$O/etc/libcamera/ipa" "$O/etc/vintf"
    cp "$OUT"/provider/vendor/bin/hw/* "$O/bin/hw/"
    cp "$OUT"/provider/vendor/lib64/*.so "$O/lib64/"
    cp "$OUT"/provider/vendor/lib64/hw/*.so "$O/lib64/hw/"
    cp "$OUT"/provider/system-libs/android.*.so "$O/lib64/"
    cp "$OUT/build/src/android/libcamera-hal.so" "$O/lib64/hw/camera.libcamera.so"
    cp "$OUT/build/src/libcamera/libcamera.so" "$OUT/build/src/libcamera/base/libcamera-base.so" "$O/lib64/"
    cp "$OUT/build/src/ipa/softisp/ipa_softisp.so" "$O/lib64/libcamera/ipa/"
    cp "$OUT/build/src/libcamera/proxy/worker/softisp_ipa_proxy" "$O/bin/libcamera/"
    cp "$HERE"/overlay/etc/init/*.rc "$O/etc/init/"
    cp "$HERE/overlay/etc/libcamera/camera_hal.yaml" "$O/etc/libcamera/"
    cp -r device/camera/softisp "$O/etc/libcamera/ipa/"
    cp "$OUT/provider/manifest.xml" "$O/etc/vintf/manifest.xml"
    echo "готово: $OUT/overlay ($(find "$OUT/overlay" -type f | wc -l) файлов)"
}

# Загрузчик HAL (camera.provider@2.4 legacy) — из образа эмулятора Android 13 arm64: в Waydroid его нет.
# Интерфейсные HIDL-библиотеки — из самого Waydroid (/system/lib64): эмуляторные падают с его libhidlbase.
provider() {
    local P="$OUT/provider"
    [ -e "$P/manifest.xml" ] && return
    [ -e "$EMU/vendor.img" ] || "$SDK/cmdline-tools/latest/bin/sdkmanager" "system-images;android-33;default;arm64-v8a"
    mkdir -p "$P/vendor/bin/hw" "$P/vendor/lib64/hw" "$P/system-libs"
    python3 - "$EMU/vendor.img" "$P/vendor.ext4" <<'EOF'
import struct, sys
f = open(sys.argv[1], 'rb'); f.seek(512); h = f.read(92)
lba = struct.unpack_from('<Q', h, 72)[0]; n, sz = struct.unpack_from('<II', h, 80)
f.seek(lba * 512)
for _ in range(n):
    e = f.read(sz)
    s, en = struct.unpack_from('<QQ', e, 32)
    if e[56:128].decode('utf-16le').rstrip('\0') == 'vendor':
        f.seek(s * 512); open(sys.argv[2], 'wb').write(f.read((en - s + 1) * 512)); break
EOF
    local DF=/opt/homebrew/opt/e2fsprogs/sbin/debugfs
    for f in bin/hw/android.hardware.camera.provider@2.4-service_64 lib64/hw/android.hardware.camera.provider@2.4-impl.so \
             lib64/android.hardware.camera.provider@2.4-legacy.so lib64/android.hardware.camera.provider@2.4-external.so \
             lib64/camera.device@1.0-impl.so lib64/camera.device@3.2-impl.so lib64/camera.device@3.3-impl.so \
             lib64/camera.device@3.4-impl.so lib64/camera.device@3.5-impl.so lib64/camera.device@3.4-external-impl.so \
             lib64/camera.device@3.5-external-impl.so lib64/camera.device@3.6-external-impl.so; do
        "$DF" -R "dump /$f $P/vendor/$f" "$P/vendor.ext4" 2>/dev/null
    done
    rm -f "$P/vendor.ext4"
    # из Waydroid (сессия Android должна идти): HIDL-интерфейсы, libhardware и манифест vendor с legacy/0
    ssh "$PHONE" 'for l in android.hardware.camera.common@1.0 android.hardware.camera.device@1.0 android.hardware.camera.device@3.2 \
            android.hardware.camera.device@3.3 android.hardware.camera.device@3.4 android.hardware.camera.device@3.5 \
            android.hardware.camera.device@3.6 android.hardware.camera.provider@2.4 android.hidl.allocator@1.0; do
            cat /var/lib/waydroid/rootfs/system/lib64/$l.so > /tmp/$l.so; done
        cat /var/lib/waydroid/rootfs/system/lib64/libhardware.so > /tmp/libhardware.so
        cat /var/lib/waydroid/rootfs/vendor/etc/vintf/manifest.xml > /tmp/vendor-manifest.xml'
    scp -q "$PHONE:/tmp/android.*.so" "$PHONE:/tmp/libhardware.so" "$P/system-libs/"
    scp -q "$PHONE:/tmp/vendor-manifest.xml" "$P/manifest.orig.xml"
    python3 - "$P/manifest.orig.xml" "$P/manifest.xml" <<'EOF'
import sys
s = open(sys.argv[1]).read()
a = '        <fqname>@2.7::ICameraProvider/external/0</fqname>\n'
if '@2.4::ICameraProvider/legacy/0' not in s:
    assert s.count(a) == 1, 'в манифесте нет external/0'
    s = s.replace(a, a + '        <fqname>@2.4::ICameraProvider/legacy/0</fqname>\n')
open(sys.argv[2], 'w').write(s)
EOF
}

deploy() {
    : "${NAOMI_SUDO:?нужен NAOMI_SUDO=пароль sudo на телефоне}"
    COPYFILE_DISABLE=1 tar -C "$OUT/overlay" -cf "$OUT/overlay.tar" vendor   # без ._* от macOS: они ломают VINTF
    # личный каталог (0700), а не общий /tmp: файлы оттуда выполняются и распаковываются от root
    local tmp
    tmp=$(ssh "$PHONE" 'mktemp -d')
    scp -q "$OUT/overlay.tar" "$HERE/patch-waydroid.py" "$PHONE:$tmp/"
    printf '%s\n' "$NAOMI_SUDO" | ssh "$PHONE" "sudo -S -p '' sh -c '
        set -e
        python3 $tmp/patch-waydroid.py
        tar -C /var/lib/waydroid/overlay -xf $tmp/overlay.tar --no-same-owner
        chown -R root:root /var/lib/waydroid/overlay/vendor
        find /var/lib/waydroid/overlay/vendor -type d -exec chmod 755 {} +
        find /var/lib/waydroid/overlay/vendor -type f -exec chmod 644 {} +
        chmod 755 /var/lib/waydroid/overlay/vendor/bin/hw/* /var/lib/waydroid/overlay/vendor/bin/libcamera/*
        waydroid upgrade --offline >/dev/null
        systemctl restart waydroid-container
        rm -rf $tmp'"
    echo "разложено; Android подхватит overlay при следующем запуске сессии"
}

case "${1:-build}" in
build) build ;;
deploy) deploy ;;
*) sed -n '2,5p' "$0"; exit 1 ;;
esac
