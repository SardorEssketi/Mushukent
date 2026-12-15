"""Build the three static Mushukistan homepages with Python 3.10+."""

from __future__ import annotations

import hashlib
import html
import json
import shutil
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "dist"
BASE = "https://mushukistan.uz"
DEFAULT_LANG = "ru"
PATHS = {"ru": "/", "en": "/en/", "uz": "/uz/"}
PLAY_URL = "https://play.google.com/store/apps/details?id=uz.mushukistan.app"

CONTENT = {
    "en": {
        "title": "Mushukistan — Cats, Lost Pets & Pet Community in Uzbekistan",
        "description": "Discover cats, help lost pets, find veterinary services, and connect with animal lovers in Uzbekistan through Mushukistan.",
        "nav": ["About", "Features", "Mission"], "open": "Open app", "open_short": "Open", "theme": "Switch color theme", "menu": "Open menu", "close_menu": "Close menu", "navigation": "Main navigation", "skip": "Skip to content",
        "hero": "The cats of Tashkent.", "hero_second": "On one map.",
        "intro": "A feed and a map of the street cats in your neighborhood. Help them, look for lost pets, find them a home.",
        "play": "Download for Android", "browser": "Open in browser", "map": "Explore map",
        "about_kicker": "What is Mushukistan?", "about_title": "Every act of care makes a difference.",
        "about_body": "Mushukistan brings cat observations, lost pet alerts, rehoming posts, nearby pet care places, and community conversations into one shared space. Start by exploring what is happening around you.",
        "features_kicker": "Made for real moments", "features_title": "From a sighting to a helping hand.",
        "features": [
            ("01", "See the city differently", "Find cats and community observations on an interactive map.", "/map", "Open the map"),
            ("02", "Help a lost pet get home", "Browse lost pet alerts and connect with owners when you can help.", "/feed", "See the feed"),
            ("03", "Share when help is needed", "Post an observation about an animal that needs assistance and give neighbors a place to respond.", "/feed", "Explore posts"),
            ("04", "Find nearby pet care", "Look for veterinary clinics, veterinary pharmacies, and pet stores in the map's place layers.", "/map", "Browse places"),
            ("05", "Be part of the conversation", "Follow community posts, leave a comment, and share useful information.", "/feed", "Meet the community"),
            ("06", "Help pets find a new home", "Browse rehoming posts and reach out when you can offer a caring home.", "/feed", "Browse rehoming posts"),
        ],
        "how_title": "How it works",
        "steps": [
            ("Mark", "A photo of the cat and a point on the map. Neighbors will know it by name."),
            ("Help", "Need food or a vet? People nearby will see the post."),
            ("Find", "Lost pets, and cats looking for a home."),
        ],
        "mission_kicker": "Our mission", "mission_title": "Care begins close to home.",
        "mission_body": "Mushukistan makes animal care more visible and accessible in Uzbekistan. An observation, a timely reply, or a shared lost pet alert helps neighbors act together.",
        "closing_kicker": "There is room for you here", "closing_title": "Discover the world of cats around you.",
        "closing_body": "Explore the community, find local pet care, and take part when you are ready.",
        "showcase_title": "Mushukistan in action",
        "showcase_label": "Application screenshots", "showcase_hint": "Swipe or use the arrow keys to explore all four screens.",
        "screens": [
            ("map", "Map", "Find pet services around Tashkent.", "Mushukistan map of Tashkent with cat pins, a lost-pet pin and layer filters"),
            ("feed", "Community feed", "Browse posts and observations from the community.", "Mushukistan feed with a cat post, its actions and the filter chips; demo data"),
            ("leaderboard", "Leaderboard", "See participation across the community.", "Mushukistan leaderboard with period filters and post counts; demo accounts"),
            ("profile", "Your profile", "View your activity and find your account settings.", "Mushukistan profile with activity counts, a photo grid of posts and account links; demo account"),
        ],
        "footer_tag": "A community for cats and the people who care for them.", "country": "Uzbekistan", "home": "Home", "app": "Application", "privacy": "Privacy policy", "terms": "Terms of service", "deletion": "Account deletion", "contact": "Contact", "language": "Language",
    },
    "ru": {
        "title": "Mushukistan — кошки, потерявшиеся питомцы и сообщество в Узбекистане",
        "description": "Находите кошек поблизости, помогайте искать потерявшихся питомцев, находите ветеринарные услуги и общайтесь с любителями животных в Узбекистане.",
        "nav": ["О проекте", "Возможности", "Миссия"], "open": "Открыть приложение", "open_short": "Открыть", "theme": "Сменить тему", "menu": "Открыть меню", "close_menu": "Закрыть меню", "navigation": "Основная навигация", "skip": "Перейти к содержимому",
        "hero": "Коты Ташкента.", "hero_second": "На одной карте.",
        "intro": "Лента и карта уличных котов вашего района. Помогайте, ищите потерявшихся, пристраивайте.",
        "play": "Скачать для Android", "browser": "Открыть в браузере", "map": "Открыть карту",
        "about_kicker": "Что такое Mushukistan?", "about_title": "Каждый добрый поступок имеет значение.",
        "about_body": "Mushukistan объединяет наблюдения за кошками, объявления о пропавших питомцах, поиск нового дома, полезные места рядом и общение в одном пространстве. Начните с того, что происходит вокруг вас.",
        "features_kicker": "Для реальных ситуаций", "features_title": "От встречи до помощи.",
        "features": [
            ("01", "Взгляните на город иначе", "Находите кошек и наблюдения сообщества на интерактивной карте.", "/map", "Открыть карту"),
            ("02", "Помогите питомцу вернуться домой", "Смотрите объявления о пропавших питомцах и связывайтесь с владельцами, если можете помочь.", "/feed", "Смотреть ленту"),
            ("03", "Расскажите, если нужна помощь", "Опубликуйте наблюдение о животном, которому нужна помощь, чтобы соседи смогли откликнуться.", "/feed", "Смотреть публикации"),
            ("04", "Найдите помощь поблизости", "Ищите ветеринарные клиники, ветаптеки и зоомагазины на карте.", "/map", "Найти места"),
            ("05", "Станьте частью сообщества", "Читайте публикации, оставляйте комментарии и делитесь полезной информацией.", "/feed", "Открыть сообщество"),
            ("06", "Помогите найти новый дом", "Смотрите объявления о поиске дома и связывайтесь с владельцами, если готовы принять питомца.", "/feed", "Смотреть объявления"),
        ],
        "how_title": "Как это работает",
        "steps": [
            ("Отмечайте", "Фото кота и точка на карте. Соседи узнают его по имени."),
            ("Помогайте", "Нужен корм или врач? Пост увидят люди рядом."),
            ("Находите", "Потерявшихся питомцев и котов, которые ищут дом."),
        ],
        "mission_kicker": "Наша миссия", "mission_title": "Забота начинается рядом.",
        "mission_body": "Mushukistan делает заботу о животных заметнее и доступнее в Узбекистане. Наблюдение, своевременный ответ или объявление о пропаже помогают людям действовать вместе.",
        "closing_kicker": "Здесь есть место и для вас", "closing_title": "Откройте мир кошек рядом с вами.",
        "closing_body": "Исследуйте сообщество, находите помощь рядом и присоединяйтесь, когда будете готовы.",
        "showcase_title": "Мушукистан в действии",
        "showcase_label": "Скриншоты приложения", "showcase_hint": "Листайте или используйте клавиши со стрелками, чтобы увидеть все четыре экрана.",
        "screens": [
            ("map", "Карта", "Находите места для заботы о питомцах в Ташкенте.", "Карта Ташкента в Mushukistan с отметками кошек, отметкой потерянного питомца и фильтрами слоёв"),
            ("feed", "Лента сообщества", "Читайте публикации и наблюдения сообщества.", "Лента Mushukistan с постом о кошке, действиями и фильтрами; демонстрационные данные"),
            ("leaderboard", "Лидеры", "Следите за активностью участников.", "Рейтинг Mushukistan с фильтрами периода и числом постов; демонстрационные аккаунты"),
            ("profile", "Ваш профиль", "Просматривайте свою активность и настройки аккаунта.", "Профиль Mushukistan со счётчиками активности, сеткой фото постов и разделами аккаунта; демонстрационный аккаунт"),
        ],
        "footer_tag": "Сообщество для кошек и людей, которым они небезразличны.", "country": "Узбекистан", "home": "Главная", "app": "Приложение", "privacy": "Политика конфиденциальности", "terms": "Условия использования", "deletion": "Удаление аккаунта", "contact": "Связаться", "language": "Язык",
    },
    "uz": {
        "title": "Mushukistan — Oʻzbekistondagi mushuklar, yoʻqolgan uy hayvonlari va hamjamiyat",
        "description": "Mushukistan orqali yaqin atrofdagi mushuklarni toping, yoʻqolgan hayvonlarga yordam bering, veterinariya xizmatlarini izlang va Oʻzbekistondagi hamjamiyatga qoʻshiling.",
        "nav": ["Biz haqimizda", "Imkoniyatlar", "Maqsadimiz"], "open": "Ilovani ochish", "open_short": "Ochish", "theme": "Rang mavzusini almashtirish", "menu": "Menyuni ochish", "close_menu": "Menyuni yopish", "navigation": "Asosiy navigatsiya", "skip": "Asosiy mazmunga oʻtish",
        "hero": "Toshkent mushuklari.", "hero_second": "Bitta xaritada.",
        "intro": "Mahallangizdagi koʻcha mushuklari tasmasi va xaritasi. Yordam bering, yoʻqolganlarni izlang, yangi uy toping.",
        "play": "Android uchun yuklab olish", "browser": "Brauzerda ochish", "map": "Xaritani ochish",
        "about_kicker": "Mushukistan nima?", "about_title": "Har bir ezgu ishning ahamiyati bor.",
        "about_body": "Mushukistan mushuklar haqidagi kuzatuvlar, yoʻqolgan hayvonlar eʼlonlari, yangi uy qidirish, yaqin atrofdagi foydali joylar va suhbatlarni bir joyga jamlaydi. Atrofingizda nimalar boʻlayotganini koʻrishdan boshlang.",
        "features_kicker": "Haqiqiy vaziyatlar uchun", "features_title": "Uchrashuvdan yordamgacha.",
        "features": [
            ("01", "Shaharni boshqacha koʻring", "Interaktiv xaritada mushuklar va hamjamiyat kuzatuvlarini toping.", "/map", "Xaritani ochish"),
            ("02", "Yoʻqolgan hayvonga uyga qaytishda yordam bering", "Yoʻqolgan hayvonlar haqidagi eʼlonlarni koʻring va yordam bera olsangiz, egasi bilan bogʻlaning.", "/feed", "Tasmaga oʻtish"),
            ("03", "Yordam kerak boʻlsa, xabar bering", "Yordamga muhtoj hayvon haqida kuzatuv joylang, qoʻshnilar javob bera olsin.", "/feed", "Postlarni koʻrish"),
            ("04", "Yaqin atrofda yordam toping", "Xaritada veterinariya klinikalari, vetdorixonalar va hayvonlar doʻkonlarini izlang.", "/map", "Joylarni koʻrish"),
            ("05", "Suhbatga qoʻshiling", "Hamjamiyat postlarini oʻqing, izoh qoldiring va foydali maʼlumot ulashing.", "/feed", "Hamjamiyatni ochish"),
            ("06", "Hayvonlarga yangi uy topishga koʻmaklashing", "Yangi uy qidirilayotgan hayvonlar eʼlonlarini koʻring va yordam bera olsangiz bogʻlaning.", "/feed", "Eʼlonlarni koʻrish"),
        ],
        "how_title": "Bu qanday ishlaydi",
        "steps": [
            ("Belgilang", "Mushuk surati va xaritadagi nuqta. Qoʻshnilar uni ismidan taniydi."),
            ("Yordam bering", "Yem yoki veterinar kerakmi? Postni yaqin atrofdagilar koʻradi."),
            ("Toping", "Yoʻqolgan uy hayvonlari va uy izlayotgan mushuklar."),
        ],
        "mission_kicker": "Maqsadimiz", "mission_title": "Gʻamxoʻrlik yonimizdan boshlanadi.",
        "mission_body": "Mushukistan Oʻzbekistonda hayvonlarning ehtiyojlarini koʻrish va ularga yordam berishni osonlashtiradi. Kuzatuv, oʻz vaqtida berilgan javob yoki yoʻqolgan hayvon haqidagi eʼlon odamlarni birlashtiradi.",
        "closing_kicker": "Siz uchun ham joy bor", "closing_title": "Yaqiningizdagi mushuklar olamini kashf eting.",
        "closing_body": "Hamjamiyatni kashf eting, yaqin atrofdagi yordamni toping va tayyor boʻlganingizda qoʻshiling.",
        "showcase_title": "Mushukistan amalda",
        "showcase_label": "Ilova ekranlari", "showcase_hint": "Toʻrtta ekranni koʻrish uchun suring yoki strelka tugmalaridan foydalaning.",
        "screens": [
            ("map", "Xarita", "Toshkentdagi hayvonlar uchun foydali joylarni toping.", "Mushukistan xaritasida Toshkent: mushuklar belgilari, yoʻqolgan jonivor belgisi va qatlam filtrlari"),
            ("feed", "Hamjamiyat tasmasi", "Hamjamiyat postlari va kuzatuvlarini koʻring.", "Mushukistan tasmasida mushuk posti, amallar va filtrlar; namunaviy maʼlumotlar"),
            ("leaderboard", "Yetakchilar", "Hamjamiyatdagi ishtirok va faollikni koʻring.", "Mushukistan reytingida davr filtrlari va postlar soni; namunaviy hisoblar"),
            ("profile", "Profilingiz", "Faolligingizni koʻring va hisob sozlamalarini toping.", "Mushukistan profilida faollik hisoblagichlari, postlar suratlari toʻri va hisob boʻlimlari; namunaviy hisob"),
        ],
        "footer_tag": "Mushuklar va ularga befarq boʻlmagan insonlar hamjamiyati.", "country": "Oʻzbekiston", "home": "Bosh sahifa", "app": "Ilova", "privacy": "Maxfiylik siyosati", "terms": "Foydalanish shartlari", "deletion": "Hisobni oʻchirish", "contact": "Bogʻlanish", "language": "Til",
    },
}


