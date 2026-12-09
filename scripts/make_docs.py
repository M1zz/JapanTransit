#!/usr/bin/env python3
"""docs/ 의 지원 · 개인정보 페이지를 만든다 (GitHub Pages). 한국어는 docs/, 영어는 docs/en/.

    python3 scripts/make_docs.py

소개 페이지(index.html)는 공용 생성기가 만든다: DeployBar/scripts/sitegen/sitegen.py (글은 docs/site/).
"""
from pathlib import Path

BASE = "https://m1zz.github.io/JapanTransit/"
DOCS = Path(__file__).resolve().parent.parent / "docs"

# 언어마다: 폴더, 이름, 머리글, 메뉴, 맺음말
LANGS = {
    "ko": {
        "dir": "", "name": "한국어", "app": "일본길찾기", "tagline": "일본 지하철, 이 열차 타도 될까",
        "icon_alt": "일본길찾기 앱 아이콘", "nav_label": "페이지", "lang_label": "언어",
        "pages": [("index.html", "홈"), ("support.html", "지원"), ("privacy.html", "개인정보 처리방침")],
        "contact": '궁금한 점이나 틀린 역 정보는 <a href="mailto:leeo@kakao.com">leeo@kakao.com</a> 으로 보내 주세요.',
    },
    "en": {
        "dir": "en/", "name": "English", "app": "Japan Transit", "tagline": "Japan's subway: is this my train?",
        "icon_alt": "Japan Transit app icon", "nav_label": "Pages", "lang_label": "Language",
        "pages": [("index.html", "Home"), ("support.html", "Support"), ("privacy.html", "Privacy Policy")],
        "contact": 'Questions or wrong station info? Email <a href="mailto:leeo@kakao.com">leeo@kakao.com</a>.',
    },
}


def url(lang, name):
    return BASE + LANGS[lang]["dir"] + ("" if name == "index.html" else name)


def page(lang, name, title, description, body):
    L = LANGS[lang]
    up = "../" if L["dir"] else ""
    nav = "\n".join(
        f'    <a href="{n}"' + (' aria-current="page"' if n == name else "") + f">{label}</a>"
        for n, label in L["pages"]
    )
    alternates = "\n".join(f'<link rel="alternate" hreflang="{code}" href="{url(code, name)}">' for code in LANGS)
    switch = " · ".join(
        f'<a href="{up}{LANGS[code]["dir"]}{name}" hreflang="{code}" lang="{code}"'
        + (' aria-current="page"' if code == lang else "") + f'>{LANGS[code]["name"]}</a>'
        for code in LANGS
    )
    pages = dict(L["pages"])
    return f"""<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{title}</title>
<meta name="description" content="{description}">
<link rel="canonical" href="{url(lang, name)}">
{alternates}
<link rel="stylesheet" href="{up}style.css">
<link rel="icon" href="{up}icon.png">
<link rel="apple-touch-icon" href="{up}icon.png">
</head>
<body>
<div class="container">

  <header class="site">
    <img src="{up}icon.png" alt="{L["icon_alt"]}">
    <div>
      <div class="title">{L["app"]}</div>
      <div class="subtitle">{L["tagline"]}</div>
    </div>
  </header>

  <nav class="pages" aria-label="{L["nav_label"]}">
{nav}
  </nav>

  <main>
{body}
    <div class="contact">
      {L["contact"]}
    </div>
  </main>

  <footer class="site">
    © 2026 Leeo · <a href="support.html">{pages["support.html"]}</a> · <a href="privacy.html">{pages["privacy.html"]}</a>
    <nav aria-label="{L["lang_label"]}">{switch}</nav>
  </footer>
</div>
</body>
</html>
"""


