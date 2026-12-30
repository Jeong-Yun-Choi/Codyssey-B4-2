#!/bin/bash
LOG="$HOME/agent/logs/cpu_spike.log"

echo "앱을 기다리는 중..."
until pgrep agent-leak-app > /dev/null; do sleep 0.5; done
sleep 1
PID=$(pgrep -n agent-leak-app)
echo "PID:$PID 0.1초 간격으로 측정 (0%보다 큰 순간만 표시)"

top -b -d 0.1 -p "$PID" |
  awk -W interactive -v p="$PID" '/^top -/ {t=$3} $1==p && $9>0 {print "[" t "] PID:" p " CPU:" $9 "%"}' |
  tee -a "$LOG"
