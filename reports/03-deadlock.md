# [Bug] Deadlock - 두 스레드가 서로의 자원을 기다리며 앱이 멈춤

## 1. Description (현상 설명)

`MULTI_THREAD_ENABLE=true`로 `agent-leak-app`을 실행하면 약 9초 뒤 두 Worker 스레드가 `BLOCKED` 상태가 된다. 프로세스는 종료되지 않고 PID도 남아 있지만, CPU를 거의 쓰지 않고 로그도 더 나오지 않는다.

| 항목 | 값 |
|---|---|
| 실행 환경 | Ubuntu 24.04 컨테이너 (메모리 1GB, CPU 1개) |
| 설정 | `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true` |
| 실행 시작 | 2026-12-29 08:01:34 (UTC) |
| 멈춘 시각 | 2026-12-29 08:01:44 (UTC) |
| 끝난 방법 | 08:36:30에 사용자가 `Ctrl+C`로 종료 |
| PID | 1385 (부모 프로세스 1384) |

## 2. Evidence & Logs (증거 자료)

### 2-1. ps: 프로세스가 살아 있음

멈춘 지 약 23분 뒤인 08:24:42에 확인했다.

```text
agent       1384     844  0 08:01 pts/1    00:00:00 /home/agent/agent-leak-app-arm64
agent       1385    1384  0 08:01 pts/1    00:00:00 /home/agent/agent-leak-app-arm64
```

### 2-2. top -H: 모든 스레드의 CPU 사용률이 0.0%임

`-H`는 스레드를 한 줄씩 나누어 보여 주는 옵션이다. 1초 간격으로 두 번 측정했고 결과가 같았다.

```text
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
   1385 agent     30  10  170252   8580     12 S   0.0   0.2   0:00.03 agent-leak-+
   1419 agent     30  10  170252   8580     12 S   0.0   0.2   0:00.00 agent-leak-+
   1420 agent     30  10  170252   8580     12 S   0.0   0.2   0:00.00 agent-leak-+
```

![ps와 top -H 실행 화면](../evidence/deadlock-before-thread-true/ps-top-terminal.png)

### 2-3. monitor.sh: CPU와 메모리가 오르지 않음

- CPU: 976번 측정 중 975번이 0.0%였다. 나머지 한 번(4.0%)은 `Ctrl+C`를 누른 08:36:30의 값이다.
- 메모리: 처음 17.0MB 이하였고, 이후 8.4~12.1MB에 머물렀다. 계속 증가하는 모습은 없었다.

전체 로그: [monitor.log](../evidence/deadlock-before-thread-true/monitor.log)

### 2-4. 앱 로그: BLOCKED 이후 기록이 멈춤

```text
2026-12-29 08:01:42,011 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-12-29 08:01:42,012 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-12-29 08:01:44,024 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
2026-12-29 08:01:44,025 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
2026-12-29 08:36:30,019 [INFO] User interrupted process. Shutting down gracefully...
```

핵심 줄만 옮겼다. 마지막 줄은 사용자가 `Ctrl+C`를 눌러 생긴 기록이다. 그 전까지 약 35분 동안 새 로그가 없었다.

![Deadlock 발생 시 앱 화면](../evidence/deadlock-before-thread-true/app-terminal.png)

전체 로그: [agent_app.log](../evidence/deadlock-before-thread-true/agent_app.log)

### 2-5. ps -L: 모든 스레드가 futex_wait에서 기다림

스레드가 무엇을 기다리는지 확인하려고 같은 설정으로 한 번 더 실행했다. 이번에도 약 9초 뒤 두 Worker 스레드가 `BLOCKED` 상태가 됐다. 아래는 그 뒤 약 2분이 지난 2026-12-31 05:51:02(UTC)의 결과다.

```text
    PID     TID STAT WCHAN                 %CPU
   1288    1288 SNl+ futex_wait             0.0
   1288    1289 SNl+ futex_wait             0.0
   1288    1290 SNl+ futex_wait             0.0
```

`WCHAN`은 잠든 스레드가 리눅스 커널의 어디에서 기다리는지 보여 준다. `futex_wait`은 잠금 등이 풀리기를 기다리는 상태다. 정상인 앱에서도 잠시 나타날 수 있고 어떤 자원을 기다리는지는 알려 주지 않으므로, 앱 로그의 `BLOCKED` 기록을 보강하는 증거로 사용했다.

