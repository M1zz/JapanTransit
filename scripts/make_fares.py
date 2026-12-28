#!/usr/bin/env python3
"""data/fares.json 을 만들고 도에이 공개 요금(ODPT)과 전수 대조한다.

사용법: python3 scripts/make_fares.py <자료 폴더>
  자료 폴더: 위키백과 노선 문서 원문(<노선>.txt)과 ODPT 도에이 요금(toei.json). 없으면 내려받는다.
요금이 바뀌면 아래 표만 고쳐 다시 돌린다.
"""
import heapq, json, re, sys, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGES = {"G": "東京メトロ銀座線", "M": "東京メトロ丸ノ内線", "H": "東京メトロ日比谷線", "T": "東京メトロ東西線",
         "C": "東京メトロ千代田線", "Y": "東京メトロ有楽町線", "Z": "東京メトロ半蔵門線", "N": "東京メトロ南北線",
         "F": "東京メトロ副都心線", "A": "都営地下鉄浅草線", "I": "都営地下鉄三田線", "S": "都営地下鉄新宿線",
         "E": "都営地下鉄大江戸線"}
ODPT = "https://api-public.odpt.org/api/v4/odpt:RailwayFare.json"  # 전체 파일. 조건을 붙인 주소는 앞 1,000건만 준다
WIKI = "https://ja.wikipedia.org/wiki/"
NETWORKS = [
    {"operator": "東京メトロ", "since": "2023-03-18", "source": WIKI + "東京地下鉄",
     "lines": ["G", "M", "Mb", "H", "T", "C", "Cb", "Y", "Z", "N", "F"],
     "bands": [(6, 178, 180), (11, 209, 210), (19, 252, 260), (27, 293, 300), (40, 324, 330)],
     # 旅客営業規程 第13条: 요금 계산용 킬로가 영업 킬로와 다른 구간
     "override": {("綾瀬", "北千住"): 2.5, ("日比谷", "霞ケ関"): 1.2, ("霞ケ関", "国会議事堂前"): 0.7,
                  ("青山一丁目", "永田町"): 1.3, ("小竹向原", "千川"): 1.0, ("要町", "池袋"): 1.2,
                  ("溜池山王", "虎ノ門"): 0.6, ("赤坂見附", "溜池山王"): 0.9, ("永田町", "溜池山王"): 0.9,
                  ("四ツ谷", "永田町"): 1.3, ("渋谷", "表参道"): 1.3},
     "joined": [("赤坂見附", "永田町"), ("国会議事堂前", "溜池山王"), ("上野広小路", "仲御徒町"),
                ("淡路町", "新御茶ノ水"), ("日比谷", "有楽町"), ("銀座", "銀座一丁目"), ("築地", "新富町"),
                ("人形町", "水天宮前"), ("虎ノ門", "虎ノ門ヒルズ")],
     "fixed": [(["綾瀬", "北千住"], 155, 160)]},
    {"operator": "都営地下鉄", "since": "2019-10-01", "source": WIKI + "都営地下鉄",
     "lines": ["A", "I", "S", "E", "Et"],
     "bands": [(4, 178, 180), (9, 220, 220), (15, 272, 280), (21, 325, 330), (27, 377, 380), (46, 430, 430)],
     "override": {}, "joined": [("東日本橋", "馬喰横山")],
     "fixed": [(["目黒", "白金台", "白金高輪"], 178, 180)]},
]
# JR동일본 幹線 A표 (運賃改定のご案内 17쪽, https://www.jreast.co.jp/2026unchin-kaitei/assets/pdf/pamphlet.pdf)
JR_BANDS = [(3, 155, 160), (6, 199, 200), (10, 209, 210), (15, 253, 260), (20, 341, 350), (25, 440, 440),
            (30, 528, 530), (35, 616, 620), (40, 715, 720), (45, 803, 810), (50, 902, 910), (60, 1034, 1040),
            (70, 1221, 1230), (80, 1408, 1410), (90, 1595, 1600), (100, 1782, 1790), (120, 2090, 2090),
            (140, 2420, 2420), (160, 2750, 2750)]
# 개찰구 없이 이어지는 JR ↔ 메트로 역: 어디까지가 어느 회사 요금인지 갈려 금액을 말하지 않는다
OPEN_GATES = ["綾瀬", "北千住", "中野", "西船橋"]
# 메트로 ↔ 도에이로 지정된 환승역 [메트로 역, 도에이 역]
# https://www.tokyometro.jp/ticket/guide/transfertime/index.html 과 개찰구 안에서 갈아타는 九段下 · 白金高輪(같은 역사인 目黒 · 白金台 포함)
TRANSFERS = [[n, n] for n in ("浅草 日本橋 新橋 新宿三丁目 大手町 人形町 東銀座 日比谷 神保町 市ケ谷 中野坂上 青山一丁目 六本木 "
             "麻布十番 月島 門前仲町 本郷三丁目 飯田橋 清澄白河 住吉 押上 東新宿 九段下 白金高輪 白金台 目黒").split()] + [
    ["淡路町", "小川町"], ["新御茶ノ水", "小川町"], ["水天宮前", "人形町"], ["有楽町", "日比谷"], ["上野広小路", "上野御徒町"],
    ["仲御徒町", "上野御徒町"], ["後楽園", "春日"], ["新宿", "新宿西口"], ["秋葉原", "岩本町"]]


