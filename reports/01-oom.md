# [Bug] OOM - 메모리가 한도(256MB)를 넘어 MemoryGuard가 앱을 종료함

## 1. Description (현상 설명)

`MEMORY_LIMIT=256`으로 `agent-leak-app`을 실행하면 메모리 사용량이 계속 늘어나다가 약 32초 만에 앱이 종료된다.

| 항목 | 값 |
|---|---|
| 실행 환경 | Ubuntu 24.04 컨테이너 (메모리 1GB, CPU 1개) |
| 설정 | `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false` |
| 발생 시각 | 2026-12-29 16:37:01 ~ 16:37:34 (UTC) |
| PID | 353 |

## 2. Evidence & Logs (증거 자료)

### 2-1. monitor.sh: 메모리가 계속 증가함

다른 창에서 `bash ~/monitor.sh`를 먼저 실행한 뒤 앱을 켰다. [monitor.sh](../monitor.sh)는 약 2초마다 아래 명령어로 메모리를 재고 `[날짜 시각] PID CPU MEM` 형식으로 기록한다.

```bash
ps -p "$PID" -o rss= | awk '{printf "%.1f", $1/1024}'
```

`-p`는 앱의 PID만 고르고, `-o rss=`는 실제로 쓰는 물리 메모리(KB)만 출력한다. `awk`는 이 값을 1024로 나눠 MB로 바꾼다.

```text
[2026-12-29 16:37:04] PID:353 CPU:2.0% MEM:41.9MB
[2026-12-29 16:37:10] PID:353 CPU:2.0% MEM:91.9MB
[2026-12-29 16:37:17] PID:353 CPU:0.0% MEM:141.9MB
[2026-12-29 16:37:23] PID:353 CPU:0.0% MEM:191.9MB
[2026-12-29 16:37:28] PID:353 CPU:1.0% MEM:241.9MB
[2026-12-29 16:37:32] PID:353 CPU:0.0% MEM:266.9MB
[2026-12-29 16:37:36] PID:353 종료됨
```

일부 줄만 옮겼다. 41.9MB에서 266.9MB까지 늘었고, 줄어든 구간은 없다.

전체 로그: [monitor.log](../evidence/oom-before-256MB-thread-false/monitor.log)

### 2-2. 앱 로그: 한도를 넘자 스스로 종료함

```text
2026-12-29 16:37:28,035 [INFO] [MemoryWorker] Current Heap: 225MB
2026-12-29 16:37:31,062 [INFO] [MemoryWorker] Current Heap: 250MB
2026-12-29 16:37:34,090 [INFO] [MemoryWorker] Current Heap: 275MB
2026-12-29 16:37:34,091 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-12-29 16:37:34,091 [CRITICAL] [MemoryGuard] Self-terminating process 353 to prevent system instability.
```

전체 로그: [agent_app.log](../evidence/oom-before-256MB-thread-false/agent_app.log)

### 2-3. 앱 화면: SELF-TERMINATED

![MEMORY_LIMIT=256 실행 화면](../evidence/oom-before-256MB-thread-false/app-terminal.png)

## 3. Root Cause Analysis (원인 분석)

### 메모리가 늘어난 이유

`MemoryWorker`가 약 3초마다 25MB씩 메모리를 새로 쓰고 돌려주지 않았다. 메모리 정리도 실행되지 않아 사용량이 계속 쌓였고, 275MB가 되어 상한선 256MB를 넘었다.

이렇게 쓴 메모리를 돌려주지 않아 사용량이 계속 늘어나는 현상을 메모리 누수(Memory Leak)라고 한다. 로그의 `Heap`은 프로그램이 실행 중에 필요한 만큼 빌려 쓰는 메모리 영역이다. 프로그램이 돌려주지 않으면 프로세스가 끝날 때까지 계속 차지한다.

### 앱이 종료된 이유

메모리 보호 정책인 `MemoryGuard`가 상한선 256MB를 넘은 것을 확인하고 앱을 스스로 종료시켰다. 로그에 적힌 종료 이유는 시스템이 불안정해지는 것을 막기 위해서(`to prevent system instability`)이다.

프로그램 오류나 리눅스 커널의 강제 종료(OOM Killer)가 아니라 앱의 보호 정책으로 판단한 근거는 다음과 같다.

- 종료 직전 로그를 `MemoryGuard`가 남겼고, `Self-terminating`이라고 적혀 있다.
- 종료 직전 메모리는 약 267~275MB로, 컨테이너 한도 1GB에 크게 못 미쳤다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

`MEMORY_LIMIT`만 256에서 512로 바꿨다. 나머지 두 설정은 그대로 두었다.

```bash
export MEMORY_LIMIT=512
```

### Before & After

| | Before | After |
|---|---|---|
| `MEMORY_LIMIT` | 256MB | 512MB |
| 시작할 때 메모리 검사 | `WARNING: Recommend Over 256MB` | `OK` |
| 한도를 넘은 값 | 275MB | 525MB |
| 한도를 넘은 뒤 | `MemoryGuard`가 앱을 종료 | 메모리를 정리하고 계속 실행 (63회) |
| 실행 시간 | 약 32초 | 약 70분 (직접 종료) |

Before와 After는 실행 순서가 아니라 설정값을 기준으로 구분했다. 각 실행은 앱을 새로 시작해 측정했다.

After 로그에서는 메모리를 정리한 뒤 사용량이 517.2MB에서 17.1MB로 줄었다.

```text
2026-12-29 13:16:11,979 [INFO] [MemoryWorker] Current Heap: 525MB
2026-12-29 13:16:11,980 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-12-29 13:16:12,020 [INFO] [System] Memory Cache Flushed. Process Stabilized.

[2026-12-29 13:16:10] PID:12388 CPU:2.0% MEM:517.2MB
[2026-12-29 13:16:13] PID:12388 CPU:0.0% MEM:17.1MB
```

![MEMORY_LIMIT=512에서 메모리를 정리한 화면](../evidence/after-normal-512-50-false/app-terminal-2-first-cleanup.png)

전체 로그: [agent_app.log](../evidence/after-normal-512-50-false/agent_app.log), [monitor.log](../evidence/after-normal-512-50-false/monitor.log)

### 한계와 근본 해결

512MB에서는 한도를 넘어도 종료되지 않고 메모리를 정리했다. 시작 검사 결과가 `WARNING`에서 `OK`로 바뀐 것으로 보아, 설정에 따라 앱의 동작이 달라지는 것으로 추정한다. 앱 코드를 확인한 것은 아니다.

한도를 올리는 것은 임시 조치다. 근본적으로는 사용이 끝난 메모리를 돌려주도록 코드를 고쳐야 한다.