![ps -L로 스레드의 대기 상태를 확인한 화면](../evidence/deadlock-before-thread-wait/ps-wchan-terminal.png)

전체 로그: [agent_app.log](../evidence/deadlock-before-thread-wait/agent_app.log), [앱 화면](../evidence/deadlock-before-thread-wait/app-terminal.png)

### 2-6. 커널 호출 스택: 모든 스레드가 futex 대기에서 멈춤

같은 설정으로 다시 실행해 교착상태를 만들고, 두 Worker 스레드가 `BLOCKED`가 된 뒤 약 1분 30초가 지난 2026-12-31 06:57:12(UTC)에 스레드별 커널 호출 스택을 확인했다. 앱의 PID는 1304다. 이 정보는 높은 권한이 필요해 `--privileged`로 읽기만 했다.

```bash
docker exec --privileged b4-2 bash -c 'date; for t in /proc/$(pgrep -n agent-leak-app)/task/*; do echo "== $t"; cat $t/stack; done'
```

```text
== /proc/1304/task/1305
[<0>] futex_wait+0x1a8/0x380
[<0>] __arm64_sys_futex+0x1a8/0x318
[<0>] do_el0_svc+0x80/0x138
[<0>] el0_svc+0x28/0x78
[<0>] el0t_64_sync_handler+0x40/0x100
[<0>] el0t_64_sync+0x154/0x158
```

스레드 1304, 1305, 1306의 스택이 모두 같아 하나만 옮겼다. 아래에서 위로 읽으면 스레드가 커널에 `futex` 시스템 호출을 요청했고(`__arm64_sys_futex`), 잠금 등이 풀리기를 기다리며 멈춘 것(`futex_wait`)을 알 수 있다.

커널 스택은 어떤 자원을 누가 가졌는지는 보여 주지 않는다. 앱 내부의 함수 스택은 리버스 엔지니어링 금지 조건을 고려해 수집하지 않았다. 그래서 순환 관계는 같은 실행의 앱 로그로 확인했다.

```text
2026-12-31 06:55:40,399 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-12-31 06:55:40,399 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-12-31 06:55:42,413 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
2026-12-31 06:55:42,414 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
```

![스레드별 커널 호출 스택을 확인한 화면](../evidence/deadlock-before-thread-stack/kernel-stack-terminal.png)

전체 로그: [agent_app.log](../evidence/deadlock-before-thread-stack/agent_app.log), [앱 화면](../evidence/deadlock-before-thread-stack/app-terminal.png)

## 3. Root Cause Analysis (원인 분석)

### 살아 있지만 멈춘 상태로 판단한 이유

앱의 PID가 남아 있어 프로세스는 살아 있었다. 하지만 모든 스레드의 CPU 사용률이 0.0%였고, `BLOCKED` 로그 이후 약 35분 동안 새 로그가 없었다. CPU 0%만 보면 쉬는 중일 수도 있으므로 세 가지 증거를 함께 보고 판단했다.

### 앱이 멈춘 이유

두 스레드가 서로에게 필요한 자원을 하나씩 잡은 채 상대의 자원을 기다렸다.

| 스레드 | 가진 자원 (`LOCK ACQUIRED`) | 기다리는 자원 (`WAITING`) |
|---|---|---|
| Worker-Thread-1 | `Shared_Memory_A` | `Socket_Pool_B` |
| Worker-Thread-2 | `Socket_Pool_B` | `Shared_Memory_A` |

이 관계는 [첫 번째 실행의 앱 로그](../evidence/deadlock-before-thread-true/agent_app.log)에서 다음 순서로 추적했다.

| 단계 | 찾은 단어 | Worker-Thread-1 | Worker-Thread-2 |
|---|---|---|---|
| 1. 가진 자원 | `LOCK ACQUIRED` | 7번째 줄: `Shared_Memory_A` | 9번째 줄: `Socket_Pool_B` |
| 2. 필요한 자원 | `Need resource` | 12번째 줄: `Socket_Pool_B` | 13번째 줄: `Shared_Memory_A` |
| 3. 대기 상태 | `WAITING`, `BLOCKED` | 14번째 줄: `Socket_Pool_B` | 15번째 줄: `Shared_Memory_A` |

기다리는 자원을 누가 가졌는지 이으면 처음으로 돌아와 고리가 된다.

