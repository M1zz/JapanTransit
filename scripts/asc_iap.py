#!/usr/bin/env python3
"""
일본길찾기 Pro 상품 셋을 App Store Connect 에 맞춘다. 기본은 미리 보기, --apply 로 올린다.

    python3 scripts/asc_iap.py            # 무엇이 바뀌는지 보기
    python3 scripts/asc_iap.py --apply    # 올리기

이미 있는 상품의 값은 건드리지 않는다. 심사 그림은 docs/screenshots/iap-review/<상품 ID>.png 를 올린다
(찍는 법: 디버그 앱을 `-reviewShot <상품 ID>` 로 띄운다).
"""

import hashlib
import os
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from asc import APP_ID, all_pages, call

APPLY = "--apply" in sys.argv
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
B = "com.leeo.japantransit.pro"
# 상품: (기간, 정해 둔 한국 값). 한국 값이 기준이고 다른 나라는 애플이 환산한 값이다.
PRODUCTS = {f"{B}.monthly": ("ONE_MONTH", "2200"), f"{B}.yearly": ("ONE_YEAR", "7700"), f"{B}.lifetime": (None, "17000")}
BASE = "KOR"

# 언어: (월간, 연간, 평생, 설명, 평생 설명, 앱 이름). 이름 30자 · 설명 55자.
TEXT = {
    "ko": ("Pro 월간", "Pro 연간", "Pro 평생", "하루에 갈 곳을 몇 곳이든 넣고 이어서 안내받아요", "한 번 결제로 하루 일정을 평생 써요", "일본길찾기 Pro"),
    "en-US": ("Pro Monthly", "Pro Yearly", "Pro Lifetime", "Guidance through every stop of your day", "Pay once for day plans with as many stops as you like", "Pro"),
    "ja": ("Pro 月額", "Pro 年額", "Pro 買い切り", "一日の行き先をいくつでも続けて案内します", "一度のお支払いで一日の予定をずっと使えます", "Pro"),
    "zh-Hans": ("Pro 月度", "Pro 年度", "Pro 终身", "一天的目的地不限数量，逐站连续引导", "一次付款，永久使用一日行程", "Pro"),
    "zh-Hant": ("Pro 月費", "Pro 年費", "Pro 終身", "一天的目的地不限數量，逐站連續引導", "一次付款，永久使用一日行程", "Pro"),
    "es-ES": ("Pro mensual", "Pro anual", "Pro de por vida", "Te guía por todas las paradas de tu día", "Un solo pago para planificar tus días siempre", "Pro"),
    "fr-FR": ("Pro mensuel", "Pro annuel", "Pro à vie", "Vous guide à chaque étape de votre journée", "Un seul paiement pour planifier toutes vos journées", "Pro"),
    "de-DE": ("Pro monatlich", "Pro jährlich", "Pro dauerhaft", "Führt dich durch alle Stationen deines Tages", "Einmal zahlen, Tagespläne dauerhaft nutzen", "Pro"),
}
NOTE = ("Pro unlocks day plans with more than one destination. Everything else, including single-trip guidance, is free. "
        "To find it: Directions tab > Day plan > add a starting station and one destination, then add another place. "
        "Also in Settings (gear button) > Plan & Support.")


def table():
    for locale, t in TEXT.items():
        for name in t[:3]:
            assert len(name) <= 30, (locale, name)
        for desc in t[3:5]:
            assert len(desc) <= 55, (locale, desc, len(desc))


def post(kind, attributes, relationships, path=None, included=None):
    rel = {k: {"data": v if isinstance(v, list) else {"type": v[0], "id": v[1]}} for k, v in relationships.items()}
    body = {"data": {"type": kind, "attributes": attributes, "relationships": rel}}
    if included:
        body["included"] = included
    return call("POST", path or f"/v1/{kind}", body)["data"]


def territories():
    return [{"type": "territories", "id": t["id"]} for t in all_pages("/v1/territories?limit=200")]


def base_point(path, price):
    return next(p["id"] for p in all_pages(f"{path}/pricePoints?filter[territory]={BASE}&limit=200")
                if float(p["attributes"]["customerPrice"]) == float(price))


def create_subscription(group, pid, period, price):
    sub = post("subscriptions", {"name": pid, "productId": pid, "familySharable": False, "subscriptionPeriod": period,
                                 "groupLevel": 1, "reviewNote": NOTE}, {"group": ("subscriptionGroups", group["id"])})
    me = ("subscriptions", sub["id"])
    post("subscriptionAvailabilities", {"availableInNewTerritories": True},
         {"subscription": me, "availableTerritories": territories()})
    base = base_point(f"/v1/subscriptions/{sub['id']}", price)
    points = {p["relationships"]["territory"]["data"]["id"]: p["id"]
              for p in all_pages(f"/v1/subscriptionPricePoints/{base}/equalizations?include=territory&limit=200")}
    points[BASE] = base
    with ThreadPoolExecutor(6) as ex:
        list(ex.map(lambda tp: post("subscriptionPrices", {"preserveCurrentPrice": False, "startDate": None},
                                    {"subscription": me, "subscriptionPricePoint": ("subscriptionPricePoints", tp[1]),
                                     "territory": ("territories", tp[0])}), points.items()))
    print(f"    값 {len(points)}개 나라")
    return sub


