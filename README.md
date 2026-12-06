# EXIT ON — 공연 일정 및 기상조건을 활용한 올림픽공원 주변 교통수요 예측 (데이터 준비)

이 저장소는 **데이터 수집 → 원본 보존 → 전처리 → 결합 → 품질검증** 단계까지만 다룬다. 분석·모델링은 하지 않았다.

## 빠른 시작
```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```
```bash
cp .env.example .env   # 문화공공데이터광장 API 키 3개 입력
```
```bash
.venv/bin/python scripts/collect_data.py && .venv/bin/python scripts/preprocess_data.py && .venv/bin/python scripts/validate_data.py
```

## 구조
```
data/raw/          원본 (수정 금지). API 응답, 서울 열린데이터 CSV/XLSX, collection_log.json
data/processed/    정제·결합 결과 CSV (UTF-8-SIG)
scripts/           collect_data.py · preprocess_data.py · validate_data.py
reports/           data_inventory · preprocessing_log · data_quality_report · data_dictionary · handoff
```

## 핵심 결과물
- `data/processed/exit_on_subway_master.csv`
  - 관측 단위: 지하철 날짜×시간대×호선×역
  - 결합 정보: 공휴일, 공연일, 시간별 차량·날씨
- `data/processed/exit_on_bus_master.csv`
  - 관측 단위: 버스 월×정류장×시간대
  - 결합 정보: 월별 달력·공연일수 요약
  - 원본이 월 합계라서 일 단위가 아니다.

먼저 `reports/handoff.md` 를 읽을 것.

## 2차 품질 개선 (2026-12-06)
- 권장 분석 준비 파일: `data/processed/exit_on_subway_ready_v2.csv`(6~23시 공통 + S-DoT 기상), `data/processed/bus_monthly_ready.csv`
- 개선 스크립트: `scripts/improve_data.py`, `scripts/build_weather_enhanced.py`, `scripts/validate_improved.py`
- 문서: `reports/handoff_v2.md`, `reports/feature_availability.md`

## 보안
API 키는 `.env` 에만 저장한다(`.gitignore` 에 등록됨). 코드·로그·문서에는 키를 쓰지 않는다.
