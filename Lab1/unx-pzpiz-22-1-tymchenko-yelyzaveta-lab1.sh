#!/usr/bin/env bash

SCRIPT_TAG="unx-pzpiz-22-1-tymchenko-yelyzaveta-lab1"
LOG_DIR="$HOME/log"
LOG_FILE="$LOG_DIR/$SCRIPT_TAG.sh"

is_uk() {
  case "${LANG:-}" in uk*|UK*) return 0 ;; esac
  case "${LC_MESSAGES:-}" in uk*|UK*) return 0 ;; esac
  return 1
}

msg() {
  if is_uk; then echo "$1"; else echo "$2"; fi
}

err() {
  if is_uk; then echo "$1" >&2; else echo "$2" >&2; fi
}

print_help() {
  if is_uk; then
    cat <<'EOF'
Використання: unx-pzpiz-22-1-tymchenko-yelyzaveta-lab1.sh [-h|--help]

Команди:
  help     — ця довідка
  usr1     — надіслати SIGUSR1 дочірньому (очікує підтвердження SIGUSR2)
  usr2     — надіслати SIGUSR2 дочірньому
  hup      — надіслати SIGHUP дочірньому
  term     — завершити дочірній процес (SIGTERM)
  status   — перевірити стан дочірнього процесу
  quit     — вийти; дочірній процес продовжить роботу
EOF
  else
    cat <<'EOF'
Usage: unx-pzpiz-22-1-tymchenko-yelyzaveta-lab1.sh [-h|--help]

Commands:
  help     — show this help
  usr1     — send SIGUSR1 to child (expects SIGUSR2 ack)
  usr2     — send SIGUSR2 to child
  hup      — send SIGHUP to child
  term     — terminate child with SIGTERM
  status   — check child process status
  quit     — exit parent; child keeps running
EOF
  fi
}

parse_args() {
  case "${1:-}" in
    "") return 0 ;;
    -h|--help) print_help; exit 0 ;;
    *)
      err "Помилка: невідомий параметр «$1». Спробуйте -h." \
          "Error: unknown argument '$1'. Try -h."
      exit 2
      ;;
  esac
}

log_local() {
  local signum="$1" signame="$2" desc="$3" pid="${4:-$$}"
  mkdir -p "$LOG_DIR"
  printf '%s; %s; %s; %s; %s; %s\n' \
    "$(LC_ALL=C date -R)" "$(date +%s)" "$pid" "$signum" "$signame" "$desc" \
    >> "$LOG_FILE"
}

log_syslog() {
  logger -t "$SCRIPT_TAG" -- "$1" 2>/dev/null || true
}

child_main() {
  local parent_pid="$1"
  local my_pid=$$

  mkdir -p "$LOG_DIR"

  trap 'on_child_usr1' USR1
  trap 'on_child_usr2' USR2
  trap 'on_child_hup'  HUP
  trap 'on_child_term' TERM

  on_child_usr1() {
    kill -USR2 "$parent_pid" 2>/dev/null || true
    log_local 10 SIGUSR1 "Child received SIGUSR1, sent ack to parent" "$my_pid"
    log_syslog "child $my_pid: received SIGUSR1, sent SIGUSR2 ack"
  }

  on_child_usr2() {
    log_local 12 SIGUSR2 "Child received SIGUSR2" "$my_pid"
    log_syslog "child $my_pid: received SIGUSR2"
  }

  on_child_hup() {
    log_local 1 SIGHUP "Child received SIGHUP" "$my_pid"
    log_syslog "child $my_pid: received SIGHUP"
  }

  on_child_term() {
    log_local 15 SIGTERM "Child terminating on SIGTERM" "$my_pid"
    log_syslog "child $my_pid: exiting on SIGTERM"
    exit 0
  }

  log_local 0 START "Child started, parent PID=$parent_pid" "$my_pid"
  log_syslog "child $my_pid: started, parent=$parent_pid"

  while true; do
    sleep 30 &
    wait $! 2>/dev/null || true
  done
}

ack_received=0

on_parent_usr2() {
  ack_received=1
}

