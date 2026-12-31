# 시스템 장애 분석 리포트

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
| [deadlock-before-thread-stack](evidence/deadlock-before-thread-stack) | 512 / 50 / true | Deadlock Before (3차, 커널 호출 스택 확인) |
| [after-normal-512-50-false](evidence/after-normal-512-50-false) | 512 / 50 / false | OOM, Deadlock After |
| [oom-before-256MB](evidence/oom-before-256MB) | 256 / 50 / true | OOM 첫 실행 (참고용) |

## 측정 스크립트

- [monitor.sh](monitor.sh): CPU(1초 평균)와 메모리를 약 2초마다 기록한다.
- [cpu_spike.sh](cpu_spike.sh): `top`으로 CPU를 0.1초 간격으로 측정한다.

### 사용 방법

1. 측정 창에서 스크립트를 먼저 실행한다. 스크립트는 앱이 켜질 때까지 기다린다.

   ```bash
   bash ~/monitor.sh     # CPU 급상승을 볼 때는 bash ~/cpu_spike.sh
   ```

2. 앱 창에서 환경변수를 설정하고 앱을 실행한다.

   ```bash
   source ~/env.sh             # 앱 실행에 필요한 환경변수를 모아 둔 파일
   export MEMORY_LIMIT=256     # 장애마다 바꿀 값
   ~/agent-leak-app-arm64
   ```

3. 앱이 끝나면 `monitor.sh`는 `종료됨`을 기록하고 스스로 끝난다. `cpu_spike.sh`는 `Ctrl+C`로 끝낸다.

### 측정 주기와 출력 형식

| 스크립트 | 측정 주기 | 저장 위치 | 출력 형식 |
|---|---|---|---|
| `monitor.sh` | 1초 동안 재고 1초 쉰다 (약 2초마다 한 줄) | `~/agent/logs/monitor.log` | `[날짜 시각] PID:번호 CPU:사용률% MEM:사용량MB` |
| `cpu_spike.sh` | 0.1초마다 재고 0%보다 큰 값만 남긴다 | `~/agent/logs/cpu_spike.log` | `[시각] PID:번호 CPU:사용률%` |

`monitor.sh` 출력 예시:

```text
[2026-12-29 16:37:30] PID:353 CPU:0.0% MEM:241.9MB
[2026-12-29 16:37:32] PID:353 CPU:0.0% MEM:266.9MB
[2026-12-29 16:37:36] PID:353 종료됨
```

`cpu_spike.sh` 출력 예시:

```text
[17:14:09] PID:1141 CPU:45.5%
[17:14:12] PID:1141 CPU:60.0%
```

### 사용한 명령어와 옵션

| 값 | 명령어 | 옵션의 뜻 | 값을 뽑는 방법 |
|---|---|---|---|
| PID | `pgrep -n agent-leak-app` | `-n`: 가장 최근에 생긴 프로세스 하나 | 출력된 번호를 그대로 쓴다 |
| 메모리 | `ps -p "$PID" -o rss=` | `-p`: 이 PID만, `-o rss=`: 실제로 쓰는 물리 메모리(KB)만 제목 없이 출력 | `awk`로 1024를 나눠 MB로 바꾼다 |
| CPU (1초 평균) | `top -b -n 2 -d 1 -p "$PID"` | `-b`: 글자로 출력, `-n 2`: 두 번 측정, `-d 1`: 1초 간격 | `awk`로 두 번째 측정의 9번째 칸(`%CPU`)을 뽑는다 |
| CPU (0.1초 간격) | `top -b -d 0.1 -p "$PID"` | `-d 0.1`: 0.1초 간격, `-n`이 없어 계속 측정 | `awk`로 `%CPU`가 0보다 큰 줄만 남긴다 |
