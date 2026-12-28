"""Макеты для Google Play и App Store из снимков нативного приложения (raw/, 1320x2868, без значков в строке состояния).

    python store/screens_src/build.py      # нужны Pillow и Microsoft Edge (или Chrome)

Подписи меняются в SHOTS. Результат: store/fastlane/screenshots/ru и store/fastlane/metadata/android/ru-RU/images.
"""
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
IOS = ROOT / "store/fastlane/screenshots/ru"
PLAY = ROOT / "store/fastlane/metadata/android/ru-RU/images"
BROWSERS = [r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
            r"C:\Program Files\Google\Chrome\Application\chrome.exe"]
# снимок, подпись, цвет строки состояния, тёмный фон
SHOTS = [  # не больше 8: предел Google Play. Чат и отклики сняты на демо-данных (deploy/demo_seed.py сайта)
    ("1_feed", "Модели и блогеры<br>Таджикистана", "#fff", True),
    ("2_blogger", "Охваты и аудитория<br>видны в анкете", "#fff", False),
    ("3_catalog", "Каталог авторов<br>в вашем городе", "#0b0b0c", False),
    ("7_chat", "Договоритесь<br>о съёмке в чате", "#0b0b0c", False),
    ("8_replies", "Авторы сами<br>откликаются", "#0b0b0c", False),
    ("4_filters", "Фильтры по городу<br>и бюджету", "#0b0b0c", False),
    ("5_compare", "Сравните авторов<br>и их цены", "#0b0b0c", False),
    ("6_dates", "Свободные даты<br>и портфолио", "#0b0b0c", False),
]
uri = lambda p: (ROOT / p).as_uri()  # noqa: E731
CSS = f"""
@font-face{{font-family:M;src:url({uri('assets/fonts/montserrat-cyrillic.ttf')});font-weight:100 900}}
@font-face{{font-family:ML;src:url({uri('assets/fonts/montserrat-latin.ttf')});font-weight:100 900}}
@font-face{{font-family:F;src:url({uri('assets/fonts/libre-franklin-cyrillic.ttf')});font-weight:100 900}}
@font-face{{font-family:FL;src:url({uri('assets/fonts/libre-franklin-latin.ttf')});font-weight:100 900}}
*{{margin:0;box-sizing:border-box}} html,body{{width:100%;height:100%;overflow:hidden}}
h1{{font-family:M,ML;font-weight:800;letter-spacing:-.02em;line-height:1.14}}
/* телефон: --w — ширина экрана, все размеры внутри от неё (440 pt) */
.ph{{--u:calc(var(--w)/440);width:calc(var(--w) + 22*var(--u));padding:calc(11*var(--u));background:#0b0b0c;
  border-radius:calc(66*var(--u));box-shadow:0 0 0 calc(1.5*var(--u)) #3a3a3d,0 calc(18*var(--u)) calc(50*var(--u)) rgba(0,0,0,.26)}}
.sc{{position:relative;width:var(--w);aspect-ratio:1320/2868;border-radius:calc(55*var(--u));overflow:hidden}}
.sc img{{width:100%;height:100%;display:block}}
.t{{position:absolute;font:600 calc(17*var(--u))/1 FL,F;color:var(--c)}}
.st{{position:absolute;display:flex;align-items:center;gap:calc(6*var(--u));color:var(--c)}} .st svg{{height:calc(13*var(--u));display:block}}
.ios .t{{left:calc(52*var(--u));top:calc(24*var(--u))}} .ios .st{{right:calc(36*var(--u));top:calc(25*var(--u))}}
.ios .cam{{position:absolute;left:50%;top:calc(14*var(--u));width:calc(122*var(--u));height:calc(35*var(--u));margin-left:calc(-61*var(--u));border-radius:99px;background:#000}}
.and .t{{left:calc(34*var(--u));top:calc(24*var(--u));font-weight:500;font-size:calc(16*var(--u))}} .and .st{{right:calc(32*var(--u));top:calc(25*var(--u))}}
.and .cam{{position:absolute;left:50%;top:calc(18*var(--u));width:calc(26*var(--u));height:calc(26*var(--u));margin-left:calc(-13*var(--u));border-radius:50%;background:#000}}
"""
ICONS = """<svg viewBox="0 0 19 13" fill="currentColor"><rect y="8" width="3.4" height="5" rx="1"/><rect x="5.2" y="5.5" width="3.4" height="7.5" rx="1"/>
<rect x="10.4" y="2.8" width="3.4" height="10.2" rx="1"/><rect x="15.6" width="3.4" height="13" rx="1"/></svg>
<svg viewBox="0 0 18 13" fill="none" stroke="currentColor" stroke-width="2.1"><path d="M1 4.6a11.6 11.6 0 0 1 16 0M4 7.8a7.2 7.2 0 0 1 10 0"/><circle cx="9" cy="11" r="1.7" fill="currentColor" stroke="none"/></svg>
<svg viewBox="0 0 28 13"><rect x=".6" y=".6" width="23.8" height="11.8" rx="3.6" fill="none" stroke="currentColor" opacity=".45" stroke-width="1.1"/>
<rect x="2.2" y="2.2" width="20.6" height="8.6" rx="2.2" fill="currentColor"/><path d="M26 4.4v4.2c1-.3 1.6-1.1 1.6-2.1S27 4.700 26 4.400z" fill="currentColor" opacity=".5"/></svg>"""


