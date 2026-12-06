#include "glyph.h"

#include "charge.h"

#include <QDir>
#include <QFile>
#include <QLoggingCategory>
#include <QSettings>

#include <fcntl.h>
#include <linux/gpio.h>
#include <linux/i2c-dev.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <algorithm>
#include <cmath>
#include <cstring>

Q_LOGGING_CATEGORY(lcGlyph, "naomid.glyph")

namespace {

const char STORE[] = "/var/lib/naomi/state/glyph.conf";
const char I2C_DEV[] = "/dev/i2c-1";
const char GPIO_CHIP_LABEL[] = "f100000.pinctrl";
constexpr int I2C_ADDR = 0x20;
constexpr int GPIO_ENABLE = 18;

constexpr quint8 REG_GCR = 0x20, REG_BR0 = 0x21, REG_UPDATE = 0x45, REG_SL0 = 0x46, REG_GCCR = 0x58,
                 REG_CHIPID = 0x70, REG_GCFG = 0x8B;
constexpr quint8 CHIPID_AW21018 = 0x02;
// общий ток мал: даже 255 на канале тогда не слепит; яркость дальше режем по каналу
constexpr quint8 GLOBAL_CURRENT = 0x10;

constexpr int STRIP[] = {15, 12, 10, 8, 11, 9, 13, 14, 7};
constexpr int SEG_MS = 240, HOLD_MS = 1200, FADE_MS = 520, PAUSE_MS = 500;
constexpr int FILL_MS = SEG_MS * int(std::size(STRIP));
constexpr int CYCLE_MS = FILL_MS + HOLD_MS + FADE_MS + PAUSE_MS;
constexpr int BREATH_MS = 3000;
constexpr int FLASH_MS = 1500;

const QMap<QString, QList<int>> &zoneChannels()
{
    static const QMap<QString, QList<int>> map = {
        {"camera", {6}}, {"diagonal", {0}}, {"ring", {1, 2, 3, 4}},
        {"strip", {15, 12, 10, 8, 11, 9, 13, 14, 7}}, {"dot", {16}}};
    return map;
}

int topOf(int percent)
{
    const double b = percent / 100.0;
    return std::max(1, int(255 * b * b + 0.5));
}

double ease(double s) { return s * s; }

bool readOnline(const QString &supply)
{
    QFile f("/sys/class/power_supply/" + supply + "/online");
    return f.open(QIODevice::ReadOnly) && f.readAll().trimmed() == "1";
}

int openGpioLine()
{
    const QStringList chips = QDir("/dev").entryList({"gpiochip*"}, QDir::System);
    for (const QString &name : chips) {
        const int fd = ::open(qPrintable("/dev/" + name), O_RDWR | O_CLOEXEC);
        if (fd < 0)
            continue;
        gpiochip_info info{};
        if (ioctl(fd, GPIO_GET_CHIPINFO_IOCTL, &info) == 0 && std::strcmp(info.label, GPIO_CHIP_LABEL) == 0) {
            gpio_v2_line_request req{};
            req.offsets[0] = GPIO_ENABLE;
            req.num_lines = 1;
            std::strcpy(req.consumer, "naomid-glyph");
            req.config.flags = GPIO_V2_LINE_FLAG_OUTPUT;
            req.config.num_attrs = 1;
            req.config.attrs[0].attr.id = GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES;
            req.config.attrs[0].attr.values = 1;
            req.config.attrs[0].mask = 1;
            const int ok = ioctl(fd, GPIO_V2_GET_LINE_IOCTL, &req);
            ::close(fd);
            return ok == 0 ? req.fd : -1;
        }
        ::close(fd);
    }
    return -1;
}

} // namespace

Glyph::Glyph(const Charge *charge, QObject *parent)
    : BusObject("/org/naomi/Phone/Glyph", "org.naomi.Phone.Glyph", parent)
    , m_charge(charge)
{
    QSettings s(QLatin1String(STORE), QSettings::IniFormat);
    set("Enabled", s.value("enabled", true).toBool());
    for (const QString &z : zoneChannels().keys()) {
        QString mode = s.value(z + "/mode", z == "strip" ? "charge" : "off").toString();
        if (mode != "off" && mode != "on" && mode != "charge")
            mode = "off";
        m_zones[z] = {mode, std::clamp(s.value(z + "/brightness", 42).toInt(), 1, 100)};
    }
    publishZones();
    set("Plugged", false);
    set("Available", open());

    m_frame.setInterval(16);
    connect(&m_frame, &QTimer::timeout, this, &Glyph::frame);
    m_plug.setInterval(2000);
    connect(&m_plug, &QTimer::timeout, this, &Glyph::pollPlug);
    if (available()) {
        m_plug.start();
        pollPlug();
    }
}

Glyph::~Glyph()
{
    if (m_i2c >= 0) {
        allOff();
        reg(REG_GCR, 0x00);
        ::close(m_i2c);
    }
    if (m_gpio >= 0)
        ::close(m_gpio);
}

