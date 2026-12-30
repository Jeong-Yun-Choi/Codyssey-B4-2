#!/bin/bash
LOG="$HOME/agent/logs/monitor.log"

echo "앱을 기다리는 중..."
until pgrep agent-leak-app > /dev/null; do sleep 0.5; done
sleep 1
PID=$(pgrep -n agent-leak-app)

while kill -0 "$PID" 2>/dev/null; do
  CPU=$(top -b -n 2 -d 1 -p "$PID" | awk -v p="$PID" '$1==p {c=$9} END {print c}')
  MEM=$(ps -p "$PID" -o rss= | awk '{printf "%.1f", $1/1024}')
  [ -n "$MEM" ] && echo "[$(date '+%F %T')] PID:$PID CPU:${CPU}% MEM:${MEM}MB" | tee -a "$LOG"
  sleep 1
done

echo "[$(date '+%F %T')] PID:$PID 종료됨" | tee -a "$LOG"
