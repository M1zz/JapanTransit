#!/usr/bin/env python3
"""docs/ 의 지원 · 개인정보 페이지를 만든다 (GitHub Pages). 한국어는 docs/, 다른 언어는 docs/<언어>/.

    python3 scripts/make_docs.py

글은 아래 TEXT 한 곳에 언어마다 있다. 언어를 늘리려면 TEXT 에 한 벌을 더한다.
개인정보 페이지의 공용 절(leeokit:privacy)은 LeeoKit/scripts/privacy/sync.py 가 넣는다. 이미 들어 있는 절은 그대로 둔다.
소개 페이지(index.html)는 공용 생성기가 만든다: DeployBar/scripts/sitegen/sitegen.py (글은 docs/site/).
"""
import re
from pathlib import Path

BASE = "https://m1zz.github.io/JapanTransit/"
DOCS = Path(__file__).resolve().parent.parent / "docs"
MAIL = '<a href="mailto:leeo@kakao.com">leeo@kakao.com</a>'

# 언어마다: 폴더, 이름, 머리글, 메뉴, 맺음말, 그리고 지원 · 개인정보 페이지의 글.
# 페이지 글은 제목 · 설명(검색 결과에 보이는 말) · 첫 문장 · 카드들. 카드는 (소제목, [문단 또는 목록]) 이고 목록은 리스트로 적는다.
TEXT = {
    "ko": {
        "dir": "", "name": "한국어", "app": "일본길찾기", "tagline": "일본 지하철, 이 열차 타도 될까",
        "icon_alt": "일본길찾기 앱 아이콘", "nav_label": "페이지", "lang_label": "언어",
        "home": "홈",
        "contact": f"궁금한 점이나 틀린 역 정보는 {MAIL} 으로 보내 주세요.",
        "support": {
            "title": "지원", "description": "일본길찾기 자주 묻는 질문과 문의 방법.",
            "lead": "자주 묻는 질문을 먼저 확인해 보세요.",
            "cards": [
                ("카메라 확인은 어떻게 쓰나요?", [
                    '경로를 연 뒤 타는 구간의 "승강장에서 열차 비춰 보기"를 누르고, 승강장의 전광판이나 열차 앞의 행선지 표시를 화면에 크게 비춰 주세요.',
                    ["초록이면 타도 되는 열차, 빨강이면 반대 방향이거나 내 역에 서지 않는 열차입니다.",
                     "어둡거나 멀거나 비스듬하면 읽기 어렵습니다. 가까이서 정면으로 비춰 보세요.",
                     "결과는 참고용입니다. 헷갈리면 역의 표지판과 안내도 함께 확인해 주세요."]]),
                ("가고 싶은 곳이 어느 역인지 모르겠어요", [
                    '역 고르기 화면에서 관광지 이름을 한국어나 일본어로 찾아보세요. 가까운 역과 걸어가는 시간이 함께 나옵니다. 위쪽의 "지도"로 바꾸면 관광지와 역을 지도에서 함께 볼 수 있습니다.']),
                ("다른 도시로 가는 길은 안 나와요", [
                    "지금은 같은 도시 안의 지하철과 전철만 잇습니다. 도쿄에서 오사카처럼 신칸센으로 가는 길은 아직 안내하지 않습니다."]),
                ("시간이 실제와 달라요", [
                    "걸리는 시간은 역 사이 거리로 어림한 값입니다. 실제 시간표와 운행 상황은 역의 안내를 따라 주세요."]),
                ("요금이 안 나오는 길이 있어요", [
                    "요금은 도쿄메트로, 도에이 지하철, 수도권 JR 구간에서 보여 드립니다. 다른 회사가 끼는 길은 틀린 금액을 보이지 않으려고 비워 둡니다. 표와 교통카드 중 무엇을 크게 볼지는 설정의 기본 요금에서 바꿉니다."]),
                ("왜 위치와 카메라 권한이 필요한가요?", [
                    ["<strong>위치</strong>: 내 근처 역을 찾을 때만 씁니다.",
                     "<strong>카메라</strong>: 전광판과 열차 앞 표시를 읽을 때만 씁니다."],
                    "둘 다 허용하지 않아도 역을 직접 골라 길 안내를 쓸 수 있습니다."]),
                ("인터넷이 없어도 되나요?", [
                    "네. 노선과 관광지 정보가 앱 안에 들어 있어 길 찾기와 카메라 확인 모두 인터넷 없이 됩니다."]),
                ("역이나 노선이 없어요", [
                    "역 이름과 노선을 메일로 알려 주시면 다음 업데이트에 반영하겠습니다."]),
            ],
        },
        "privacy": {
            "title": "개인정보 처리방침", "description": "일본길찾기는 개인정보를 모으지 않습니다.",
            "lead": "일본길찾기는 계정, 광고, 추적이 없습니다. 위치와 카메라는 기기 안에서만 씁니다.",
            "cards": [
                ("위치", ['"내 근처 역"을 누를 때 가까운 역을 찾는 데만 씁니다. 위치는 기기 안에서만 쓰이고 저장하거나 보내지 않습니다.']),
                ("카메라", ["전광판과 열차 앞 표시의 글자를 읽는 데만 씁니다. 글자 인식은 기기 안에서 이뤄지고 사진이나 영상을 저장하거나 보내지 않습니다."]),
                ("기기에 남는 것", ["마지막으로 고른 출발역과 도착역, 노선 탭에서 고른 도시가 기기 안에 남습니다. 앱 설정은 내 iCloud 에 백업될 수 있습니다. 앱을 지우면 기기 안의 것은 함께 지워집니다."]),
                ("익명 사용 통계", ["하루 한 번, 앱을 연 날과 쓴 기능 같은 사용 횟수를 개발자에게 보냅니다. 나와 이어지지 않는 무작위 번호만 함께 가며, 무엇을 고칠지 정하는 데만 씁니다. 누구인지 알 수 없고 추적이나 광고에 쓰지 않습니다."]),
                ("오류 · 성능 진단", ["앱이 멈추거나 느려지면 Apple 의 진단 보고서가 개발자에게 전달될 수 있습니다. 문제를 고치는 데만 쓰고, 누구인지 알 수 없습니다."]),
                ("의견 보내기", ["앱에서 의견을 보내면 그 내용을 받습니다. 이메일로 보내면 답장을 위해 이름과 이메일 주소도 받으며, 답하는 데만 씁니다."]),
                ("바뀔 때", ["이 방침이 바뀌면 이 페이지에 먼저 알립니다.", "시행일: 2026년 12월 9일"]),
            ],
        },
    },
    "en": {
        "dir": "en/", "name": "English", "app": "Japan Transit", "tagline": "Japan's subway: is this my train?",
        "icon_alt": "Japan Transit app icon", "nav_label": "Pages", "lang_label": "Language",
        "home": "Home",
        "contact": f"Questions or wrong station info? Email {MAIL}.",
        "support": {
            "title": "Support", "description": "Japan Transit FAQ and how to contact us.",
            "lead": "Check the common questions first.",
            "cards": [
                ("How do I use the camera check?", [
                    'Open a route, tap "Check with Camera" on the leg you\'re boarding, and fill the screen with the departure board or the destination shown on the front of the train.',
                    ["Green means it's your train. Red means it's going the wrong way or won't stop at your station.",
                     "Dark, distant or angled text is hard to read. Get closer and point straight at it.",
                     "Treat the result as a guide. If you're unsure, check the station signs and announcements too."]]),
                ("I don't know which station is closest to where I'm going", [
                    'Search the sight\'s name in English or Japanese on the station picker. You\'ll see the nearby stations and the walk time. Switch to "Map" at the top to see sights and stations together.']),
                ("Routes to other cities don't show up", [
                    "For now, routes connect subways and trains within one city. Trips between cities, like Tokyo to Osaka on the Shinkansen, aren't covered yet."]),
                ("The travel time is different from reality", [
                    "Travel times are estimated from the distance between stations. Follow the station's own information for actual timetables and service status."]),
                ("Some routes don't show a fare", [
                    "Fares are shown for Tokyo Metro, Toei Subway and JR lines in the Tokyo area. When another company is part of the route, the fare is left blank rather than shown wrong. To choose whether the paper ticket or IC card fare is shown large, go to Main fare in Settings."]),
                ("Why does the app ask for location and camera?", [
                    ["<strong>Location</strong>: only to find stations near you, and to follow along during guidance.",
                     "<strong>Camera</strong>: only to read departure boards and train fronts."],
                    "You can still choose stations yourself and get directions without either."]),
                ("Does it work without internet?", [
                    "Yes. Lines and sights are stored in the app, so directions and the camera check both work offline."]),
                ("A station or line is missing", [
                    "Email us the station and line, and we'll add it in a future update."]),
            ],
        },
        "privacy": {
            "title": "Privacy Policy", "description": "How Japan Transit handles your information.",
            "lead": "Japan Transit has no accounts, no ads and no tracking. Your location and camera stay on your device.",
            "cards": [
                ("Location", ["Used only to find stations near you and to follow your train during guidance. It's processed on your device and never saved or sent."]),
                ("Camera", ["Used only to read the text on departure boards and train fronts. Text recognition happens on your device, and no photos or video are saved or sent."]),
                ("Anonymous usage statistics", ["Once a day, the app sends the developer anonymous counts of how it's used, such as the days it was opened and which features were used, along with a random identifier that isn't tied to you. This helps us decide what to improve. It isn't linked to your identity and isn't used for tracking or advertising."]),
                ("Crash and performance reports", ["If the app crashes or runs slowly, Apple's diagnostic reports may be sent to the developer to help fix the problem. They don't identify you."]),
                ("Feedback", ["When you send feedback from the app, we receive your message. If you send it by email, we also receive your name and email address so we can reply. We use them only to respond to you."]),
                ("What stays on your device", ["The stations you last chose and the city you picked are kept on your device. App settings may be backed up to your own iCloud account. Deleting the app removes what's on your device."]),
                ("Changes", ["If this policy changes, we'll post the update on this page first.", "Effective date: December 9, 2026"]),
            ],
        },
    },
    "ja": {
        "dir": "ja/", "name": "日本語", "app": "日本路線ナビ", "tagline": "日本の電車、この電車で合ってる？",
        "icon_alt": "日本路線ナビのアプリアイコン", "nav_label": "ページ", "lang_label": "言語",
        "home": "ホーム",
        "contact": f"ご質問や駅情報の誤りは {MAIL} までお知らせください。",
        "support": {
            "title": "サポート", "description": "日本路線ナビのよくある質問とお問い合わせ方法。",
            "lead": "まずはよくある質問をご確認ください。",
            "cards": [
                ("カメラでの確認はどう使いますか？", [
                    "ルートを開き、乗る区間の「カメラで列車を確認」をタップして、ホームの発車標や電車の前面の行先表示を画面いっぱいに映してください。",
                    ["緑は乗ってよい電車、赤は反対方向か、降りる駅に止まらない電車です。",
                     "暗い、遠い、斜めからだと読み取りにくくなります。近づいて正面から映してください。",
                     "結果は目安です。迷ったときは駅の案内表示や放送もあわせてご確認ください。"]]),
                ("行きたい場所の最寄り駅がわかりません", [
                    "駅を選ぶ画面で、観光スポットの名前を日本語か英語で検索してください。近くの駅と歩く時間が表示されます。上の「地図」に切り替えると、スポットと駅を地図で一緒に見られます。"]),
                ("ほかの都市へのルートが出てきません", [
                    "現在は同じ都市の中の地下鉄と電車だけをつないでいます。東京から大阪のように新幹線で移動するルートにはまだ対応していません。"]),
                ("所要時間が実際と違います", [
                    "所要時間は駅間の距離をもとにした目安です。実際の時刻表や運行状況は駅の案内に従ってください。"]),
                ("運賃が表示されないルートがあります", [
                    "運賃は東京メトロ、都営地下鉄、首都圏のJRの区間で表示します。ほかの会社を含むルートは、誤った金額を出さないために空欄にしています。きっぷとICカードのどちらを大きく表示するかは、設定の「基本の運賃」で変えられます。"]),
                ("なぜ位置情報とカメラの許可が必要ですか？", [
                    ["<strong>位置情報</strong>: 近くの駅を探すときと、案内中に現在の位置を追うときだけ使います。",
                     "<strong>カメラ</strong>: 発車標や電車の前面の表示を読むときだけ使います。"],
                    "どちらも許可しなくても、駅を自分で選んでルート案内を使えます。"]),
                ("インターネットがなくても使えますか？", [
                    "はい。路線と観光スポットの情報はアプリに入っているので、ルート検索もカメラでの確認もオフラインで使えます。"]),
                ("駅や路線が見つかりません", [
                    "駅名と路線名をメールでお知らせください。今後のアップデートで追加します。"]),
            ],
        },
        "privacy": {
            "title": "プライバシーポリシー", "description": "日本路線ナビでの情報の取り扱いについて。",
            "lead": "日本路線ナビにはアカウントも広告もトラッキングもありません。位置情報とカメラは端末の中だけで使います。",
            "cards": [
                ("位置情報", ["近くの駅を探すときと、案内中に電車の位置を追うときだけ使います。端末の中で処理し、保存も送信もしません。"]),
                ("カメラ", ["発車標や電車の前面の文字を読むときだけ使います。文字の読み取りは端末の中で行い、写真や動画を保存したり送信したりすることはありません。"]),
                ("匿名の利用統計", ["1日に1回、アプリを開いた日や使った機能といった利用回数を、あなたと結びつかないランダムな識別子とともに開発者へ送ります。改善する点を決めるためだけに使います。個人を特定することはできず、トラッキングや広告には使いません。"]),
                ("クラッシュとパフォーマンスの診断", ["アプリが落ちたり動作が遅くなったりしたとき、問題を直すためにAppleの診断レポートが開発者に送られることがあります。個人を特定するものではありません。"]),
                ("フィードバック", ["アプリからフィードバックを送ると、その内容を受け取ります。メールで送った場合は、返信のためにお名前とメールアドレスも受け取り、お返事のためだけに使います。"]),
                ("端末に残るもの", ["最後に選んだ駅と選んだ都市が端末に残ります。アプリの設定はご自身のiCloudにバックアップされることがあります。アプリを削除すると、端末内のデータも一緒に消えます。"]),
                ("変更について", ["このポリシーを変更する場合は、まずこのページでお知らせします。", "施行日: 2026年12月9日"]),
            ],
        },
    },
    "zh-Hans": {
        "dir": "zh-Hans/", "name": "简体中文", "app": "日本地铁指南", "tagline": "日本地铁，这班车能坐吗？",
        "icon_alt": "日本地铁指南应用图标", "nav_label": "页面", "lang_label": "语言",
        "home": "首页",
        "contact": f"有疑问或发现车站信息有误，请发邮件至 {MAIL}。",
        "support": {
            "title": "支持", "description": "日本地铁指南的常见问题和联系方式。",
            "lead": "请先看看常见问题。",
            "cards": [
                ("怎么用相机确认？", [
                    "打开路线，在要乘坐的那一段轻点“用相机确认列车”，然后把站台上的发车显示屏或车头的终点显示拍满整个画面。",
                    ["绿色表示可以上车，红色表示方向相反或不停靠你要下的站。",
                     "光线暗、距离远或角度斜都不容易识别，请靠近一些，正对着拍。",
                     "结果仅供参考。拿不准的时候，请同时看看站内的指示牌和广播。"]]),
                ("不知道想去的地方离哪一站近", [
                    "在选择车站的页面用英文或日文搜索景点名称，就能看到附近的车站和步行时间。切换到上方的“地图”，可以在地图上同时看到景点和车站。"]),
                ("查不到去其他城市的路线", [
                    "目前只连接同一城市内的地铁和电车。像从东京到大阪这样乘新干线的跨城路线，暂时还不支持。"]),
                ("所需时间和实际不一样", [
                    "所需时间是按站间距离估算的参考值。实际的时刻表和运行情况请以车站的信息为准。"]),
                ("有些路线不显示票价", [
                    "东京地下铁、都营地铁和首都圈JR的区间会显示票价。路线中包含其他公司时，为了不显示错误的金额，票价会留空。想把车票还是交通卡的票价放大显示，可以在设置的“默认票价”里更改。"]),
                ("为什么需要位置和相机权限？", [
                    ["<strong>位置</strong>：只在查找附近车站和乘车指引过程中跟随位置时使用。",
                     "<strong>相机</strong>：只在识别发车显示屏和车头显示时使用。"],
                    "两项都不允许，也可以自己选择车站来使用路线指引。"]),
                ("没有网络能用吗？", [
                    "可以。线路和景点信息都存在应用里，查路线和相机确认都能离线使用。"]),
                ("找不到某个车站或线路", [
                    "请把车站名和线路名用邮件告诉我们，我们会在之后的更新中补上。"]),
            ],
        },
        "privacy": {
            "title": "隐私政策", "description": "日本地铁指南如何处理你的信息。",
            "lead": "日本地铁指南没有账号、没有广告，也不做跟踪。位置和相机只在你的设备上使用。",
            "cards": [
                ("位置", ["只在查找附近车站和乘车指引过程中跟随列车位置时使用。位置在设备上处理，不会保存或发送。"]),
                ("相机", ["只用于识别发车显示屏和车头上的文字。文字识别在设备上完成，不会保存或发送任何照片或视频。"]),
                ("匿名使用统计", ["应用每天一次向开发者发送匿名的使用次数，例如打开应用的日期和用过的功能，同时附带一个与你无关的随机标识符。这些信息只用来决定改进什么，无法识别你的身份，也不会用于跟踪或广告。"]),
                ("崩溃和性能诊断", ["应用崩溃或运行缓慢时，Apple 的诊断报告可能会发送给开发者，用来修复问题。报告无法识别你的身份。"]),
                ("意见反馈", ["你在应用内发送反馈时，我们会收到反馈内容。如果通过邮件发送，我们还会收到你的姓名和邮箱地址，仅用于回复你。"]),
                ("保留在设备上的内容", ["你最后选择的车站和所选的城市会保留在设备上。应用设置可能会备份到你自己的 iCloud 账户。删除应用时，设备上的内容会一并删除。"]),
                ("政策变更", ["本政策如有变更，会先在本页面公布。", "生效日期：2026年12月9日"]),
            ],
        },
    },
    "zh-Hant": {
        "dir": "zh-Hant/", "name": "繁體中文", "app": "日本地鐵指南", "tagline": "日本地鐵，這班車能搭嗎？",
        "icon_alt": "日本地鐵指南 App 圖像", "nav_label": "頁面", "lang_label": "語言",
        "home": "首頁",
        "contact": f"有疑問或發現車站資訊有誤，請寄信到 {MAIL}。",
        "support": {
            "title": "支援", "description": "日本地鐵指南的常見問題和聯絡方式。",
            "lead": "請先看看常見問題。",
            "cards": [
                ("怎麼用相機確認？", [
                    "打開路線，在要搭乘的那一段點一下「用相機確認列車」，然後把月台上的發車資訊看板或車頭的終點顯示拍滿整個畫面。",
                    ["綠色表示可以上車，紅色表示方向相反或不停靠你要下的站。",
                     "光線暗、距離遠或角度斜都不容易辨識，請靠近一些，正對著拍。",
                     "結果僅供參考。拿不準的時候，請同時看看站內的指示牌和廣播。"]]),
                ("不知道想去的地方離哪一站近", [
                    "在選擇車站的頁面用英文或日文搜尋景點名稱，就能看到附近的車站和步行時間。切換到上方的「地圖」，可以在地圖上同時看到景點和車站。"]),
                ("查不到去其他城市的路線", [
                    "目前只連接同一城市內的地鐵和電車。像從東京到大阪這樣搭新幹線的跨城路線，暫時還不支援。"]),
                ("所需時間和實際不一樣", [
                    "所需時間是依站間距離估算的參考值。實際的時刻表和營運狀況請以車站的資訊為準。"]),
                ("有些路線不顯示車資", [
                    "東京地下鐵、都營地鐵和首都圈JR的區間會顯示車資。路線中包含其他公司時，為了不顯示錯誤的金額，車資會留空。想把車票還是IC卡的車資放大顯示，可以在設定的「預設車資」裡更改。"]),
                ("為什麼需要位置和相機權限？", [
                    ["<strong>位置</strong>：只在尋找附近車站和搭車指引過程中跟隨位置時使用。",
                     "<strong>相機</strong>：只在辨識發車資訊看板和車頭顯示時使用。"],
                    "兩項都不允許，也可以自己選擇車站來使用路線指引。"]),
                ("沒有網路能用嗎？", [
                    "可以。路線和景點資訊都存在 App 裡，查路線和相機確認都能離線使用。"]),
                ("找不到某個車站或路線", [
                    "請把車站名和路線名用電子郵件告訴我們，我們會在之後的更新中補上。"]),
            ],
        },
        "privacy": {
            "title": "隱私權政策", "description": "日本地鐵指南如何處理你的資訊。",
            "lead": "日本地鐵指南沒有帳號、沒有廣告，也不做追蹤。位置和相機只在你的裝置上使用。",
            "cards": [
                ("位置", ["只在尋找附近車站和搭車指引過程中跟隨列車位置時使用。位置在裝置上處理，不會儲存或傳送。"]),
                ("相機", ["只用於辨識發車資訊看板和車頭上的文字。文字辨識在裝置上完成，不會儲存或傳送任何照片或影片。"]),
                ("匿名使用統計", ["App 每天一次向開發者傳送匿名的使用次數，例如打開 App 的日期和用過的功能，同時附帶一個與你無關的隨機識別碼。這些資訊只用來決定改進什麼，無法識別你的身分，也不會用於追蹤或廣告。"]),
                ("當機和效能診斷", ["App 當機或執行緩慢時，Apple 的診斷報告可能會傳送給開發者，用來修正問題。報告無法識別你的身分。"]),
                ("意見回饋", ["你在 App 內傳送意見時，我們會收到意見內容。如果透過電子郵件傳送，我們還會收到你的姓名和電子郵件地址，僅用於回覆你。"]),
                ("保留在裝置上的內容", ["你最後選擇的車站和所選的城市會保留在裝置上。App 設定可能會備份到你自己的 iCloud 帳號。刪除 App 時，裝置上的內容會一併刪除。"]),
                ("政策變更", ["本政策如有變更，會先在本頁面公布。", "生效日期：2026年12月9日"]),
            ],
        },
    },
    "es": {
        "dir": "es/", "name": "Español", "app": "Japan Transit", "tagline": "El metro de Japón: ¿es este mi tren?",
        "icon_alt": "Icono de la app Japan Transit", "nav_label": "Páginas", "lang_label": "Idioma",
        "home": "Inicio",
        "contact": f"¿Dudas o datos de estaciones incorrectos? Escribe a {MAIL}.",
        "support": {
            "title": "Soporte", "description": "Preguntas frecuentes de Japan Transit y cómo contactarnos.",
            "lead": "Consulta primero las preguntas más habituales.",
            "cards": [
                ("¿Cómo uso la comprobación con la cámara?", [
                    "Abre una ruta, toca «Comprobar tren con la cámara» en el tramo que vas a tomar y llena la pantalla con el panel de salidas o con el destino que aparece en el frontal del tren.",
                    ["Verde significa que es tu tren. Rojo significa que va en sentido contrario o que no para en tu estación.",
                     "El texto oscuro, lejano o en ángulo cuesta de leer. Acércate y enfoca de frente.",
                     "Toma el resultado como una orientación. Si tienes dudas, mira también los letreros y los avisos de la estación."]]),
                ("No sé qué estación queda más cerca de donde voy", [
                    "Busca el nombre del lugar en inglés o en japonés en el selector de estaciones. Verás las estaciones cercanas y el tiempo a pie. Cambia a «Mapa» en la parte superior para ver lugares y estaciones juntos."]),
                ("No aparecen rutas a otras ciudades", [
                    "Por ahora las rutas conectan metros y trenes dentro de una misma ciudad. Los viajes entre ciudades, como de Tokio a Osaka en Shinkansen, todavía no están incluidos."]),
                ("El tiempo de viaje no coincide con la realidad", [
                    "Los tiempos se estiman a partir de la distancia entre estaciones. Para los horarios reales y el estado del servicio, sigue la información de la estación."]),
                ("Algunas rutas no muestran la tarifa", [
                    "Las tarifas se muestran en Tokyo Metro, el metro Toei y las líneas JR del área de Tokio. Si en la ruta interviene otra compañía, la tarifa se deja en blanco para no mostrar un importe equivocado. Para elegir si se ve en grande el precio con billete o con tarjeta IC, ve a «Tarifa principal» en Ajustes."]),
                ("¿Por qué la app pide la ubicación y la cámara?", [
                    ["<strong>Ubicación</strong>: solo para buscar estaciones cerca de ti y para seguir el trayecto durante la guía.",
                     "<strong>Cámara</strong>: solo para leer los paneles de salidas y el frontal de los trenes."],
                    "Aunque no permitas ninguna de las dos, puedes elegir las estaciones tú mismo y obtener indicaciones."]),
                ("¿Funciona sin internet?", [
                    "Sí. Las líneas y los lugares están guardados en la app, así que las indicaciones y la comprobación con la cámara funcionan sin conexión."]),
                ("Falta una estación o una línea", [
                    "Escríbenos con la estación y la línea y la añadiremos en una próxima actualización."]),
            ],
        },
        "privacy": {
            "title": "Política de privacidad", "description": "Cómo trata Japan Transit tu información.",
            "lead": "Japan Transit no tiene cuentas, anuncios ni rastreo. Tu ubicación y tu cámara no salen de tu dispositivo.",
            "cards": [
                ("Ubicación", ["Se usa solo para buscar estaciones cerca de ti y para seguir tu tren durante la guía. Se procesa en tu dispositivo y nunca se guarda ni se envía."]),
                ("Cámara", ["Se usa solo para leer el texto de los paneles de salidas y del frontal de los trenes. El reconocimiento de texto se hace en tu dispositivo y no se guardan ni se envían fotos ni vídeos."]),
                ("Estadísticas de uso anónimas", ["Una vez al día, la app envía al desarrollador recuentos anónimos de uso, como los días en que se abrió y las funciones utilizadas, junto con un identificador aleatorio que no está vinculado a ti. Nos ayuda a decidir qué mejorar. No se asocia a tu identidad ni se usa para rastreo o publicidad."]),
                ("Informes de fallos y rendimiento", ["Si la app se cierra o va lenta, los informes de diagnóstico de Apple pueden enviarse al desarrollador para ayudar a corregir el problema. No te identifican."]),
                ("Comentarios", ["Cuando envías comentarios desde la app, recibimos tu mensaje. Si los envías por correo, recibimos también tu nombre y tu dirección de correo para poder responderte. Solo los usamos para contestarte."]),
                ("Lo que se queda en tu dispositivo", ["Las últimas estaciones que elegiste y la ciudad seleccionada se guardan en tu dispositivo. Los ajustes de la app pueden incluirse en la copia de seguridad de tu propia cuenta de iCloud. Al eliminar la app se borra lo que hay en tu dispositivo."]),
                ("Cambios", ["Si esta política cambia, publicaremos antes la actualización en esta página.", "Fecha de entrada en vigor: 9 de diciembre de 2026"]),
            ],
        },
    },
    "fr": {
        "dir": "fr/", "name": "Français", "app": "Japan Transit", "tagline": "Le métro au Japon : est-ce mon train ?",
        "icon_alt": "Icône de l’app Japan Transit", "nav_label": "Pages", "lang_label": "Langue",
        "home": "Accueil",
        "contact": f"Une question ou une erreur sur une station ? Écrivez à {MAIL}.",
        "support": {
            "title": "Assistance", "description": "Questions fréquentes sur Japan Transit et moyens de nous contacter.",
            "lead": "Consultez d’abord les questions les plus courantes.",
            "cards": [
                ("Comment utiliser la vérification par caméra ?", [
                    "Ouvrez un itinéraire, touchez « Vérifier avec la caméra » sur le tronçon que vous allez emprunter, puis cadrez en grand le panneau de départ ou la destination affichée à l’avant du train.",
                    ["Vert, c’est votre train. Rouge, il part dans l’autre sens ou ne s’arrête pas à votre station.",
                     "Un texte sombre, lointain ou vu de biais se lit mal. Approchez-vous et visez bien en face.",
                     "Le résultat reste indicatif. En cas de doute, vérifiez aussi les panneaux et les annonces de la station."]]),
                ("Je ne sais pas quelle station est la plus proche de ma destination", [
                    "Cherchez le nom du lieu en anglais ou en japonais dans le sélecteur de stations. Vous verrez les stations proches et le temps de marche. Passez sur « Plan » en haut pour voir les lieux et les stations ensemble."]),
                ("Les itinéraires vers d’autres villes n’apparaissent pas", [
                    "Pour l’instant, les itinéraires relient les métros et les trains d’une même ville. Les trajets entre villes, comme Tokyo à Osaka en Shinkansen, ne sont pas encore pris en charge."]),
                ("La durée du trajet ne correspond pas à la réalité", [
                    "Les durées sont estimées à partir de la distance entre les stations. Pour les horaires réels et l’état du trafic, fiez-vous aux informations de la station."]),
                ("Certains itinéraires n’affichent pas de tarif", [
                    "Les tarifs s’affichent pour Tokyo Metro, le métro Toei et les lignes JR de la région de Tokyo. Si une autre compagnie intervient dans l’itinéraire, le tarif est laissé vide plutôt qu’affiché faux. Pour choisir d’afficher en grand le prix avec un billet ou avec une carte IC, ouvrez « Tarif principal » dans Réglages."]),
                ("Pourquoi l’app demande-t-elle la position et la caméra ?", [
                    ["<strong>Position</strong> : uniquement pour trouver les stations proches de vous et pour suivre le trajet pendant le guidage.",
                     "<strong>Caméra</strong> : uniquement pour lire les panneaux de départ et l’avant des trains."],
                    "Sans l’une ni l’autre, vous pouvez toujours choisir vous-même les stations et obtenir un itinéraire."]),
                ("L’app fonctionne-t-elle sans Internet ?", [
                    "Oui. Les lignes et les lieux sont enregistrés dans l’app. Les itinéraires et la vérification par caméra fonctionnent donc hors ligne."]),
                ("Il manque une station ou une ligne", [
                    "Indiquez-nous la station et la ligne par e-mail et nous l’ajouterons dans une prochaine mise à jour."]),
            ],
        },
        "privacy": {
            "title": "Politique de confidentialité", "description": "Comment Japan Transit traite vos informations.",
            "lead": "Japan Transit n’a ni compte, ni publicité, ni suivi. Votre position et votre caméra restent sur votre appareil.",
            "cards": [
                ("Position", ["Utilisée uniquement pour trouver les stations proches de vous et pour suivre votre train pendant le guidage. Elle est traitée sur votre appareil et n’est jamais enregistrée ni envoyée."]),
                ("Caméra", ["Utilisée uniquement pour lire le texte des panneaux de départ et de l’avant des trains. La reconnaissance du texte se fait sur votre appareil, et aucune photo ni vidéo n’est enregistrée ou envoyée."]),
                ("Statistiques d’utilisation anonymes", ["Une fois par jour, l’app envoie au développeur des décomptes anonymes de son utilisation, par exemple les jours où elle a été ouverte et les fonctions utilisées, accompagnés d’un identifiant aléatoire qui n’est pas lié à vous. Cela nous aide à décider quoi améliorer. Ces données ne sont pas associées à votre identité et ne servent ni au suivi ni à la publicité."]),
                ("Rapports de plantage et de performances", ["Si l’app plante ou ralentit, les rapports de diagnostic d’Apple peuvent être transmis au développeur pour aider à corriger le problème. Ils ne permettent pas de vous identifier."]),
                ("Commentaires", ["Lorsque vous envoyez un commentaire depuis l’app, nous recevons votre message. Si vous l’envoyez par e-mail, nous recevons aussi votre nom et votre adresse e-mail afin de pouvoir vous répondre. Nous ne les utilisons que pour cela."]),
                ("Ce qui reste sur votre appareil", ["Les dernières stations choisies et la ville sélectionnée sont conservées sur votre appareil. Les réglages de l’app peuvent être sauvegardés sur votre propre compte iCloud. Supprimer l’app efface ce qui se trouve sur votre appareil."]),
                ("Modifications", ["Si cette politique change, nous publierons d’abord la mise à jour sur cette page.", "Date d’entrée en vigueur : 9 décembre 2026"]),
            ],
        },
    },
    "de": {
        "dir": "de/", "name": "Deutsch", "app": "Japan Transit", "tagline": "Japans U-Bahn: Ist das mein Zug?",
        "icon_alt": "App-Symbol von Japan Transit", "nav_label": "Seiten", "lang_label": "Sprache",
        "home": "Start",
        "contact": f"Fragen oder falsche Stationsangaben? Schreib an {MAIL}.",
        "support": {
            "title": "Support", "description": "Häufige Fragen zu Japan Transit und wie du uns erreichst.",
            "lead": "Sieh dir zuerst die häufigen Fragen an.",
            "cards": [
                ("Wie nutze ich den Kamera-Check?", [
                    "Öffne eine Route, tippe beim Abschnitt, den du fährst, auf „Mit Kamera prüfen“ und hol die Abfahrtstafel oder die Zielanzeige an der Zugfront groß ins Bild.",
                    ["Grün heißt, es ist dein Zug. Rot heißt, er fährt in die falsche Richtung oder hält nicht an deiner Station.",
                     "Dunkler, weit entfernter oder schräg aufgenommener Text ist schwer zu lesen. Geh näher ran und halte die Kamera gerade darauf.",
                     "Das Ergebnis ist eine Orientierung. Wenn du unsicher bist, achte zusätzlich auf die Schilder und Durchsagen im Bahnhof."]]),
                ("Ich weiß nicht, welche Station meinem Ziel am nächsten liegt", [
                    "Such in der Stationsauswahl den Namen der Sehenswürdigkeit auf Englisch oder Japanisch. Du siehst die Stationen in der Nähe und den Fußweg. Wechsle oben zu „Karte“, um Sehenswürdigkeiten und Stationen zusammen zu sehen."]),
                ("Routen in andere Städte werden nicht angezeigt", [
                    "Derzeit verbinden Routen U-Bahnen und Züge innerhalb einer Stadt. Fahrten zwischen Städten, etwa von Tokio nach Osaka mit dem Shinkansen, sind noch nicht enthalten."]),
                ("Die Fahrzeit weicht von der Realität ab", [
                    "Fahrzeiten werden aus der Entfernung zwischen den Stationen geschätzt. Für tatsächliche Fahrpläne und die Betriebslage gelten die Informationen im Bahnhof."]),
                ("Bei manchen Routen steht kein Fahrpreis", [
                    "Fahrpreise werden für Tokyo Metro, die Toei-U-Bahn und die JR-Linien im Raum Tokio angezeigt. Ist eine andere Gesellschaft Teil der Route, bleibt der Preis leer, statt einen falschen Betrag zu zeigen. Ob der Preis mit Ticket oder mit IC-Karte groß angezeigt wird, stellst du in den Einstellungen unter „Angezeigter Preis“ ein."]),
                ("Warum fragt die App nach Standort und Kamera?", [
                    ["<strong>Standort</strong>: nur, um Stationen in deiner Nähe zu finden und der Fahrt während der Navigation zu folgen.",
                     "<strong>Kamera</strong>: nur, um Abfahrtstafeln und Zugfronten zu lesen."],
                    "Auch ohne beides kannst du Stationen selbst auswählen und dir den Weg zeigen lassen."]),
                ("Funktioniert die App ohne Internet?", [
                    "Ja. Linien und Sehenswürdigkeiten sind in der App gespeichert, deshalb funktionieren Routen und Kamera-Check auch offline."]),
                ("Eine Station oder Linie fehlt", [
                    "Schick uns Station und Linie per E-Mail, dann ergänzen wir sie in einem der nächsten Updates."]),
            ],
        },
        "privacy": {
            "title": "Datenschutzerklärung", "description": "Wie Japan Transit mit deinen Daten umgeht.",
            "lead": "Japan Transit hat keine Konten, keine Werbung und kein Tracking. Standort und Kamera bleiben auf deinem Gerät.",
            "cards": [
                ("Standort", ["Wird nur genutzt, um Stationen in deiner Nähe zu finden und deinem Zug während der Navigation zu folgen. Er wird auf deinem Gerät verarbeitet und nie gespeichert oder gesendet."]),
                ("Kamera", ["Wird nur genutzt, um den Text auf Abfahrtstafeln und Zugfronten zu lesen. Die Texterkennung läuft auf deinem Gerät, und es werden keine Fotos oder Videos gespeichert oder gesendet."]),
                ("Anonyme Nutzungsstatistiken", ["Einmal am Tag sendet die App dem Entwickler anonyme Zählwerte zur Nutzung, etwa an welchen Tagen sie geöffnet wurde und welche Funktionen genutzt wurden, zusammen mit einer zufälligen Kennung, die nicht mit dir verknüpft ist. Das hilft uns zu entscheiden, was wir verbessern. Die Daten werden nicht mit deiner Identität verbunden und nicht für Tracking oder Werbung verwendet."]),
                ("Absturz- und Leistungsberichte", ["Wenn die App abstürzt oder langsam läuft, können Diagnoseberichte von Apple an den Entwickler gesendet werden, um das Problem zu beheben. Sie identifizieren dich nicht."]),
                ("Feedback", ["Wenn du Feedback aus der App sendest, erhalten wir deine Nachricht. Sendest du es per E-Mail, erhalten wir außerdem deinen Namen und deine E-Mail-Adresse, damit wir antworten können. Wir verwenden sie nur, um dir zu antworten."]),
                ("Was auf deinem Gerät bleibt", ["Die zuletzt gewählten Stationen und die gewählte Stadt bleiben auf deinem Gerät. App-Einstellungen können in deinem eigenen iCloud-Account gesichert werden. Wenn du die App löschst, wird entfernt, was auf deinem Gerät liegt."]),
                ("Änderungen", ["Wenn sich diese Erklärung ändert, veröffentlichen wir die Aktualisierung zuerst auf dieser Seite.", "Gültig ab: 9. Dezember 2026"]),
            ],
        },
    },
}