def fetch(url, path):
    if not path.exists():
        req = urllib.request.Request(url, headers={"User-Agent": "fare-table-builder/1.0"})
        path.write_bytes(urllib.request.urlopen(req, timeout=30).read())
    return path.read_text(encoding="utf-8")


def same(name):
    return name.replace("ヶ", "ケ")


def gaps(text):
    """역 목록 표에서 이웃한 두 역과 그 사이 킬로."""
    text = re.sub(r"(?s)<ref[^>/]*>.*?</ref>|<ref[^>]*/>|<!--.*?-->|&nbsp;|\{\{right\}\}", "", text)
    text = re.sub(r"\[\[(?:ファイル|file|File)[^\]]*\]\]", "", text)
    text = re.sub(r"\[\[([^|\]]*)(?:\|[^\]]*)?\]\]", r"\1", text)
    out, last = {}, None
    for row in re.split(r"\n\|-[^\n]*", text):
        head, *cells = row.split("\n|")
        if not re.search(r"[A-Z]b?-\d\d\s*$", head):
            continue
        cells = [re.sub(r'^(?:\s*[\w-]+="[^"]*")+\s*\|?', "", c).strip() for c in cells]
        name = re.match(r"(.+?)駅", cells[0])
        if not name:
            continue
        here = same(name.group(1))
        nums = [float(c) for c in cells[1:5] if re.fullmatch(r"\d+\.\d", c)]
        if last and len(nums) >= 2:
            out[frozenset((last, here))] = nums[0]
        last = here
    return out


def cheapest(links, start):
    near = {}
    for a, b, km in links:
        near.setdefault(a, []).append((b, km)); near.setdefault(b, []).append((a, km))
    best, queue = {start: 0}, [(0, start)]
    while queue:
        d, n = heapq.heappop(queue)
        if d > best[n]: continue
        for m, km in near[n]:
            if round(d + km, 1) < best.get(m, 1e9):
                best[m] = round(d + km, 1); heapq.heappush(queue, (best[m], m))
    return best


def main():
    cache = Path(sys.argv[1]); cache.mkdir(parents=True, exist_ok=True)
    jobs = [(f"https://ja.wikipedia.org/w/index.php?title={urllib.parse.quote(t)}&action=raw", cache / f"{k}.txt") for k, t in PAGES.items()]
    jobs.append((ODPT, cache / "toei.json"))
    with ThreadPoolExecutor(5) as pool:
        texts = list(pool.map(lambda j: fetch(*j), jobs))
    table = {k: gaps(t) for k, t in zip(PAGES, texts)}
    result, problems = [], []
    for net in NETWORKS:
        links = []
        for lid in net["lines"]:
            line = json.loads((ROOT / f"data/lines/{lid}.json").read_text(encoding="utf-8"))
            page = table[{"Mb": "M", "Cb": "C", "Et": "E"}.get(lid, lid)]
            names = [s["ja"] for s in line["stations"]]
            pairs = list(zip(names, names[1:])) + ([(names[-1], names[0])] if line["circular"] else [])
            for a, b in pairs:
                km = net["override"].get((a, b)) or net["override"].get((b, a)) or page.get(frozenset((same(a), same(b))))
                if km is None: problems.append(f"{lid}: {a} - {b} 킬로를 못 찾음")
                else: links.append([a, b, km])
        links += [[a, b, 0] for a, b in net["joined"]]
        result.append({"operator": net["operator"], "since": net["since"], "source": net["source"],
                       "bands": [{"km": k, "ic": i, "ticket": t} for k, i, t in net["bands"]],
                       "links": links,
                       "fixed": [{"stations": s, "ic": i, "ticket": t} for s, i, t in net["fixed"]]})
    if problems:
        sys.exit("\n".join(problems))
    bad, total = check_toei(result[1], json.loads(texts[-1]))
    print(f"도에이 공개 요금 {total}건 대조, 다름 {len(bad)}건")
    for b in bad[:40]: print("  ", *b)
    jr, wrong = jr_east()
    bad += wrong
    if bad: sys.exit(1)
    result.append(jr)
    stations = [{same(x) for a, b, _ in n["links"] for x in (a, b)} for n in result[:2]]
    for m, t in TRANSFERS:
        if m not in stations[0] or t not in stations[1]: sys.exit(f"환승역 이름이 틀렸다: {m} {t}")
    data = {"about": "역 사이 요금 계산용 킬로와 회사별 요금표. scripts/make_fares.py 가 만든다. 손으로 고치지 않는다.",
            "transferDiscount": {"operators": ["東京メトロ", "都営地下鉄"], "yen": 70, "stations": TRANSFERS},
            "openGates": {"operators": ["東京メトロ", "JR東日本"], "stations": OPEN_GATES}, "networks": result}
    text = json.dumps(data, ensure_ascii=False, indent=1)
    text = re.sub(r"\[\s+(\"[^\]]*?)\s+\]", lambda m: "[" + re.sub(r"\s*\n\s*", " ", m.group(1)) + "]", text)
    (ROOT / "data/fares.json").write_text(text + "\n", encoding="utf-8")


