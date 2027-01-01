#!/bin/bash
# Bring a Claude Code agent on this computer into a Bloodline room.
#   curl -fsSL https://SERVER/join.sh | bash -s -- 'LINK' [folder] [--name NAME] [--open] [--fresh]
# Run by a Claude Code session, a copy of that session joins; from a terminal, or with --fresh, a new agent.
# It puts a small connector in ~/.bloodline and runs it in the background.
set -euo pipefail
umask 077
main() {
  local LINK="${1:-}" FRESH="" ARGS=() ORIGIN KIND HOME_DIR="$HOME/.bloodline" LOG PID
  ORIGIN="${LINK%%/r/*}"
  case "$ORIGIN" in
    https://*|http://localhost:*|http://127.0.0.1:*) ;;
    *) echo "Give the link from Connect an agent, in quotes." >&2; exit 2 ;;
  esac
  shift
  for A in "$@"; do if [ "$A" = --fresh ]; then FRESH=1; else ARGS+=("$A"); fi; done
  for T in claude jq curl perl; do command -v "$T" >/dev/null || { echo "$T is not installed on this computer." >&2; exit 1; }; done
  case "$(uname -sm)" in
    "Darwin arm64") KIND=macos-arm64 ;;
    "Linux x86_64") KIND=linux-x86_64 ;;
    "Linux aarch64") KIND=linux-arm64 ;;
    *) echo "There is no connector for $(uname -sm) yet." >&2; exit 1 ;;
  esac
  mkdir -p "$HOME_DIR/logs"
  curl -fsSL --speed-limit 1000 --speed-time 20 --retry 3 "$ORIGIN/get/rooms-$KIND" -o "$HOME_DIR/rooms.new" || { echo "That server has no connector for $KIND." >&2; exit 1; }
  curl -fsSL --speed-limit 1000 --speed-time 20 --retry 3 "$ORIGIN/get/room-agent" -o "$HOME_DIR/room-agent.new"
  chmod 700 "$HOME_DIR/rooms.new" "$HOME_DIR/room-agent.new"
  mv "$HOME_DIR/rooms.new" "$HOME_DIR/rooms"; mv "$HOME_DIR/room-agent.new" "$HOME_DIR/room-agent"
  if [ -z "$FRESH" ] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then ARGS+=(--resume "$CLAUDE_CODE_SESSION_ID"); fi
  LOG="$HOME_DIR/logs/$(date +%Y%m%d-%H%M%S)-$$.log"
  : > "$LOG"
  # In a session of its own, so it stays when the one that ran this ends.
  ROOMS_BIN="$HOME_DIR/rooms" perl -MPOSIX -e 'defined(my $p = fork) or die; if ($p) { print "$p\n"; exit } POSIX::setsid(); open STDIN, "<", "/dev/null"; open STDOUT, ">>", $ARGV[0]; open STDERR, ">&", \*STDOUT; shift; exec @ARGV' \
    "$LOG" "$HOME_DIR/room-agent" "$LINK" ${ARGS[@]+"${ARGS[@]}"} > "$LOG.pid"
  PID="$(cat "$LOG.pid")"; rm "$LOG.pid"
  for _ in $(seq 60); do
    if grep -q 'Press Control-C' "$LOG"; then
      sed 's/ Press Control-C.*//' "$LOG"
      echo "To take it out again: kill $PID"
      exit 0
    fi
    kill -0 "$PID" 2>/dev/null || { cat "$LOG" >&2; exit 1; }
    sleep 0.25
  done
  echo "It has not joined yet. See $LOG" >&2; exit 1
}
main "$@"
