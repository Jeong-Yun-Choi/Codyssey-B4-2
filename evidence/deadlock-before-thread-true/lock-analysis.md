# 락 대기 관계 (직접 분석한 내용, 2026-12-29)

| 스레드 | 가진 것 (LOCK ACQUIRED, 08:01:42) | 기다리는 것 (WAITING, 08:01:44) |
|---|---|---|
| Worker-Thread-1 | Shared_Memory_A | Socket_Pool_B |
| Worker-Thread-2 | Socket_Pool_B | Shared_Memory_A |

스레드 1과 스레드 2는 서로 필요로 하는 자원을 점유하고 있어서, 영원히 서로의 작업이 끝나지 않고 교착상태에 빠진다.

근거: agent_app.log, app-terminal.png