SUPPORT = """    <h1>지원</h1>
    <p class="lead">자주 묻는 질문을 먼저 확인해 보세요.</p>

    <div class="card">
      <h3>카메라 확인은 어떻게 쓰나요?</h3>
      <p>경로를 연 뒤 타는 구간의 "승강장에서 열차 비춰 보기"를 누르고, 승강장의 전광판이나 열차 앞의 행선지 표시를 화면에 크게 비춰 주세요.</p>
      <ul>
        <li>초록이면 타도 되는 열차, 빨강이면 반대 방향이거나 내 역에 서지 않는 열차입니다.</li>
        <li>어둡거나 멀거나 비스듬하면 읽기 어렵습니다. 가까이서 정면으로 비춰 보세요.</li>
        <li>결과는 참고용입니다. 헷갈리면 역의 표지판과 안내도 함께 확인해 주세요.</li>
      </ul>
    </div>

    <div class="card">
      <h3>가고 싶은 곳이 어느 역인지 모르겠어요</h3>
      <p>역 고르기 화면에서 관광지 이름을 한국어나 일본어로 찾아보세요. 가까운 역과 걸어가는 시간이 함께 나옵니다. 위쪽의 "지도"로 바꾸면 관광지와 역을 지도에서 함께 볼 수 있습니다.</p>
    </div>

    <div class="card">
      <h3>다른 도시로 가는 길은 안 나와요</h3>
      <p>지금은 같은 도시 안의 지하철과 전철만 잇습니다. 도쿄에서 오사카처럼 신칸센으로 가는 길은 아직 안내하지 않습니다.</p>
    </div>

    <div class="card">
      <h3>시간이 실제와 달라요</h3>
      <p>걸리는 시간은 역 사이 거리로 어림한 값입니다. 실제 시간표와 운행 상황은 역의 안내를 따라 주세요.</p>
    </div>

    <div class="card">
      <h3>왜 위치와 카메라 권한이 필요한가요?</h3>
      <ul>
        <li><strong>위치</strong>: 내 근처 역을 찾을 때만 씁니다.</li>
        <li><strong>카메라</strong>: 전광판과 열차 앞 표시를 읽을 때만 씁니다.</li>
      </ul>
      <p>둘 다 허용하지 않아도 역을 직접 골라 길 안내를 쓸 수 있습니다.</p>
    </div>

    <div class="card">
      <h3>인터넷이 없어도 되나요?</h3>
      <p>네. 노선과 관광지 정보가 앱 안에 들어 있어 길 찾기와 카메라 확인 모두 인터넷 없이 됩니다.</p>
    </div>

    <div class="card">
      <h3>역이나 노선이 없어요</h3>
      <p>역 이름과 노선을 메일로 알려 주시면 다음 업데이트에 반영하겠습니다.</p>
    </div>
"""

PRIVACY = """    <h1>개인정보 처리방침</h1>
    <p class="lead">일본길찾기는 개인정보를 모으지 않습니다.</p>

    <div class="card">
      <h3>모으는 정보</h3>
      <p>없습니다. 회원가입, 광고, 이용 통계가 없고 앱이 인터넷으로 정보를 보내지 않습니다.</p>
    </div>

    <div class="card">
      <h3>위치</h3>
      <p>"내 근처 역"을 누를 때 가까운 역을 찾는 데만 씁니다. 위치는 기기 안에서만 쓰이고 저장하거나 보내지 않습니다.</p>
    </div>

    <div class="card">
      <h3>카메라</h3>
      <p>전광판과 열차 앞 표시의 글자를 읽는 데만 씁니다. 글자 인식은 기기 안에서 이뤄지고 사진이나 영상을 저장하거나 보내지 않습니다.</p>
    </div>

    <div class="card">
      <h3>기기에 남는 것</h3>
      <p>마지막으로 고른 출발역과 도착역, 노선 탭에서 고른 도시만 기기 안에 남습니다. 앱을 지우면 함께 지워집니다.</p>
    </div>

    <div class="card">
      <h3>바뀔 때</h3>
      <p>이 방침이 바뀌면 이 페이지에 먼저 알립니다.</p>
      <p>시행일: 2026년 10월 27일</p>
    </div>
"""


