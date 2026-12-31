# Codyssey B4-2: 시스템 장애 분석 리포트

`agent-leak-app`에서 발생한 OOM, CPU 과점유, Deadlock의 원인을 로그와 관제 데이터로 분석했다.

## 리포트

| 장애 | 원인 요약 | 조치 (Before → After) |
|---|---|---|
| [OOM](reports/01-oom.md) | 메모리가 한도를 넘어 `MemoryGuard`가 앱을 종료함 | `MEMORY_LIMIT` 256 → 512 |
| [CPU 과점유](reports/02-cpu.md) | CPU 부하가 50%를 넘어 `Watchdog`이 앱을 종료함 | `CPU_MAX_OCCUPY` 100 → 50 |
| [Deadlock](reports/03-deadlock.md) | 두 스레드가 서로의 자원을 기다리며 앱이 멈춤 | `MULTI_THREAD_ENABLE` true → false |

### 운영 개선과 회고

- [운영 개선 분석](reports/05-operations.md): `monitor.sh` 개선안, 가장 치명적인 장애, 동시 장애 우선순위, 코드 개선, 회고

### 보너스

- [스케줄링 알고리즘 추론](reports/04-scheduling.md): 정상 실행 로그의 순서와 시간 간격을 분석해 FCFS로 추론함

## 실험 방법

- 실행 환경: Ubuntu 24.04 컨테이너 (메모리 1GB, CPU 1개)
- 장애마다 환경변수를 하나만 바꾸어 Before와 After를 비교했다.
- 로그의 시간은 모두 UTC이다. 한국 시간은 9시간을 더하면 된다.

| 증거 폴더 | 메모리 / CPU / 멀티스레드 | 용도 |
|---|---|---|
| [oom-before-256MB-thread-false](evidence/oom-before-256MB-thread-false) | 256 / 50 / false | OOM Before |
| [cpu-before-100](evidence/cpu-before-100) | 512 / 100 / false | CPU Before (1차, 1초 평균) |
| [cpu-before-100-spike](evidence/cpu-before-100-spike) | 512 / 100 / false | CPU Before (2차, 0.1초 간격) |
| [cpu-after-50-spike](evidence/cpu-after-50-spike) | 512 / 50 / false | CPU After (0.1초 간격) |
| [deadlock-before-thread-true](evidence/deadlock-before-thread-true) | 512 / 50 / true | Deadlock Before |
| [deadlock-before-thread-wait](evidence/deadlock-before-thread-wait) | 512 / 50 / true | Deadlock Before (2차, 스레드 대기 상태 확인) |
| [after-normal-512-50-false](evidence/after-normal-512-50-false) | 512 / 50 / false | OOM, Deadlock After |
| [oom-before-256MB](evidence/oom-before-256MB) | 256 / 50 / true | OOM 첫 실행 (참고용) |

## 측정 스크립트

- [monitor.sh](monitor.sh): CPU(1초 평균)와 메모리를 약 2초마다 기록한다.
- [cpu_spike.sh](cpu_spike.sh): `top`으로 CPU를 0.1초 간격으로 측정한다.

컨테이너에서 앱을 켜기 전에 다른 창에서 먼저 실행한다. 스크립트가 앱의 PID를 찾아 측정을 시작한다.

```bash
bash ~/monitor.sh     # 기록 위치: ~/agent/logs/monitor.log
bash ~/cpu_spike.sh   # 기록 위치: ~/agent/logs/cpu_spike.log
```

`monitor.sh`가 값을 뽑는 방법은 다음과 같다.

| 값 | 명령어 | 뜻 |
|---|---|---|
| 메모리 | `ps -p "$PID" -o rss=` | 앱이 실제로 쓰는 물리 메모리(KB)만 출력하고, `awk`로 1024를 나눠 MB로 바꾼다 |
| CPU | `top -b -n 2 -d 1 -p "$PID"` | 앱만 1초 간격으로 두 번 재고, `awk`로 두 번째 측정의 9번째 칸(`%CPU`)을 뽑는다 |