```text
Worker-Thread-1 → Socket_Pool_B를 기다림 → Worker-Thread-2가 가지고 있음
Worker-Thread-2 → Shared_Memory_A를 기다림 → Worker-Thread-1이 가지고 있음 → 처음으로 돌아감
```

1번은 2번이 `Socket_Pool_B`를 놓아야 일을 끝낼 수 있고, 2번은 1번이 `Shared_Memory_A`를 놓아야 일을 끝낼 수 있다. 어느 쪽도 먼저 놓지 않아 둘 다 영원히 기다리게 된다. 이것이 교착상태(Deadlock)다.

### 교착상태의 4대 조건

교착상태는 아래 네 조건이 모두 성립할 때 생긴다.

| 조건 | 뜻 | 이번 로그에서 본 근거 |
|---|---|---|
| 상호 배제 | 자원을 한 번에 한 스레드만 쓴다 | 한 스레드가 잠근 자원을 다른 스레드가 기다렸다 |
| 점유 대기 | 자원을 잡은 채 다른 자원을 기다린다 | `LOCK ACQUIRED (Holding...)` 뒤에 `WAITING`이 나왔다 |
| 비선점 | 남이 가진 자원을 빼앗을 수 없다 | 약 35분 동안 자원이 넘어간 기록이 없다 |
| 순환 대기 | 서로가 서로를 기다려 고리가 생긴다 | 1번은 2번의 자원을, 2번은 1번의 자원을 기다렸다 |

### 보호 정책이 앱을 종료하지 않은 이유

| 보호 정책 | 작동 조건 | 교착상태일 때의 값 |
|---|---|---|
| `MemoryGuard` | 메모리가 상한선(512MB)을 넘을 때 | 8.4~17.0MB |
| `Watchdog` | CPU 부하가 50%를 넘을 때 (추정) | 거의 0.0% |

두 정책은 자원을 너무 많이 쓰는 상황을 감시한다. 교착상태에서는 자원을 거의 쓰지 않으므로 두 정책이 작동하지 않았고, 앱은 멈춘 채 계속 남아 있었다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

`MULTI_THREAD_ENABLE`만 `true`에서 `false`로 바꿨다. 나머지 두 설정은 그대로 두었다.

```bash
export MULTI_THREAD_ENABLE=false
```

### Before & After

| | Before | After |
|---|---|---|
| `MULTI_THREAD_ENABLE` | `true` | `false` |
| 작업 방식 | Worker 스레드 2개가 동시에 자원을 잠금 | Thread-A, B, C가 차례대로 실행 |
| 작업 결과 | 두 스레드 모두 `BLOCKED` | 세 작업 모두 100% 완료 |
| 앱 로그 | 약 9초 뒤 멈춤 | 종료할 때까지 계속 기록됨 |
| 실행 시간 | 약 35분 동안 멈춰 있어 직접 종료 | 약 70분 동안 정상 실행 후 직접 종료 |

```text
2026-12-29 13:15:10,543 [INFO] >>> Scenario Selected: [Healthy System Monitoring]
2026-12-29 13:15:10,751 [INFO] [Thread-A] Task Completed. (100%)
2026-12-29 13:15:11,008 [INFO] [Thread-B] Task Completed. (100%)
2026-12-29 13:15:11,264 [INFO] [Thread-C] Task Completed. (100%)
2026-12-29 13:15:11,323 [INFO] [Scheduler] All tasks completed.
```

![MULTI_THREAD_ENABLE=false 실행 화면](../evidence/after-normal-512-50-false/app-terminal-1-start.png)

전체 로그: [agent_app.log](../evidence/after-normal-512-50-false/agent_app.log), [monitor.log](../evidence/after-normal-512-50-false/monitor.log)

### 한계와 근본 해결

After 로그에는 두 Worker 스레드와 자원을 잠그는 기록이 없다. 즉 자원을 더 잘 나누어 쓰게 된 것이 아니라, 교착상태를 일으키는 작업이 실행되지 않은 것이다. 따라서 이 설정은 임시 조치다.

근본적으로는 모든 스레드가 같은 순서(`Shared_Memory_A` 다음 `Socket_Pool_B`)로 자원을 잠그도록 코드를 고쳐야 한다. 순서가 같으면 서로를 기다리는 고리가 생기지 않는다. 자원을 기다리는 시간에 제한을 두는 방법도 있다.
