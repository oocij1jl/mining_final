"""EXIT ON - 원본 데이터 수집 스크립트.

수집 대상(문화공공데이터광장 OpenAPI, 공식 명세: culture.go.kr openapiView.do?id=...):
  - 675 : 올림픽공원 2025 차량입출차·공연·날씨 연계 데이터  https://api.kcisa.kr/openapi/API_CPM_009/request
  - 96  : 올림픽공원 공연정보                               https://api.kcisa.kr/openapi/service/rest/meta/KSCperf
  - 353 : 올림픽공원 대관정보                               https://api.kcisa.kr/openapi/service/rest/meta12/getKSCD0803
  요청인자(명세): serviceKey(필수), numOfRows, pageNo. Accept: application/json 이면 JSON 응답.

서울 열린데이터광장 파일 다운로드(공식 페이지의 downloadFile() 이 POST 하는 경로와 동일):
  https://datafile.seoul.go.kr/bigfile/iot/inf/nio_download.do  (infId, seq, infSeq)
  - OA-12913 2025년 1~12월 버스노선별 정류장별 시간대별 승하차 인원 -> data/raw/bus_2025/
  - OA-15067 서울시 버스정류소 위치정보(2024-12, 2025-06, 2025-12 기준본, 컬럼정의) -> data/raw/bus_stop_location/
    (data_source 의 OA-21231 페이지는 '자치구정류장코드분류.xlsx'만 파일로 제공하고 좌표는 별도 인증키가 필요한
     OpenAPI 로만 제공되어, 동일 기관의 좌표 파일 데이터셋 OA-15067 을 사용)
  - OA-394 서울시 주요 공원현황(2026 하반기) -> data/raw/park_location/ (올림픽공원 공식 좌표·주소)
  응답 헤더의 파일명이 기대 파일명과 다르면 저장하지 않는다.

KSPO&CO 올림픽공원 공식 공연/행사 일정(월별 목록 JSON) -> data/raw/kspo_event_schedule/ (2차 품질개선 작업에서 추가)

공휴일은 preprocess_data.py 에서 holidays 라이브러리로 생성하고 API 675 '휴일' 필드와 교차검증한다.

원칙:
  - API 키는 .env 에서만 읽고 출력/로그에 노출하지 않는다.
  - 원본 페이지 응답은 data/raw/api/<id>/page_XXXX.json 으로 그대로 저장하고, 이미 존재하면 다시 받지 않는다.
  - API 675 는 '5초당 1회' 호출 제한(429 응답으로 확인)이 있어 모든 API 호출 간격을 5.5초로 둔다.

사용법:
  .venv/bin/python scripts/collect_data.py            # 전체
  .venv/bin/python scripts/collect_data.py --only 96  # 일부
  .venv/bin/python scripts/collect_data.py --force    # 기존 원본 페이지가 있어도 새로 수집(새 폴더에 저장)
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import math
import sys
import time
from pathlib import Path

import xml.etree.ElementTree as ET

import requests
from dotenv import dotenv_values

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
API_DIR = RAW / "api"
LOG = RAW / "collection_log.json"

APIS = {
    "675": {
        "name": "올림픽공원 2025 차량입출차·공연·날씨 연계 데이터",
        "url": "https://api.kcisa.kr/openapi/API_CPM_009/request",
        "spec": "https://www.culture.go.kr/data/openapi/openapiView.do?id=675",
        "env": "CULTURE_API_KEY_675",
        "rows": 1000,
    },
    # JSON 응답(Accept: application/json)에서는 675 의 DESCRIPTION(주차대수·방문객·기온·풍향·강수량·습도·휴일)이
    # null 로 내려오고 XML 응답에만 CDATA 로 들어 있음을 확인함 -> 675 는 XML 로 별도 수집해 전처리에 사용한다.
    "675_xml": {
        "name": "올림픽공원 2025 차량입출차·공연·날씨 연계 데이터 (XML 응답)",
        "url": "https://api.kcisa.kr/openapi/API_CPM_009/request",
        "spec": "https://www.culture.go.kr/data/openapi/openapiView.do?id=675",
        "env": "CULTURE_API_KEY_675",
        "rows": 1000,
        "format": "xml",
    },
    "96": {
        "name": "올림픽공원 공연정보",
        "url": "https://api.kcisa.kr/openapi/service/rest/meta/KSCperf",
        "spec": "https://www.culture.go.kr/data/openapi/openapiView.do?id=96",
        "env": "CULTURE_API_KEY_96",
        "rows": 500,
    },
    "353": {
        "name": "올림픽공원 대관정보",
        "url": "https://api.kcisa.kr/openapi/service/rest/meta12/getKSCD0803",
        "spec": "https://www.culture.go.kr/data/openapi/openapiView.do?id=353",
        "env": "CULTURE_API_KEY_353",
        "rows": 500,
    },
}
INTERVAL = 5.5  # seconds
MAX_RETRY = 4


def load_log() -> dict:
    if LOG.exists():
        return json.loads(LOG.read_text(encoding="utf-8"))
    return {}


def save_log(log: dict) -> None:
    LOG.write_text(json.dumps(log, ensure_ascii=False, indent=2), encoding="utf-8")


def _get(url: str, key: str, rows: int, page: int, fmt: str = "json"):
    """한 페이지 호출. 키는 예외 메시지에 노출되지 않도록 처리."""
    last = None
    for attempt in range(MAX_RETRY):
        try:
            r = requests.get(
                url,
                params={"serviceKey": key, "numOfRows": str(rows), "pageNo": str(page)},
                headers={"Accept": "application/json"} if fmt == "json" else {},
                timeout=60,
            )
        except requests.RequestException as e:  # noqa: PERF203
            last = f"{type(e).__name__}"
            time.sleep(INTERVAL * (attempt + 1))
            continue
        if r.status_code == 429:
            last = "HTTP 429 rate limit"
            time.sleep(INTERVAL * (attempt + 2))
            continue
        if r.status_code != 200:
            last = f"HTTP {r.status_code}"
            time.sleep(INTERVAL)
            continue
        if fmt == "xml":
            r.encoding = "utf-8"
            try:
                root = ET.fromstring(r.text)
            except ET.ParseError:
                last = "XML parse error"
                time.sleep(INTERVAL)
                continue
            code = root.findtext("header/resultCode")
            if code != "0000":
                last = f"resultCode={code}"
                time.sleep(INTERVAL)
                continue
            return r.text
        try:
            data = r.json()
        except ValueError:
            last = "JSON decode error"
            time.sleep(INTERVAL)
            continue
        code = data.get("response", {}).get("header", {}).get("resultCode")
        if code != "0000":
            last = f"resultCode={code}"
            time.sleep(INTERVAL)
            continue
        return data
    raise RuntimeError(f"page {page} 실패: {last}")


def _write(path: Path, d, fmt: str) -> None:
    if fmt == "xml":
        path.write_text(d, encoding="utf-8")
    else:
        path.write_text(json.dumps(d, ensure_ascii=False), encoding="utf-8")


def _total(path: Path, fmt: str) -> int:
    if fmt == "xml":
        return int(ET.parse(path).getroot().findtext("body/totalCount"))
    return int(json.loads(path.read_text(encoding="utf-8"))["response"]["body"]["totalCount"])


def _count(path: Path, fmt: str) -> int:
    if fmt == "xml":
        return len(ET.parse(path).getroot().findall("body/items/item"))
    items = json.loads(path.read_text(encoding="utf-8"))["response"]["body"].get("items") or {}
    it = items.get("item", []) if isinstance(items, dict) else items
    return len(it if isinstance(it, list) else [it])


def collect_api(api_id: str, force: bool, log: dict) -> None:
    cfg = APIS[api_id]
    env = dotenv_values(ROOT / ".env")
    key = env.get(cfg["env"])
    if not key:
        print(f"[{api_id}] .env 에 {cfg['env']} 가 없어 수집을 건너뜀")
        log[api_id] = {"status": "failed", "reason": f"{cfg['env']} 미설정"}
        return
    out = API_DIR / api_id
    if force and out.exists():
        out = API_DIR / f"{api_id}_{dt.datetime.now():%Y%m%d%H%M%S}"
    out.mkdir(parents=True, exist_ok=True)

    rows = cfg["rows"]
    fmt = cfg.get("format", "json")
    ext = "xml" if fmt == "xml" else "json"
    first = out / f"page_0001.{ext}"
    if not first.exists():
        d = _get(cfg["url"], key, rows, 1, fmt)
        _write(first, d, fmt)
        time.sleep(INTERVAL)
    total = _total(first, fmt)
    pages = max(1, math.ceil(total / rows))
    print(f"[{api_id}] totalCount={total}, numOfRows={rows}, pages={pages}")
    fetched = 0
    for p in range(1, pages + 1):
        f = out / f"page_{p:04d}.{ext}"
        if f.exists():
            continue
        try:
            d = _get(cfg["url"], key, rows, p, fmt)
        except RuntimeError as e:
            print(f"[{api_id}] {e}")
            log[api_id] = {"status": "partial", "reason": str(e), "dir": str(out.relative_to(ROOT))}
            save_log(log)
            return
        _write(f, d, fmt)
        fetched += 1
        print(f"[{api_id}] page {p}/{pages} 저장")
        time.sleep(INTERVAL)

    # 수집 레코드 수 검증
    n = sum(_count(f, fmt) for f in sorted(out.glob(f"page_*.{ext}")))
    status = "success" if n == total else "partial"
    log[api_id] = {
        "status": status,
        "name": cfg["name"],
        "endpoint": cfg["url"],
        "spec": cfg["spec"],
        "dir": str(out.relative_to(ROOT)),
        "total_count": total,
        "records_saved": n,
        "pages": pages,
        "num_of_rows": rows,
        "format": fmt,
        "collected_at": log.get(api_id, {}).get("collected_at") if fetched == 0 else dt.datetime.now().isoformat(timespec="seconds"),
    }
    if log[api_id]["collected_at"] is None:
        log[api_id]["collected_at"] = dt.datetime.fromtimestamp(first.stat().st_mtime).isoformat(timespec="seconds")
    print(f"[{api_id}] 저장 레코드 {n}/{total} -> {status}")


SEOUL_FILES = [
    # (infId, seq, infSeq, 기대 파일명, 저장 폴더)
    *[("OA-12913", seq, "3", f"2025년_버스노선별_정류장별_시간대별_승하차_인원_정보({m:02d}월).csv", "bus_2025")
      for m, seq in zip(range(1, 13), ["93", "94", "95", "96", "98", "99", "100", "101", "102", "103", "104", "105"])],
    ("OA-15067", "31", "1", "컬럼정의_서울시 버스정류소 위치정보.xlsx", "bus_stop_location"),
    ("OA-15067", "37", "1", "서울시버스정류소위치정보(20241209).xlsx", "bus_stop_location"),
    ("OA-15067", "42", "1", "서울시버스정류소위치정보(20250624).xlsx", "bus_stop_location"),
    ("OA-15067", "48", "1", "서울시버스정류소위치정보(20251209).xlsx", "bus_stop_location"),
    ("OA-394", "6", "3", "서울시 주요 공원현황(2026 하반기).xlsx", "park_location"),
]
SEOUL_DL = "https://datafile.seoul.go.kr/bigfile/iot/inf/nio_download.do?&useCache=false"


def _exists_nfc(folder: Path, name: str) -> bool:
    import unicodedata
    target = unicodedata.normalize("NFC", name)
    return folder.exists() and any(unicodedata.normalize("NFC", p.name) == target for p in folder.iterdir())


def collect_seoul_files(log: dict) -> None:
    import re
    import unicodedata
    res = {}
    for inf_id, seq, inf_seq, name, sub in SEOUL_FILES:
        folder = RAW / sub
        folder.mkdir(parents=True, exist_ok=True)
        if _exists_nfc(folder, name):
            res[name] = "exists"
            continue
        try:
            r = requests.post(SEOUL_DL, data={"infId": inf_id, "seqNo": "", "seq": seq, "infSeq": inf_seq},
                              headers={"User-Agent": "Mozilla/5.0",
                                       "Referer": f"https://data.seoul.go.kr/dataList/{inf_id}/S/1/datasetView.do"},
                              timeout=300)
            cd = r.headers.get("Content-Disposition", "")
            m = re.search(r'filename="(.*)"', cd)
            got = m.group(1).encode("latin-1").decode("utf-8") if m else ""
            if r.status_code == 200 and unicodedata.normalize("NFC", got) == name:
                (folder / name).write_bytes(r.content)
                res[name] = f"downloaded {dt.datetime.now().isoformat(timespec='seconds')}"
            else:
                res[name] = f"failed: HTTP {r.status_code}, filename={got!r}"
        except requests.RequestException as e:
            res[name] = f"failed: {type(e).__name__}"
        print(f"[seoul] {name}: {res[name]}")
        time.sleep(2)
    log["seoul_files"] = res


KSPO_URL = "https://www.ksponco.or.kr/olympicpark/eventInfo/eventInfoListAjax.es"
KSPO_REF = "https://www.ksponco.or.kr/olympicpark/eventInfo/eventInfoList?mid=a20301010100"
KSPO_MONTHS = ["202412"] + [f"2025{m:02d}" for m in range(1, 13)]


def collect_kspo_schedule(log: dict) -> None:
    """한국체육산업개발(KSPO&CO) 올림픽공원 누리집 '공연/행사 일정안내' 월별 목록(공식 공개 일정).
    누리집 화면이 호출하는 것과 같은 요청(POST JSON {nowYM, plcCd:''})을 월별 1회, 2초 간격으로 보낸다.
    이미 받은 달은 다시 받지 않는다."""
    out = RAW / "kspo_event_schedule"
    out.mkdir(parents=True, exist_ok=True)
    res = {}
    for ym in KSPO_MONTHS:
        f = out / f"eventInfoListAjax_{ym}.json"
        if f.exists():
            res[ym] = "exists"
            continue
        try:
            r = requests.post(KSPO_URL, data=json.dumps({"nowYM": ym, "plcCd": ""}),
                              headers={"Content-Type": "application/json;charset=UTF-8",
                                       "User-Agent": "Mozilla/5.0", "Referer": KSPO_REF}, timeout=60)
            r.json()  # JSON 형식 확인
            f.write_text(r.text, encoding="utf-8")
            res[ym] = f"downloaded {dt.datetime.now().isoformat(timespec='seconds')}"
        except (requests.RequestException, ValueError) as e:
            res[ym] = f"failed: {type(e).__name__}"
        time.sleep(2)
    log["kspo_event_schedule"] = res


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", choices=list(APIS), help="수집할 API id")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--skip-seoul", action="store_true", help="서울 열린데이터광장 파일 다운로드 생략")
    a = ap.parse_args(argv)
    log = load_log()
    if not a.skip_seoul and not a.only:
        collect_seoul_files(log)
        collect_kspo_schedule(log)
        save_log(log)
    for api_id in a.only or list(APIS):
        try:
            collect_api(api_id, a.force, log)
        except Exception as e:  # 하나의 API 실패로 전체가 멈추지 않도록
            print(f"[{api_id}] 실패: {type(e).__name__}: {e}")
            log[api_id] = {"status": "failed", "reason": f"{type(e).__name__}: {e}"}
        save_log(log)
    return 0


if __name__ == "__main__":
    sys.exit(main())
