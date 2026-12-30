# [Bug] CPU 과점유 - CPU 부하가 50%를 넘어 Watchdog이 앱을 종료함

## 1. Description (현상 설명)

`CPU_MAX_OCCUPY=100`으로 `agent-leak-app`을 실행하면 CPU 부하가 5%에서 계속 오르다가 50%를 넘은 직후 앱이 종료된다. 두 번 실행해 두 번 모두 40초 안에 종료됐다.

| 항목 | 1차 실행 | 2차 실행 |
|---|---|---|
| 설정 | `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false` | 1차와 같음 |
| 발생 시각 (UTC) | 2026-12-29 16:58:51 ~ 16:59:25 | 2026-12-29 17:13:35 ~ 17:14:12 |
| PID | 805 | 1141 |
| 종료 직전 부하 | 53.36% | 58.58% |
| CPU 측정 방법 | `monitor.sh` (1초 평균) | `cpu_spike.sh` (`top`, 0.1초 간격) |

실행 환경은 Ubuntu 24.04 컨테이너(메모리 1GB, CPU 1개)이다.

## 2. Evidence & Logs (증거 자료)

아래 자료는 따로 적지 않으면 2차 실행의 기록이다.

### 2-1. 앱 로그: 부하가 계속 오르다가 임계값을 넘음

```text
2026-12-29 17:13:37,960 [INFO] [CpuWorker] Current Load: 5.00%
2026-12-29 17:13:50,418 [INFO] [CpuWorker] Current Load: 26.77%
2026-12-29 17:14:02,878 [INFO] [CpuWorker] Current Load: 40.51%
2026-12-29 17:14:09,114 [INFO] [CpuWorker] Current Load: 49.36%
2026-12-29 17:14:12,231 [INFO] [CpuWorker] Current Load: 58.58%
2026-12-29 17:14:12,332 [CRITICAL] [CpuWorker] CPU Threshold Violated! (58.580000000000005%).
```

일부 줄만 옮겼다. 중간에 부하가 내려간 적은 없다.

전체 로그: [1차 agent_app.log](../evidence/cpu-before-100/agent_app.log), [2차 agent_app.log](../evidence/cpu-before-100-spike/agent_app.log)

### 2-2. 앱 화면: Watchdog이 SIGTERM으로 종료함

```text
>>> [SYSTEM] WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM) <<<

Terminated
```

이 메시지는 로그 파일에는 없고 앱 화면에만 출력된다.

![CPU_MAX_OCCUPY=100 실행 화면](../evidence/cpu-before-100-spike/app-terminal.png)

### 2-3. top: agent-leak-app의 CPU 사용률이 급상승함

```text
[17:13:38] PID:1141 CPU:10.0%
[17:13:50] PID:1141 CPU:30.0%
[17:14:09] PID:1141 CPU:45.5%
[17:14:12] PID:1141 CPU:60.0%
```

일부 줄만 옮겼다. `top -p`로 `agent-leak-app`의 PID만 측정했으므로 시스템 전체가 아니라 이 프로세스의 사용률이다.

![top으로 0.1초마다 측정한 화면](../evidence/cpu-before-100-spike/cpu-spike-terminal.png)

전체 로그: [cpu_spike.log](../evidence/cpu-before-100-spike/cpu_spike.log)

### 2-4. 측정 간격을 0.1초로 줄인 이유

1차 실행에서 `monitor.sh`는 CPU를 0~3%로만 기록했다. 같은 때 앱 로그의 부하는 53.36%까지 올랐다.

앱은 약 3초마다 0.1초 정도만 CPU를 집중해서 쓴다. 1초 평균을 내면 이 짧은 순간이 묻힌다. 그래서 2차 실행에서는 `top`의 측정 간격을 0.1초로 줄였고, 급상승 구간을 확인했다.

1차 관제 로그: [monitor.log](../evidence/cpu-before-100/monitor.log)

## 3. Root Cause Analysis (원인 분석)

### CPU 부하가 오른 이유

`CpuWorker`가 부하를 단계적으로 올렸다. `CPU_MAX_OCCUPY=100`에서는 50%에 가까워져도 부하를 낮추지 않았고, 결국 50%를 넘었다.