def e(value: str) -> str:
    return html.escape(value, quote=True)


def asset(name: str, content: bytes) -> str:
    digest = hashlib.sha256(content).hexdigest()[:12]
    filename = f"{Path(name).stem}.{digest}{Path(name).suffix}"
    (OUT / "landing-assets" / filename).write_bytes(content)
    return "/landing-assets/" + filename


def favicon_ico(png: bytes) -> bytes:
    """Wrap the existing square logo PNG in a one-image ICO container (no re-encoding).

    `/favicon.ico` is requested by crawlers and browsers regardless of the page's
    `<link rel="icon">`; serving the real icon there keeps it from falling through to
    the Flutter HTML shell. PNG-compressed ICO entries are the standard format since
    Windows Vista and are supported by browsers and Google.
    """
    if png[:8] != b"\x89PNG\r\n\x1a\n" or png[12:16] != b"IHDR":
        raise ValueError("favicon source must be a PNG")
    width, height = struct.unpack(">II", png[16:24])
    if width != height or not 16 <= width <= 256:
        raise ValueError(f"favicon source must be square and 16-256 px, got {width}x{height}")
    size = width % 256  # 0 means 256 in an ICO directory entry
    header = struct.pack("<HHH", 0, 1, 1)
    entry = struct.pack("<BBBBHHII", size, size, 0, 0, 1, 32, len(png), 6 + 16)
    return header + entry + png