def phone(shot, color, kind, width, extra=""):
    return (f'<div class="ph {kind}" style="--w:{width}px;--c:{color};{extra}"><div class="sc"><img src="{(HERE / "raw" / (shot + ".jpg")).as_uri()}">'
            f'<div class="cam"></div><div class="t">9:41</div><div class="st">{ICONS}</div></div></div>')


def poster(w, h, shot, caption, color, dark, kind):
    pw = int(w * .80) if kind == "ios" else int(w * .635)
    bg, fg = ("#0b0b0c", "#fff") if dark else ("#f2f1ef", "#0b0b0c")
    ph = pw * 2868 / 1320 + pw * .05
    gap = h * .035
    return f"""<body style="background:{bg};color:{fg};display:flex;flex-direction:column;align-items:center">
<div style="height:{h - ph - gap:.0f}px;display:flex;flex-direction:column;align-items:center;justify-content:center">
<i style="width:{w * .07:.0f}px;height:{w * .0085:.0f}px;border-radius:9px;background:#b5122f;margin-bottom:{w * .042:.0f}px"></i>
<h1 style="font-size:{w * .074:.0f}px;text-align:center">{caption}</h1></div>{phone(shot, color, kind, pw)}</body>"""


FEATURE = f"""<body style="background:radial-gradient(circle at 78% 60%,#3a0a14,#0b0b0c 62%);color:#fff;position:relative">
<img src="{uri('assets/brand/logo-horizontal-black.png')}" style="position:absolute;left:46px;top:46px;height:36px;filter:invert(1)">
<i style="position:absolute;left:56px;top:164px;width:40px;height:4px;border-radius:9px;background:#b5122f"></i>
<h1 style="position:absolute;left:56px;top:188px;font-size:42px;white-space:nowrap">Модели и блогеры<br>Таджикистана</h1>
<p style="position:absolute;left:56px;top:302px;width:430px;font:400 19px/1.45 F,FL;color:#d4d4d6">Анкеты авторов для съёмок и рекламы: фото, охваты, цены и свободные даты.</p>
<div style="position:absolute;left:788px;top:70px;transform:rotate(7deg)">{phone('2_blogger', '#fff', 'and', 210)}</div>
<div style="position:absolute;left:570px;top:36px;transform:rotate(-5deg)">{phone('1_feed', '#fff', 'and', 228)}</div></body>"""


def render(job):
    out, w, h, body = job
    exe = next(b for b in BROWSERS if Path(b).exists())
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        page, png = Path(tmp) / "p.html", Path(tmp) / "p.png"
        page.write_text(f'<!doctype html><html lang="ru"><meta charset="utf-8"><style>{CSS}</style>{body}</html>', encoding="utf-8")
        subprocess.run([exe, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--allow-file-access-from-files", "--force-device-scale-factor=1",
                        f"--user-data-dir={tmp}/u", f"--window-size={w},{h}", "--virtual-time-budget=4000", f"--screenshot={png}", page.as_uri()],
                       check=True, capture_output=True, timeout=90)
        with Image.open(png) as im:
            assert im.size == (w, h), (out, im.size)
            im.convert("RGB").save(out, optimize=True)  # без альфа-канала: его не принимают оба магазина
    return out


def main():
    jobs = [(PLAY / "featureGraphic.png", 1024, 500, FEATURE)]
    for n, (shot, caption, color, dark) in enumerate(SHOTS, 1):
        for tag, w, h in (("iphone69", 1320, 2868), ("iphone65", 1284, 2778)):
            jobs.append((IOS / f"{n}_{tag}_{n}.png", w, h, poster(w, h, shot, caption, color, dark, "ios")))
        jobs.append((PLAY / "phoneScreenshots" / f"{n}.png", 1080, 1920, poster(1080, 1920, shot, caption, color, dark, "and")))
    with ThreadPoolExecutor(4) as pool:
        for out in pool.map(render, jobs):
            print(out.relative_to(ROOT))


if __name__ == "__main__":
    main()