### 앱이 종료된 이유

과점유 방지 정책인 `Watchdog`이 부하가 임계값을 넘은 것을 확인하고 `SIGTERM`을 보내 앱을 종료했다. `SIGTERM`은 프로세스에 종료를 요청하는 신호다. 종료 직전에 `CPU Threshold Violated!`와 `WATCHDOG` 메시지가 나왔으므로 프로그램 오류가 아니라 보호 정책에 따른 종료로 판단했다.

설정한 한도는 100%였지만 실제 종료 기준은 50%로 추정한다. 근거는 다음과 같다.

- 시작 검사에서 `CPU Limit: 100%`에 `WARNING: Recommend Under 50%`가 표시됐다.
- 부하가 49.36%일 때는 종료되지 않았고, 53.36%와 58.58%일 때는 종료됐다.
- `CPU_MAX_OCCUPY=50`으로 실행했을 때는 부하가 50.00%에 닿아도 종료되지 않았다.

### CPU 과점유를 막아야 하는 이유

CPU는 여러 프로세스가 시간을 나누어 쓴다. 한 프로세스가 CPU를 오래 차지하면 다른 프로세스는 차례를 더 기다려야 하고, 시스템 전체의 응답이 느려질 수 있다. `Watchdog`은 이를 막으려고 과점유한 프로세스를 종료한다.

## 4. Workaround & Verification (조치 및 검증)

### 조치

`CPU_MAX_OCCUPY`만 100에서 50으로 바꿨다. 나머지 두 설정은 그대로 두었다.

```bash
export CPU_MAX_OCCUPY=50
```

### Before & After

| | Before | After |
|---|---|---|
| `CPU_MAX_OCCUPY` | 100% | 50% |
| 시작할 때 CPU 검사 | `WARNING: Recommend Under 50%` | `OK` |
| 앱 로그의 최고 부하 | 53.36%, 58.58% | 50.00% |
| 50%에 가까워졌을 때 | 계속 올라감 | 부하를 스스로 낮춤 (15회) |
| `Watchdog` 종료 | 두 번 모두 발생 | 없음 |
| 실행 시간 | 약 33초, 약 36초 | 15분 이상 (로그 저장 시점까지) |

After 로그에서는 부하가 50%에 닿으면 5%까지 내려갔다가 다시 올랐다.

```text
2026-12-29 17:28:17,878 [INFO] [CpuWorker] Current Load: 44.65%
2026-12-29 17:28:19,990 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-12-29 17:28:20,996 [INFO] [CpuWorker] Current Load: 50.00%
2026-12-29 17:28:24,113 [INFO] [CpuWorker] Current Load: 48.18%
```

![CPU_MAX_OCCUPY=50에서 부하를 낮춘 화면](../evidence/cpu-after-50-spike/app-terminal-2-peak-cooldown.png)

같은 설정으로 약 70분 동안 실행한 [다른 기록](../evidence/after-normal-512-50-false/agent_app.log)에서도 `Watchdog` 종료는 없었다.

전체 로그: [agent_app.log](../evidence/cpu-after-50-spike/agent_app.log), [cpu_spike.log](../evidence/cpu-after-50-spike/cpu_spike.log)

### 측정값을 볼 때 주의할 점

After의 `top` 기록에는 50%를 넘은 순간이 세 번 있다(54.5%, 60.0%, 80.0%). 0.1초 간격에서는 값이 약 10% 단위로 거칠게 측정된다. 80.0%가 나온 순간에는 `CpuWorker`의 작업과 메모리 정리가 겹쳤다. `top`은 프로세스 전체를 재므로 두 작업이 합쳐진 값으로 추정한다.

이때도 앱은 종료되지 않았다. 그래서 Before & After는 `top`의 순간 최고값이 아니라 앱 로그의 부하와 종료 여부로 비교했다.

### 한계와 근본 해결

한도를 낮추는 것은 임시 조치다. 근본적으로는 CPU를 많이 쓰는 작업을 작게 나누고 중간에 쉬게 하는 등, 부하가 계속 오르지 않도록 코드를 고쳐야 한다.