def screenshot_assets() -> dict:
    source = ROOT / "src/screenshots"
    reviewed = json.loads((source / "publication.json").read_text(encoding="utf-8"))
    names = ("map", "feed", "leaderboard", "profile")
    expected = {f"app-{lang}-{name}-{width}.{ext}" for lang in CONTENT for name in names
                for width in (270, 540) for ext in ("webp", "jpg")}
    assert set(reviewed["variants"]) == expected, "Screenshot allowlist changed; review required"
    # One set per page language: each page shows the app in its own language.
    result = {}
    for lang in CONTENT:
        result[lang] = {}
        for name in names:
            result[lang][name] = {}
            for extension in ("webp", "jpg"):
                result[lang][name][extension] = {}
                for width in (270, 540):
                    filename = f"app-{lang}-{name}-{width}.{extension}"
                    data = (source / filename).read_bytes()
                    assert hashlib.sha256(data).hexdigest() == reviewed["variants"][filename]["sha256"], filename
                    result[lang][name][extension][width] = asset(filename, data)
    return result


def app_choices(c: dict) -> str:
    """Two ways in: the Android app from Google Play (primary) or the web app (tonal)."""
    return (f'<div class="app-choices"><a class="button button-primary" href="{PLAY_URL}">{e(c["play"])}</a>'
            f'<a class="button button-tonal" href="/feed">{e(c["browser"])}</a></div>')


