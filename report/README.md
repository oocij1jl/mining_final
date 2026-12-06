# report/ — 보고서 작업 폴더

| 파일 | 상태 |
|---|---|
| `report.md` | **초안 v0.2 (DRAFT, R 분석 기준 반영)**: 1·2·3장, 5장 기본 틀, 10장 구조 작성. 4·6·7·8·9장은 `[Codex 분석 결과 삽입 예정]` 표시 |
| `final_report.pdf` | 아직 만들지 않음. Codex 결과를 모두 반영하고 표시가 하나도 남지 않았을 때만 생성 |

## 제출 파일명 (학번·이름은 사용자가 지정)
- 표지 placeholder: `{{STUDENT_ID}}`, `{{STUDENT_NAME}}` (`report.md` 표지 표)
- 최종 PDF 파일명 형식: `{{STUDENT_ID}}_{{STUDENT_NAME}}_EXIT_ON_final_report.pdf`
- 초안을 PDF로 뽑아야 하면 `DRAFT_` 접두어를 붙인다(예: `DRAFT_report_v0.1.pdf`). 최종본과 섞이지 않게 하기 위해서다.

## PDF 제작 계획 (2차 작업 때)
- 현재 환경에는 pandoc, LaTeX, weasyprint가 없다. Google Chrome은 있다.
- 계획: `report.md` → HTML(한글 글꼴: Apple SD Gothic Neo / Noto Sans KR, 표·그림 CSS) → Chrome headless 인쇄로 PDF를 만든다.
- 그림은 `analysis/figures/`에서 직접 참조하거나 `report/assets/`로 복사한다(`analysis/` 파일은 수정하지 않는다).

## 언어 구분 (2026-12-06 확정)
- 데이터 수집·전처리·품질검증: Python (`scripts/*.py`)
- EDA·시각화·회귀·분류·성능평가: R (`analysis/scripts/*.R`, Codex 담당)

## 반영 전 체크리스트
- [ ] `analysis/manifest.json`, `analysis/results.md` 확인
- [ ] 성능표 수치를 원본 CSV(`analysis/tables/`)와 대조
- [ ] 5장 변수 그룹·분할 기간·알고리즘·R 함수/패키지를 `analysis/scripts/*.R`와 대조
- [ ] 10.5 실행 환경에 R 버전·패키지 버전 기재(`sessionInfo()` 출력 기준)
- [ ] R 패키지 참고문헌을 `citation()` 기준으로 추가
- [ ] 결측 처리(공연 미확정 34일, 기상 결측) 방식 기재
- [ ] `[Codex 분석 결과 삽입 예정]`, `[Codex 확인 후 기재]` 표시 전부 제거
- [ ] 학번·이름 반영