PAGES = ["index.html", "support.html", "privacy.html"]
KIT = re.compile(r'<div class="card"><!--leeokit:privacy .*?<!--/leeokit:privacy--></div>', re.S)


def label(lang, name):
    L = TEXT[lang]
    return L["home"] if name == "index.html" else L[name.removesuffix(".html")]["title"]


def url(lang, name):
    return BASE + TEXT[lang]["dir"] + ("" if name == "index.html" else name)


def body(lang, kind):
    t = TEXT[lang][kind]
    out = [f'    <h1>{t["title"]}</h1>\n    <p class="lead">{t["lead"]}</p>']
    for heading, blocks in t["cards"]:
        rows = [f"      <h3>{heading}</h3>"]
        for block in blocks:
            if isinstance(block, list):
                rows += ["      <ul>", *(f"        <li>{item}</li>" for item in block), "      </ul>"]
            else:
                rows.append(f"      <p>{block}</p>")
        out.append('    <div class="card">\n' + "\n".join(rows) + "\n    </div>")
    return "\n\n".join(out) + "\n"


def page(lang, name):
    L = TEXT[lang]
    kind = name.removesuffix(".html")
    up = "../" if L["dir"] else ""
    nav = "\n".join(
        f'    <a href="{n}"' + (' aria-current="page"' if n == name else "") + f">{label(lang, n)}</a>"
        for n in PAGES
    )
    alternates = "\n".join(f'<link rel="alternate" hreflang="{code}" href="{url(code, name)}">' for code in TEXT)
    switch = " · ".join(
        f'<a href="{up}{TEXT[code]["dir"]}{name}" hreflang="{code}" lang="{code}"'
        + (' aria-current="page"' if code == lang else "") + f'>{TEXT[code]["name"]}</a>'
        for code in TEXT
    )
    return f"""<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>{L[kind]["title"]} · {L["app"]}</title>
<meta name="description" content="{L[kind]["description"]}">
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
{body(lang, kind)}
    <div class="contact">
      {L["contact"]}
    </div>
  </main>

  <footer class="site">
    © 2026 Leeo · <a href="support.html">{label(lang, "support.html")}</a> · <a href="privacy.html">{label(lang, "privacy.html")}</a>
    <nav aria-label="{L["lang_label"]}">{switch}</nav>
  </footer>
</div>
</body>
</html>
"""


for lang in TEXT:
    for name in PAGES[1:]:
        path = DOCS / TEXT[lang]["dir"] / name
        path.parent.mkdir(parents=True, exist_ok=True)
        html = page(lang, name)
        kit = KIT.search(path.read_text(encoding="utf-8")) if path.exists() else None
        if kit:   # LeeoKit 공용 절은 첫 카드 앞에 그대로 둔다
            html = html.replace('<div class="card">', kit[0] + '\n\n<div class="card">', 1)
        path.write_text(html, encoding="utf-8")
        print("wrote", path.relative_to(DOCS))