def page(lang: str, c: dict, assets: dict[str, str]) -> str:
    path = PATHS[lang]
    hreflang = "\n".join(f'<link rel="alternate" hreflang="{code}" href="{BASE}{url}">' for code, url in [("ru", "/"), ("en", "/en/"), ("uz", "/uz/"), ("x-default", "/")])
    links = "".join(f'<a href="{url}" hreflang="{code}" lang="{code}" aria-current="{"page" if code == lang else "false"}">{label}</a>' for code, url, label in [("ru", "/", "RU"), ("en", "/en/", "EN"), ("uz", "/uz/", "UZ")])
    features = "\n".join(f'<article class="feature"><span class="feature-number">{n}</span><div><h3>{e(title)}</h3><p>{e(body)}</p><a class="text-link" href="{url}">{e(action)}</a></div></article>' for n, title, body, url, action in c["features"])
    steps = "\n".join(f'<li><span class="step-number" aria-hidden="true">0{i}</span><h3>{e(title)}</h3><p>{e(body)}</p></li>' for i, (title, body) in enumerate(c["steps"], 1))
    screens = []
    sizes = "(max-width: 1100px) 280px, (min-width: 1248px) 291px, calc((100vw - 84px) / 4)"
    for name, title, caption, alt in c["screens"]:
        files = assets["screens"][lang][name]
        webp = ", ".join(f"{files['webp'][width]} {width}w" for width in (270, 540))
        jpeg = ", ".join(f"{files['jpg'][width]} {width}w" for width in (270, 540))
        screens.append(f'''<li class="showcase-screen" id="screen-{name}"><figure><div class="phone-preview"><picture><source type="image/webp" srcset="{webp}" sizes="{sizes}"><img src="{files['jpg'][540]}" srcset="{jpeg}" sizes="{sizes}" width="540" height="1106" alt="{e(alt)}" loading="lazy" decoding="async"></picture></div><figcaption><h3>{e(title)}</h3><p>{e(caption)}</p></figcaption></figure></li>''')
    showcase = "\n".join(screens)
    structured = json.dumps([
        {"@context": "https://schema.org", "@type": "Organization", "name": "Mushukistan", "url": BASE, "logo": BASE + assets["logo"]},
        {"@context": "https://schema.org", "@type": "WebSite", "name": "Mushukistan", "url": BASE, "inLanguage": ["en", "ru", "uz"]},
    ], ensure_ascii=False).replace("<", "\\u003c")
    return f'''<!doctype html>
<html lang="{lang}" data-theme="auto">
<head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark"><meta name="theme-color" content="#ffffff" media="(prefers-color-scheme: light)"><meta name="theme-color" content="#0f0f10" media="(prefers-color-scheme: dark)">
  <title>{e(c['title'])}</title><meta name="description" content="{e(c['description'])}">
  <link rel="canonical" href="{BASE}{path}">
  {hreflang}
  <meta property="og:type" content="website"><meta property="og:site_name" content="Mushukistan"><meta property="og:locale" content="{'en_US' if lang == 'en' else 'ru_RU' if lang == 'ru' else 'uz_UZ'}">
  <meta property="og:title" content="{e(c['title'])}"><meta property="og:description" content="{e(c['description'])}"><meta property="og:url" content="{BASE}{path}"><meta property="og:image" content="{BASE}{assets['social'][lang]}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="{e(c['footer_tag'])}">
  <meta name="twitter:card" content="summary_large_image"><meta name="twitter:title" content="{e(c['title'])}"><meta name="twitter:description" content="{e(c['description'])}"><meta name="twitter:image" content="{BASE}{assets['social'][lang]}">
  <link rel="icon" type="image/png" href="{assets['logo']}"><link rel="preload" as="font" type="font/ttf" href="{assets['font']}" crossorigin>
  <link rel="stylesheet" href="{assets['css']}"><script src="{assets['js']}" defer></script>
  <script type="application/ld+json">{structured}</script>
  <noscript><style>.theme-toggle,.menu-toggle{{display:none!important}}@media(max-width:900px){{.mobile-nav[hidden]{{display:flex!important}}}}</style></noscript>
</head>
<body>
  <a class="skip-link" href="#main">{e(c['skip'])}</a>
  <header class="site-header"><div class="container header-inner">
    <a class="brand" href="{path}" aria-label="Mushukistan — {e(c['home'])}">Mushukistan<span class="brand-dot" aria-hidden="true">.</span></a>
    <nav class="desktop-nav" aria-label="{e(c['navigation'])}"><a href="#about">{e(c['nav'][0])}</a><a href="#features">{e(c['nav'][1])}</a><a href="#mission">{e(c['nav'][2])}</a></nav>
    <div class="header-actions"><div class="language" role="group" aria-label="{e(c['language'])}">{links}</div><button class="theme-toggle" type="button" aria-pressed="false" aria-label="{e(c['theme'])}" title="{e(c['theme'])}"><svg viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 2.5v2m0 15v2m9.5-9.5h-2m-15 0h-2m16.22-6.72-1.42 1.42M6.7 17.3l-1.42 1.42m13.44 0-1.42-1.42M6.7 6.7 5.28 5.28M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg></button><a class="button button-small header-cta header-open" href="/feed" aria-label="{e(c['open'])}">{e(c['open_short'])}</a><button class="menu-toggle" type="button" aria-label="{e(c['menu'])}" data-open-label="{e(c['menu'])}" data-close-label="{e(c['close_menu'])}" aria-expanded="false" aria-controls="mobile-nav"><span></span><span></span></button></div>
  </div><nav id="mobile-nav" class="mobile-nav container" aria-label="{e(c['navigation'])}" hidden><a href="#about">{e(c['nav'][0])}</a><a href="#features">{e(c['nav'][1])}</a><a href="#mission">{e(c['nav'][2])}</a><div class="mobile-languages" role="group" aria-label="{e(c['language'])}">{links}</div>{app_choices(c)}</nav></header>
  <main id="main"><section class="hero"><div class="container"><h1>{e(c['hero'])}<br><span class="hero-second">{e(c['hero_second'])}</span></h1><p class="hero-intro">{e(c['intro'])}</p><div class="hero-actions">{app_choices(c)}</div></div></section>
  <section id="showcase" class="showcase" aria-labelledby="showcase-title"><div class="container"><h2 id="showcase-title" class="visually-hidden">{e(c['showcase_title'])}</h2><ol class="showcase-gallery" tabindex="0" aria-label="{e(c['showcase_label'])}" aria-describedby="showcase-hint">{showcase}</ol><p id="showcase-hint" class="showcase-hint">{e(c['showcase_hint'])}</p></div></section>
  <section id="how" class="how" aria-labelledby="how-title"><div class="container"><h2 id="how-title" class="visually-hidden">{e(c['how_title'])}</h2><ol class="steps">{steps}</ol></div></section>
  <section id="about" class="about section"><div class="container about-grid"><div><p class="section-kicker">{e(c['about_kicker'])}</p><h2>{e(c['about_title'])}</h2></div><div class="about-body"><p>{e(c['about_body'])}</p></div></div></section>
  <section id="features" class="features section"><div class="container"><div class="section-heading"><p class="section-kicker">{e(c['features_kicker'])}</p><h2>{e(c['features_title'])}</h2></div><div class="feature-grid">{features}</div></div></section>
  <section id="mission" class="mission section"><div class="container mission-panel"><div class="mission-symbol" aria-hidden="true"><svg viewBox="0 0 180 180" fill="none"><circle cx="90" cy="90" r="75" fill="var(--bg)"/><path d="M36 103C28 62 55 35 90 35s63 27 54 68" stroke="var(--muted)" stroke-width="2" stroke-dasharray="3 7" stroke-linecap="round"/><circle cx="36" cy="106" r="8" fill="var(--ink)"/><circle cx="144" cy="106" r="8" fill="var(--ink)"/><circle cx="90" cy="35" r="6" fill="var(--accent)"/><path d="M63 126c8-5 14-18 27-18s19 13 27 18c8 7 1 17-8 16-12-3-26-3-38 0-9 1-16-9-8-16Z" fill="var(--ink)"/><ellipse cx="65" cy="91" rx="9" ry="12" transform="rotate(-24 65 91)" fill="var(--ink)"/><ellipse cx="83" cy="81" rx="8" ry="12" transform="rotate(-8 83 81)" fill="var(--ink)"/><ellipse cx="103" cy="82" rx="8" ry="12" transform="rotate(8 103 82)" fill="var(--ink)"/><ellipse cx="120" cy="94" rx="9" ry="12" transform="rotate(24 120 94)" fill="var(--ink)"/></svg></div><div><p class="section-kicker">{e(c['mission_kicker'])}</p><h2>{e(c['mission_title'])}</h2><p>{e(c['mission_body'])}</p></div></div></section>
  <section class="final-cta section"><div class="container"><p class="section-kicker">{e(c['closing_kicker'])}</p><h2>{e(c['closing_title'])}</h2><p>{e(c['closing_body'])}</p>{app_choices(c)}</div></section></main>
  <footer class="site-footer"><div class="container footer-top"><div><a class="brand" href="{path}">Mushukistan<span class="brand-dot" aria-hidden="true">.</span></a><p>{e(c['footer_tag'])}</p></div><nav aria-label="{e(c['navigation'])}"><a href="{path}">{e(c['home'])}</a><a href="/feed">{e(c['app'])}</a><a href="/map">{e(c['map'])}</a><a href="/privacy">{e(c['privacy'])}</a><a href="/legal/terms">{e(c['terms'])}</a><a href="/delete-account">{e(c['deletion'])}</a><a href="mailto:sardor.datascience@gmail.com">{e(c['contact'])}</a></nav></div><div class="container footer-bottom"><span>© Mushukistan</span><span>{e(c['footer_tag'])}</span></div></footer>
</body></html>'''


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    (OUT / "landing-assets").mkdir(parents=True)
    font_url = asset("onest.ttf", (ROOT / "src/onest.ttf").read_bytes())
    assets = {
        "font": font_url,
        "css": asset("site.css", (ROOT / "src/site.css").read_text(encoding="utf-8").replace("__FONT__", font_url).encode("utf-8")),
        "js": asset("site.js", (ROOT / "src/site.js").read_bytes()),
        "social": {lang: asset(f"social-{lang}.png", (ROOT / f"src/social-{lang}.png").read_bytes()) for lang in CONTENT},
        "logo": asset("logo.png", (ROOT / "src/logo.png").read_bytes()),
        "screens": screenshot_assets(),
    }
    for lang, content in CONTENT.items():
        target = OUT if lang == DEFAULT_LANG else OUT / lang
        target.mkdir(parents=True, exist_ok=True)
        (target / "index.html").write_text(page(lang, content, assets), encoding="utf-8")
    # Stable, unhashed URL: Nginx serves it at /favicon.ico (see infrastructure/nginx).
    (OUT / "favicon.ico").write_bytes(favicon_ico((ROOT / "src/logo.png").read_bytes()))
    (OUT / "robots.txt").write_text("User-agent: *\nAllow: /\nSitemap: https://mushukistan.uz/sitemap.xml\n", encoding="utf-8")
    urls = "".join(f"<url><loc>{BASE}{path}</loc></url>" for path in ["/", "/en/", "/uz/"])
    (OUT / "sitemap.xml").write_text(f'<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">{urls}</urlset>', encoding="utf-8")
    print(f"Built {OUT}")


if __name__ == "__main__":
    main()
