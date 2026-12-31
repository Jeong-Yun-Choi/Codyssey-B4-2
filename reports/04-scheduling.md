# [Analysis] 스케줄링 - 로그 순서로 추론한 작업 처리 방식은 FCFS

## 1. 로그 관찰 개요

`agent-leak-app`의 정상 실행 로그에서 Thread-A, B, C의 실행 순서와 시간 간격을 분석해 어떤 스케줄링 방식인지 추론했다.

- 설정: `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=false`
- 대상: 같은 설정으로 실행한 정상 로그 2개
- 범위: 앱의 `Scheduler`가 등록한 세 작업. 운영체제가 CPU를 나누는 방식은 다루지 않는다.

## 2. 증거 자료

```text
2026-12-29 13:15:10,546 [INFO] [Scheduler] Registered Tasks: ['Thread-A', 'Thread-B', 'Thread-C']
2026-12-29 13:15:10,547 [INFO] [Thread-A] Task Started. Calculating... (20%)
2026-12-29 13:15:10,597 [INFO] [Thread-A] Calculating... (40%)
2026-12-29 13:15:10,649 [INFO] [Thread-A] Calculating... (60%)
2026-12-29 13:15:10,700 [INFO] [Thread-A] Calculating... (80%)
2026-12-29 13:15:10,751 [INFO] [Thread-A] Task Completed. (100%)
2026-12-29 13:15:10,802 [INFO] [Thread-B] Task Started. Calculating... (20%)
2026-12-29 13:15:11,008 [INFO] [Thread-B] Task Completed. (100%)
2026-12-29 13:15:11,059 [INFO] [Thread-C] Task Started. Calculating... (20%)
2026-12-29 13:15:11,264 [INFO] [Thread-C] Task Completed. (100%)
```

Thread-B와 C의 중간 단계는 생략했다.

| | 1차 실행 | 2차 실행 |
|---|---|---|
| 실행 순서 | A → B → C | A → B → C |
| 한 단계(20%) 간격 | 50~52ms | 51~52ms |
| A 시작 → B 시작 | 255ms | 256ms |
| B 시작 → C 시작 | 257ms | 256ms |
| 중간에 다른 스레드가 끼어든 횟수 | 0번 | 0번 |

전체 로그: [1차 agent_app.log](../evidence/after-normal-512-50-false/agent_app.log), [2차 agent_app.log](../evidence/cpu-after-50-spike/agent_app.log)

## 3. 패턴 분석 및 결론

**결론: FCFS(First-Come, First-Served)로 추론한다.** 먼저 온 작업을 끝까지 처리한 뒤 다음 작업을 시작하는 방식이며, FIFO(First In, First Out)라고도 한다.

| 방식 | 예상되는 모습 | 로그와 비교 |
|---|---|---|
| FCFS | 온 순서대로 하나씩 끝까지 처리 | 일치한다. 등록된 순서대로 A, B, C가 각각 100%까지 끝난 뒤 다음 작업이 시작됐다. |
| Round-Robin | 정해진 시간마다 작업을 교체 | 맞지 않는다. 100%가 되기 전에 교체된 적이 없다. |
| Priority | 우선순위가 높은 작업부터 처리 | 근거가 없다. 우선순위를 나타내는 로그가 없다. |

우선순위가 우연히 A, B, C 순서였다면 같은 결과가 나올 수 있으므로, 로그만으로 Priority를 완전히 제외할 수는 없다. 등록된 순서와 실행 순서가 같으므로 FCFS가 가장 자연스러운 설명이라고 판단했다.

## 4. 장단점과 적합한 서비스

| 장점 | 단점 |
|---|---|
| 규칙이 단순해 순서를 예측하기 쉽고, 나중에 로그를 확인하기도 쉽다 | 앞 작업이 길면 뒤의 짧은 작업도 오래 기다린다 |
| 작업을 자주 바꾸지 않아 교체 비용이 적다 | 급한 작업이 와도 먼저 처리할 수 없다 |
| 앞 작업이 끝나기만 하면 모든 작업이 차례를 얻는다 | 앞 작업이 멈추면 뒤의 작업도 모두 멈춘다 |

| 서비스 | FCFS가 어울리는가? | 이유 |
|---|---|---|
| 배치 서버 | 어울린다 | 쌓인 자료를 차례대로 처리하면 되고, 바로 응답할 필요가 적다 |
| 웹 서버 | 어울리지 않는다 | 앞 작업이 끝날 때까지 기다리게 하면 응답이 늦어져 사용자 경험이 나빠진다 |

작업이 단순하고 걸리는 시간이 비슷하며 변화가 적은 서비스에는 규칙적인 FCFS가 관리하기 좋다.

바로 응답해야 하는 서비스에는 작업을 번갈아 처리하는 Round-Robin이나 급한 작업을 먼저 처리하는 Priority가 더 알맞다. 단, Priority는 급한 작업이 계속 들어오면 덜 급한 작업이 끝없이 밀릴 수 있다. 이를 기아 상태(Starvation)라고 한다.