bool Glyph::open()
{
    m_gpio = openGpioLine();
    if (m_gpio < 0) {
        qCWarning(lcGlyph, "не взять GPIO %d на %s — глифа не будет", GPIO_ENABLE, GPIO_CHIP_LABEL);
        return false;
    }
    usleep(2500);   // чипу после включения питания (как у Nothing: 2–2,5 мс)
    m_i2c = ::open(I2C_DEV, O_RDWR | O_CLOEXEC);
    if (m_i2c < 0 || ioctl(m_i2c, I2C_SLAVE, I2C_ADDR) < 0) {
        qCWarning(lcGlyph, "нет %s / адреса 0x%02x — глифа не будет", I2C_DEV, I2C_ADDR);
        return false;
    }
    quint8 r = REG_CHIPID, id = 0;
    if (::write(m_i2c, &r, 1) != 1 || ::read(m_i2c, &id, 1) != 1 || id != CHIPID_AW21018) {
        qCWarning(lcGlyph, "чип глифа не ответил как AW21018 (id 0x%02x)", id);
        return false;
    }
    bool ok = reg(REG_GCR, 0x01) && reg(REG_GCCR, GLOBAL_CURRENT) && reg(REG_GCFG, 0x40);
    for (int i = 0; ok && i < 18; ++i)
        ok = reg(REG_SL0 + i, 0xFF) && reg(REG_BR0 + 2 * i, 0) && reg(REG_BR0 + 2 * i + 1, 0);
    ok = ok && reg(REG_UPDATE, 0);
    qCInfo(lcGlyph, ok ? "глиф: AW21018 на месте" : "глиф: чип не принял настройку");
    return ok;
}

bool Glyph::reg(quint8 r, quint8 v)
{
    const quint8 buf[2] = {r, v};
    return ::write(m_i2c, buf, 2) == 2;
}

void Glyph::allOff()
{
    for (int i = 0; i < 18; ++i)
        if (m_shown[i] != 0) {
            reg(REG_BR0 + 2 * i, 0);
            m_shown[i] = 0;
        }
    reg(REG_UPDATE, 0);
}

void Glyph::pollPlug()
{
    // в holding и draining служба заряда выключает вход от кабеля, и online = 0, хотя кабель вставлен
    const bool now = readOnline("qcom-battmgr-usb") || readOnline("qcom-battmgr-wls")
                     || (m_charge && m_charge->state() != "battery");
    if (now != plugged()) {
        set("Plugged", now);
        restart();
    }
}

bool Glyph::needsFrames() const
{
    if (!available() || !enabled())
        return false;
    if (!m_flash.isEmpty())
        return true;
    for (const Zone &z : m_zones)
        if (z.mode == "on" || (z.mode == "charge" && plugged()))
            return true;
    return false;
}

void Glyph::restart()
{
    const bool run = needsFrames();
    if (run && !m_frame.isActive()) {
        m_clock.start();
        m_frame.start();
    } else if (!run && m_frame.isActive()) {
        m_frame.stop();
        allOff();
    }
}

void Glyph::frame()
{
    if (!m_flash.isEmpty() && m_flashClock.elapsed() >= FLASH_MS) {
        m_flash.clear();
        if (!needsFrames()) {
            restart();
            return;
        }
    }
    std::array<int, 18> want{};
    const qint64 now = m_clock.elapsed();
    for (auto it = zoneChannels().cbegin(); it != zoneChannels().cend(); ++it) {
        const Zone &z = m_zones[it.key()];
        const int top = topOf(z.brightness);
        const QList<int> &chs = it.value();
        if (it.key() == m_flash) {
            const double k = 0.5 - 0.5 * std::cos(2 * M_PI * m_flashClock.elapsed() / 500.0);
            for (int ch : chs)
                want[ch] = int(top * k + 0.5);
        } else if (z.mode == "on") {
            for (int ch : chs)
                want[ch] = top;
        } else if (z.mode == "charge" && plugged()) {
            if (it.key() == "strip") {
                const qint64 t = now % CYCLE_MS;
                double fade = 1.0;
                if (t >= FILL_MS + HOLD_MS) {
                    const double k = std::min(1.0, double(t - FILL_MS - HOLD_MS) / FADE_MS);
                    fade = (1 - k) * (1 - k);
                }
                for (int i = 0; i < chs.size(); ++i) {
                    const double s = std::clamp(double(t - i * SEG_MS) / SEG_MS, 0.0, 1.0);
                    want[chs[i]] = int(top * ease(s) * fade + 0.5);
                }
            } else {
                const double k = 0.5 - 0.5 * std::cos(2 * M_PI * (now % BREATH_MS) / BREATH_MS);
                for (int ch : chs)
                    want[ch] = int(top * ease(k) + 0.5);
            }
        }
    }
    bool changed = false;
    for (int ch = 0; ch < 18; ++ch)
        if (want[ch] != m_shown[ch]) {
            reg(REG_BR0 + 2 * ch, quint8(want[ch]));
            m_shown[ch] = want[ch];
            changed = true;
        }
    if (changed)
        reg(REG_UPDATE, 0);
}

void Glyph::publishZones()
{
    QVariantMap out;
    for (auto it = m_zones.cbegin(); it != m_zones.cend(); ++it)
        out[it.key()] = QVariantMap{{"mode", it->mode}, {"brightness", it->brightness}};
    set("Zones", out);
}

void Glyph::save()
{
    QSettings s(QLatin1String(STORE), QSettings::IniFormat);
    s.setValue("enabled", enabled());
    for (auto it = m_zones.cbegin(); it != m_zones.cend(); ++it) {
        s.setValue(it.key() + "/mode", it->mode);
        s.setValue(it.key() + "/brightness", it->brightness);
    }
}

void Glyph::SetEnabled(bool on)
{
    set("Enabled", on);
    save();
    restart();
}

void Glyph::SetZone(const QString &zone, const QString &mode, double brightness)
{
    if (!m_zones.contains(zone) || (mode != "off" && mode != "on" && mode != "charge"))
        return;
    m_zones[zone] = {mode, std::clamp(int(brightness + 0.5), 1, 100)};
    publishZones();
    save();
    restart();
}

void Glyph::Flash(const QString &zone)
{
    if (!m_zones.contains(zone) || !available() || !enabled())
        return;
    m_flash = zone;
    m_flashClock.start();
    restart();
}