def create_lifetime(pid, price):
    iap = post("inAppPurchases", {"name": pid, "productId": pid, "inAppPurchaseType": "NON_CONSUMABLE", "reviewNote": NOTE},
               {"app": ("apps", APP_ID)}, path="/v2/inAppPurchases")
    me = ("inAppPurchases", iap["id"])
    point = base_point(f"/v2/inAppPurchases/{iap['id']}", price)
    call("POST", "/v1/inAppPurchasePriceSchedules", {
        "data": {"type": "inAppPurchasePriceSchedules", "relationships": {
            "inAppPurchase": {"data": {"type": me[0], "id": me[1]}},
            "baseTerritory": {"data": {"type": "territories", "id": BASE}},
            "manualPrices": {"data": [{"type": "inAppPurchasePrices", "id": "${p}"}]}}},
        "included": [{"type": "inAppPurchasePrices", "id": "${p}", "attributes": {"startDate": None},
                      "relationships": {"inAppPurchasePricePoint": {"data": {"type": "inAppPurchasePricePoints", "id": point}}}}]})
    post("inAppPurchaseAvailabilities", {"availableInNewTerritories": True},
         {"inAppPurchase": me, "availableTerritories": territories()})
    return iap


def localize(res, owner_rel, owner_type, owner_id, list_path, wanted):
    have = {x["attributes"]["locale"]: x for x in all_pages(list_path)} if owner_id else {}
    for locale, attrs in wanted.items():
        cur = have.get(locale)
        if cur and all(cur["attributes"].get(k) == v for k, v in attrs.items()):
            continue
        print(f"    {locale}: {' · '.join(attrs.values())}")
        if not APPLY:
            continue
        if cur:
            call("PATCH", f"/v1/{res}/{cur['id']}", {"data": {"type": res, "id": cur["id"], "attributes": attrs}})
        else:
            post(res, {"locale": locale, **attrs}, {owner_rel: (owner_type, owner_id)})


def review_shot(res, owner_rel, owner_type, item_id, path, pid):
    file = os.path.join(ROOT, "docs", "screenshots", "iap-review", f"{pid}.png")
    if not os.path.exists(file) or call("GET", path).get("data"):
        return
    print("    심사 그림")
    data = open(file, "rb").read()
    shot = post(res, {"fileName": os.path.basename(file), "fileSize": len(data)}, {owner_rel: (owner_type, item_id)})
    for op in shot["attributes"]["uploadOperations"]:
        urllib.request.urlopen(urllib.request.Request(
            op["url"], data=data[op["offset"]:op["offset"] + op["length"]], method=op["method"],
            headers={h["name"]: h["value"] for h in op["requestHeaders"]})).read()
    call("PATCH", f"/v1/{res}/{shot['id']}", {"data": {"type": res, "id": shot["id"], "attributes": {
        "uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})


def main():
    table()
    groups = all_pages(f"/v1/apps/{APP_ID}/subscriptionGroups?limit=50")
    group = groups[0] if groups else None
    if not group:
        print("새 구독 묶음 Pro")
        if APPLY:
            group = post("subscriptionGroups", {"referenceName": "Pro"}, {"app": ("apps", APP_ID)})
    gid = group and group["id"]
    localize("subscriptionGroupLocalizations", "subscriptionGroup", "subscriptionGroups", gid,
             f"/v1/subscriptionGroups/{gid}/subscriptionGroupLocalizations?limit=200",
             {loc: {"name": t[5]} for loc, t in TEXT.items()})
    subs = {s["attributes"]["productId"]: s for s in all_pages(f"/v1/subscriptionGroups/{gid}/subscriptions?limit=50")} if gid else {}
    iaps = {x["attributes"]["productId"]: x for x in all_pages(f"/v1/apps/{APP_ID}/inAppPurchasesV2?limit=200")}

    for i, (pid, (period, price)) in enumerate(PRODUCTS.items()):
        item = (subs if period else iaps).get(pid)
        print(f"{pid}: {item['attributes']['state'] if item else '새로 만든다, ₩' + price}")
        if not item and APPLY:
            item = create_subscription(group, pid, period, price) if period else create_lifetime(pid, price)
        iid = item and item["id"]
        words = {loc: {"name": t[i], "description": t[3] if period else t[4]} for loc, t in TEXT.items()}
        if period:
            localize("subscriptionLocalizations", "subscription", "subscriptions", iid,
                     f"/v1/subscriptions/{iid}/subscriptionLocalizations?limit=200", words)
            if APPLY:
                review_shot("subscriptionAppStoreReviewScreenshots", "subscription", "subscriptions", iid,
                            f"/v1/subscriptions/{iid}/appStoreReviewScreenshot", pid)
        else:
            localize("inAppPurchaseLocalizations", "inAppPurchaseV2", "inAppPurchases", iid,
                     f"/v2/inAppPurchases/{iid}/inAppPurchaseLocalizations?limit=200", words)
            if APPLY:
                review_shot("inAppPurchaseAppStoreReviewScreenshots", "inAppPurchaseV2", "inAppPurchases", iid,
                            f"/v2/inAppPurchases/{iid}/appStoreReviewScreenshot", pid)


if __name__ == "__main__":
    main()