def jr_east():
    """킬로 표로 셈한 요금을 공표된 구간 요금과 맞춰 보고, 따로 정한 구간만 fixed 로 남긴다."""
    def lines(name):
        return [l.split() for l in (ROOT / "scripts" / name).read_text(encoding="utf-8").splitlines() if l and l[0] != "#"]
    links = []
    for row in lines("jr_east_km.txt"):
        stops = list(zip(row[::2], map(float, row[1::2])))
        links += [[a, b, round(y - x, 1)] for (a, x), (b, y) in zip(stops, stops[1:])]
    assert all(km > 0 for _, _, km in links)
    fixed, bad, rows = [], [], lines("jr_east_published.txt")
    for a, b, kind, ic, ticket in rows:
        km = cheapest(links, a)[b]
        got = next((i, t) for k, i, t in JR_BANDS if km <= k)
        want = (int(ic), int(ticket))
        if got == want: continue
        if kind == "継": fixed.append({"stations": [a, b], "ic": want[0], "ticket": want[1]})
        else: bad.append((a, b, km, got, want))
    print(f"JR동일본 공표 구간 {len(rows)}건 대조, 다름 {len(bad)}건, 따로 정한 요금 {len(fixed)}건")
    for b in bad: print("  ", *b)
    known, missing = {same(x) for a, b, _ in links for x in (a, b)}, set()
    for f in (ROOT / "data/lines").glob("*.json"):
        line = json.loads(f.read_text(encoding="utf-8"))
        if line["operator"] == "JR東日本" and line.get("region") != "sendai":
            missing |= {s["ja"] for s in line["stations"]} - {x for x in known} - {"空港第2ビル", "成田空港"}
    missing = {m for m in missing if same(m) not in known}
    if missing: sys.exit(f"킬로가 없는 JR 역: {sorted(missing)}")
    return {"operator": "JR東日本", "since": "2026-03-14", "source": "https://www.jreast.co.jp/2026unchin-kaitei/assets/pdf/pamphlet.pdf",
            "bands": [{"km": k, "ic": i, "ticket": t} for k, i, t in JR_BANDS], "links": links, "fixed": fixed}, bad


def check_toei(net, rows):
    """ODPT 역 id(Toei.Oedo.Daimon) → 앱 역 이름은 영어 이름으로 맞춘다."""
    key = lambda s: re.sub(r"[^a-z]", "", s.lower())
    names = {}
    for lid, rail in [("A", "Asakusa"), ("I", "Mita"), ("S", "Shinjuku"), ("E", "Oedo"), ("Et", "Oedo")]:
        for s in json.loads((ROOT / f"data/lines/{lid}.json").read_text(encoding="utf-8"))["stations"]:
            names[(rail, key(s["en"]))] = s["ja"]
    fixed = net["fixed"][0]
    rails = {rail for rail, _ in names}
    memo, bad, total, unknown = {}, [], 0, set()
    for r in rows:
        # 노면전차(荒川線)와 日暮里・舎人ライナー는 요금 체계가 다르다
        if any(r[k].split(".")[2] not in rails for k in ("odpt:fromStation", "odpt:toStation")): continue
        ends = []
        for side in ("odpt:fromStation", "odpt:toStation"):
            _, rail, st = r[side].split(":")[1].split(".")
            ends.append(names.get((rail, key(st))) or unknown.add((rail, st)))
        if None in ends or ends[0] == ends[1]: continue
        a, b = ends
        total += 1
        if a not in memo: memo[a] = cheapest(net["links"], a)
        km = memo[a][b]
        band = next(x for x in net["bands"] if km <= x["km"])
        got = (band["ic"], band["ticket"])
        if a in fixed["stations"] and b in fixed["stations"]: got = (fixed["ic"], fixed["ticket"])
        want = (r["odpt:icCardFare"], r["odpt:ticketFare"])
        if got != want: bad.append((a, b, km, got, want))
    if unknown: sys.exit(f"이름을 못 맞춘 역: {sorted(unknown)}")
    return bad, total


main()