parent_main() {
  local my_pid=$$
  mkdir -p "$LOG_DIR"

  log_local 0 START "Parent started" "$my_pid"
  log_syslog "parent $my_pid: started"

  bash "$0" --child "$my_pid" &
  local child_pid=$!

  disown "$child_pid" 2>/dev/null || true

  sleep 0.5 2>/dev/null || sleep 1

  log_local 0 CHILD "Spawned child PID=$child_pid" "$my_pid"
  log_syslog "parent $my_pid: spawned child $child_pid"

  trap 'on_parent_usr2' USR2

  msg "Дочірній процес PID=$child_pid. Введіть help для команд." \
      "Child PID=$child_pid. Type help for commands."

  while read -r -p 'lab1> ' cmd; do
    cmd="${cmd// /}"

    case "$cmd" in
      ''|'#'*) continue ;;

      help|'?')
        print_help
        ;;

      usr1)
        if ! kill -0 "$child_pid" 2>/dev/null; then
          err "Дочірній процес не існує." "Child process does not exist."
          log_syslog "parent $my_pid: EMERGENCY child $child_pid not found (usr1)"
          continue
        fi
        ack_received=0
        log_local 10 SIGUSR1 "Parent sends SIGUSR1 to child $child_pid" "$my_pid"
        kill -USR1 "$child_pid"
        log_syslog "parent $my_pid: sent SIGUSR1 to $child_pid"

        local i=0
        while [ "$ack_received" -eq 0 ] && [ "$i" -lt 30 ]; do
          sleep 0.1
          i=$((i + 1))
        done

        if [ "$ack_received" -eq 1 ]; then
          msg "Отримано підтвердження (SIGUSR2) від дочірнього." \
              "Acknowledgement (SIGUSR2) received from child."
          log_local 12 SIGUSR2 "Parent received ack from child" "$my_pid"
        else
          msg "Підтвердження не отримано за 3 с." \
              "No ack received within 3s."
          log_syslog "parent $my_pid: WARNING no SIGUSR2 ack from child $child_pid within 3s"
        fi
        ;;

      usr2)
        if ! kill -0 "$child_pid" 2>/dev/null; then
          err "Дочірній процес не існує." "Child process does not exist."
          log_syslog "parent $my_pid: EMERGENCY child $child_pid not found (usr2)"
          continue
        fi
        log_local 12 SIGUSR2 "Parent sends SIGUSR2 to child $child_pid" "$my_pid"
        kill -USR2 "$child_pid"
        log_syslog "parent $my_pid: sent SIGUSR2 to $child_pid"
        ;;

      hup)
        if ! kill -0 "$child_pid" 2>/dev/null; then
          err "Дочірній процес не існує." "Child process does not exist."
          log_syslog "parent $my_pid: EMERGENCY child $child_pid not found (hup)"
          continue
        fi
        log_local 1 SIGHUP "Parent sends SIGHUP to child $child_pid" "$my_pid"
        kill -HUP "$child_pid"
        log_syslog "parent $my_pid: sent SIGHUP to $child_pid"
        ;;

      term)
        if ! kill -0 "$child_pid" 2>/dev/null; then
          err "Дочірній процес не існує." "Child process does not exist."
          log_syslog "parent $my_pid: EMERGENCY child $child_pid not found (term)"
          continue
        fi
        log_local 15 SIGTERM "Parent sends SIGTERM to child $child_pid" "$my_pid"
        log_syslog "parent $my_pid: sending SIGTERM to $child_pid"
        kill -TERM "$child_pid"

        sleep 2
        if kill -0 "$child_pid" 2>/dev/null; then
          err "Дочірній процес $child_pid не завершився після SIGTERM (ще працює)." \
              "Child process $child_pid did not terminate after SIGTERM (still running)."
          log_syslog "parent $my_pid: EMERGENCY child $child_pid still running after SIGTERM"
        else
          wait "$child_pid" 2>/dev/null || true
          msg "Дочірній процес завершено." "Child process terminated."
          log_local 15 SIGTERM "Child $child_pid exited" "$my_pid"
          log_syslog "parent $my_pid: child $child_pid terminated"
        fi
        ;;

      status)
        if kill -0 "$child_pid" 2>/dev/null; then
          msg "Дочірній процес $child_pid працює." \
              "Child process $child_pid is alive."
        else
          msg "Дочірній процес $child_pid не існує." \
              "Child process $child_pid is not running."
        fi
        ;;

      quit|exit-parent)
        if kill -0 "$child_pid" 2>/dev/null; then
          log_local 0 EXIT "Parent exiting, child $child_pid continues" "$my_pid"
          log_syslog "parent $my_pid: exiting, child $child_pid continues"
          msg "Вихід. Дочірній процес $child_pid залишається у фоні." \
              "Exiting. Child process $child_pid continues in background."
        else
          log_local 0 EXIT "Parent exiting, child $child_pid already terminated" "$my_pid"
          log_syslog "parent $my_pid: exiting, child $child_pid already terminated"
          msg "Вихід. Дочірній процес $child_pid вже завершений." \
              "Exiting. Child process $child_pid has already terminated."
        fi
        exit 0
        ;;

      *)
        err "Невідома команда: $cmd. Спробуйте help." \
            "Unknown command: $cmd. Try help."
        ;;
    esac
  done

  log_local 0 EXIT "Parent: stdin closed" "$my_pid"
  log_syslog "parent $my_pid: stdin closed, exiting"
}

if [ "${1:-}" = "--child" ]; then
  child_main "$2"
  exit 0
fi

parse_args "$@"
parent_main