SUPPORT_EN = """    <h1>Support</h1>
    <p class="lead">Check the common questions first.</p>

    <div class="card">
      <h3>How do I use the camera check?</h3>
      <p>Open a route, tap "Check with Camera" on the leg you're boarding, and fill the screen with the departure board or the destination shown on the front of the train.</p>
      <ul>
        <li>Green means it's your train. Red means it's going the wrong way or won't stop at your station.</li>
        <li>Dark, distant or angled text is hard to read. Get closer and point straight at it.</li>
        <li>Treat the result as a guide. If you're unsure, check the station signs and announcements too.</li>
      </ul>
    </div>

    <div class="card">
      <h3>I don't know which station is closest to where I'm going</h3>
      <p>Search the sight's name in English or Japanese on the station picker. You'll see the nearby stations and the walk time. Switch to "Map" at the top to see sights and stations together.</p>
    </div>

    <div class="card">
      <h3>Routes to other cities don't show up</h3>
      <p>For now, routes connect subways and trains within one city. Trips between cities, like Tokyo to Osaka on the Shinkansen, aren't covered yet.</p>
    </div>

    <div class="card">
      <h3>The travel time is different from reality</h3>
      <p>Travel times are estimated from the distance between stations. Follow the station's own information for actual timetables and service status.</p>
    </div>

    <div class="card">
      <h3>Why does the app ask for location and camera?</h3>
      <ul>
        <li><strong>Location</strong>: only to find stations near you, and to follow along during guidance.</li>
        <li><strong>Camera</strong>: only to read departure boards and train fronts.</li>
      </ul>
      <p>You can still choose stations yourself and get directions without either.</p>
    </div>

    <div class="card">
      <h3>Does it work without internet?</h3>
      <p>Yes. Lines and sights are stored in the app, so directions and the camera check both work offline.</p>
    </div>

    <div class="card">
      <h3>A station or line is missing</h3>
      <p>Email us the station and line, and we'll add it in a future update.</p>
    </div>
"""

PRIVACY_EN = """    <h1>Privacy Policy</h1>
    <p class="lead">Japan Transit has no accounts, no ads and no tracking. Your location and camera stay on your device.</p>

    <div class="card">
      <h3>Location</h3>
      <p>Used only to find stations near you and to follow your train during guidance. It's processed on your device and never saved or sent.</p>
    </div>

    <div class="card">
      <h3>Camera</h3>
      <p>Used only to read the text on departure boards and train fronts. Text recognition happens on your device, and no photos or video are saved or sent.</p>
    </div>

    <div class="card">
      <h3>Anonymous usage statistics</h3>
      <p>Once a day, the app sends the developer anonymous counts of how it's used, such as the days it was opened and which features were used, along with a random identifier that isn't tied to you. This helps us decide what to improve. It isn't linked to your identity and isn't used for tracking or advertising.</p>
    </div>

    <div class="card">
      <h3>Crash and performance reports</h3>
      <p>If the app crashes or runs slowly, Apple's diagnostic reports may be sent to the developer to help fix the problem. They don't identify you.</p>
    </div>

    <div class="card">
      <h3>Feedback</h3>
      <p>When you send feedback from the app, we receive your message. If you send it by email, we also receive your name and email address so we can reply. We use them only to respond to you.</p>
    </div>

    <div class="card">
      <h3>What stays on your device</h3>
      <p>The stations you last chose and the city you picked are kept on your device. App settings may be backed up to your own iCloud account. Deleting the app removes what's on your device.</p>
    </div>

    <div class="card">
      <h3>Changes</h3>
      <p>If this policy changes, we'll post the update on this page first.</p>
      <p>Effective date: December 9, 2026</p>
    </div>
"""

for lang, name, title, desc, body in [
    ("ko", "support.html", "지원 · 일본길찾기", "일본길찾기 자주 묻는 질문과 문의 방법.", SUPPORT),
    ("ko", "privacy.html", "개인정보 처리방침 · 일본길찾기", "일본길찾기는 개인정보를 모으지 않습니다.", PRIVACY),
    ("en", "support.html", "Support · Japan Transit", "Japan Transit FAQ and how to contact us.", SUPPORT_EN),
    ("en", "privacy.html", "Privacy Policy · Japan Transit", "How Japan Transit handles your information.", PRIVACY_EN),
]:
    path = DOCS / LANGS[lang]["dir"] / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(page(lang, name, title, desc, body), encoding="utf-8")
    print("wrote", path.relative_to(DOCS))
