#!/usr/bin/env bash
set -euo pipefail

is_uk() {
  case "${LANG:-}" in uk*|UK*) return 0 ;; esac
  case "${LC_MESSAGES:-}" in uk*|UK*) return 0 ;; esac
  return 1
}

msg() {
  if is_uk; then echo "$1"; else echo "$2"; fi
}

err() {
  local ts text
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  if is_uk; then text="$1"; else text="$2"; fi
  echo "[$ts] $text" >&2
  echo "[$ts] $text" >> "$LOG_FILE" 2>/dev/null || true
}

LOCK_FILE="/tmp/unx-lab2.lock"
readonly LOG_FILE="$HOME/log/unx-lab2-errors.log"
mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true

acquire_lock() {
  exec 9>"$LOCK_FILE"
  if ! flock -n 9; then
    err "Скрипт вже запущено (lock-файл: $LOCK_FILE)." \
        "Script is already running (lock file: $LOCK_FILE)."
    exit 1
  fi
}

check_utils() {
  local required="ip ps who hostname uname stat date uptime flock"
  local u path
  for u in $required; do
    path="$(command -v "$u" 2>/dev/null)" || true
    if [ -z "$path" ]; then
      err "Утиліта «$u» не знайдена в PATH." \
          "Utility '$u' not found in PATH."
      exit 1
    fi
    if [ ! -x "$path" ]; then
      err "Немає прав на виконання «$path»." \
          "No execute permission on '$path'."
      exit 1
    fi
  done
}


print_help() {
  if is_uk; then
    cat <<'EOF'
Використання: unx-pzpiz-22-1-tymchenko-yelyzaveta-lab2.sh [-h|--help] [-n num] [file]

Параметри:
  -h, --help   — ця довідка
  -n num       — максимальна кількість архівних файлів
  file         — файл для запису результату (за замовчуванням: ~/log/task2.out)
EOF
  else
    cat <<'EOF'
Usage: unx-pzpiz-22-1-tymchenko-yelyzaveta-lab2.sh [-h|--help] [-n num] [file]

Options:
  -h, --help   — show this help
  -n num       — maximum number of archive files
  file         — output file (default: ~/log/task2.out)
EOF
  fi
}

MAX_ARCHIVES=""
OUT_FILE=""

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help)
        print_help
        exit 0
        ;;
      -n)
        if [ -z "${2:-}" ]; then
          err "Помилка: -n потребує числовий аргумент." \
              "Error: -n requires a numeric argument."
          exit 2
        fi
        if ! echo "$2" | grep -qE '^[0-9]+$'; then
          err "Помилка: -n потребує числовий аргумент, отримано «$2»." \
              "Error: -n requires a numeric argument, got '$2'."
          exit 2
        fi
        MAX_ARCHIVES="$2"
        shift 2
        ;;
      -*)
        err "Помилка: невідомий параметр «$1». Спробуйте -h." \
            "Error: unknown option '$1'. Try -h."
        exit 2
        ;;
      *)
        if [ -n "$OUT_FILE" ]; then
          err "Помилка: зайвий аргумент «$1»." \
              "Error: extra argument '$1'."
          exit 2
        fi
        OUT_FILE="$1"
        shift
        ;;
    esac
  done

  if [ -z "$OUT_FILE" ]; then
    OUT_FILE="$HOME/log/task2.out"
  fi
}

WRITE_PATH=""

prepare_output() {
  local dir
  dir="$(dirname "$OUT_FILE")"

  if ! mkdir -p "$dir" 2>/dev/null; then
    err "Помилка: не вдалося створити каталог «$dir»." \
        "Error: could not create directory '$dir'."
    exit 1
  fi

  if [ ! -w "$dir" ]; then
    err "Помилка: каталог «$dir» не доступний для запису." \
        "Error: directory '$dir' is not writable."
    exit 1
  fi

  local today
  today="$(date +%Y%m%d)"

  local max_num=-1
  local pattern="${OUT_FILE}-${today}-"
  local f num

  for f in "${pattern}"*; do
    [ -f "$f" ] || continue
    num="${f##*-}"
    if echo "$num" | grep -qE '^[0-9]+$' && [ "$num" -gt "$max_num" ]; then
      max_num="$num"
    fi
  done

  if [ ! -f "$OUT_FILE" ] && [ "$max_num" -eq -1 ]; then
    WRITE_PATH="$OUT_FILE"
  elif [ -f "$OUT_FILE" ] && [ "$max_num" -eq -1 ]; then
    mv "$OUT_FILE" "$(printf '%s-%s-%04d' "$OUT_FILE" "$today" 0)"
    WRITE_PATH="$(printf '%s-%s-%04d' "$OUT_FILE" "$today" 1)"
  else
    if [ -f "$OUT_FILE" ]; then
      mv "$OUT_FILE" "$(printf '%s-%s-%04d' "$OUT_FILE" "$today" $((max_num + 1)))"
      WRITE_PATH="$(printf '%s-%s-%04d' "$OUT_FILE" "$today" $((max_num + 2)))"
    else
      WRITE_PATH="$(printf '%s-%s-%04d' "$OUT_FILE" "$today" $((max_num + 1)))"
    fi
  fi

}

cleanup_archives() {
  local dir base archives
  dir="$(dirname "$OUT_FILE")"
  base="$(basename "$OUT_FILE")"

  archives=()
  while IFS= read -r f; do
    archives+=("$f")
  done < <(ls -1 "$dir"/"${base}"-*-* 2>/dev/null | sort || true)

  local count=${#archives[@]}
  local to_delete=$((count - MAX_ARCHIVES))

  if [ "$to_delete" -gt 0 ]; then
    local i=0
    while [ "$i" -lt "$to_delete" ]; do
      rm -f "${archives[$i]}"
      i=$((i + 1))
    done
  fi
}

get_cpu() {
  local cpu
  cpu="$(grep "model name" /proc/cpuinfo | head -1 | cut -d: -f2 | sed 's/^ *//')" || true
  if [ -z "$cpu" ]; then
    cpu="Unknown"
  fi
  echo "\"$cpu\""
}

get_ram() {
  local kb mb
  kb="$(grep MemTotal /proc/meminfo | awk '{print $2}')" || true
  if [ -z "$kb" ]; then
    echo "Unknown"
    return
  fi
  mb=$((kb / 1024))
  echo "$mb MB"
}

dmi_value() {
  local key="$1"
  local val=""

  if command -v dmidecode >/dev/null 2>&1; then
    val="$(sudo dmidecode -s "$key" 2>/dev/null | head -1)" || true
  fi

  if [ -z "$val" ] && [ -f "$HOME/dmidecode.out" ]; then
    val="$(grep -A1 "$key" "$HOME/dmidecode.out" 2>/dev/null | tail -1 | sed 's/^ *//')" || true
    if [ "$val" = "$key" ]; then
      val=""
    fi
  fi

  if [ -z "$val" ]; then
    echo "Unknown"
  else
    echo "$val"
  fi
}

get_motherboard() {
  local mfr product
  mfr="$(dmi_value baseboard-manufacturer)"
  product="$(dmi_value baseboard-product-name)"
  echo "\"$mfr\", \"$product\""
}

get_serial() {
  dmi_value system-serial-number
}

get_os() {
  local name=""
  if [ -f /etc/os-release ]; then
    name="$(grep PRETTY_NAME /etc/os-release | cut -d= -f2 | tr -d '"')" || true
  fi
  if [ -z "$name" ]; then
    name="Unknown"
  fi
  echo "\"$name\""
}

get_kernel() {
  uname -r
}

get_install_date() {
  local d
  d="$(stat -c %w / 2>/dev/null)" || true
  if [ -z "$d" ] || [ "$d" = "-" ]; then
    d="$(stat -c %W / 2>/dev/null)" || true
    if [ -n "$d" ] && [ "$d" != "0" ]; then
      d="$(LC_ALL=C date -d "@$d" '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" || true
    else
      d="Unknown"
    fi
  fi
  echo "$d"
}

get_hostname() {
  hostname
}

get_uptime() {
  uptime | sed 's/^ *//'
}

get_processes() {
  ps aux --no-header 2>/dev/null | wc -l
}

get_users() {
  who | wc -l
}

get_network() {
  local ifaces
  ifaces="$(ip -o link show | awk -F': ' '{print $2}' | awk '{print $1}')"

  local iface ip_addr
  for iface in $ifaces; do
    ip_addr="$(ip -o -4 addr show "$iface" 2>/dev/null | awk '{print $4}' | head -1)" || true
    if [ -z "$ip_addr" ]; then
      echo "${iface}: -/-"
    else
      echo "${iface}: ${ip_addr}"
    fi
  done
}

generate_report() {
  local ts
  ts="$(date +%s)"

  LC_ALL=C date -d "@$ts" "+Date: %a, %d %b %Y %H:%M:%S %z"
  echo "Unix Timestamp: $ts"

  echo "---- Hardware ----"
  echo "CPU: $(get_cpu)"
  echo "RAM: $(get_ram)"
  echo "Motherboard: $(get_motherboard)"
  echo "System Serial Number: $(get_serial)"

  echo "---- System ----"
  echo "OS Distribution: $(get_os)"
  echo "Kernel version: $(get_kernel)"
  echo "Installation date: $(get_install_date)"
  echo "Hostname: $(get_hostname)"
  echo "Uptime: $(get_uptime)"
  echo "Processes running: $(get_processes)"
  echo "Users logged in: $(get_users)"

  echo "---- Network ----"
  get_network
  echo '----"EOF"----'
}

main() {
  parse_args "$@"
  check_utils
  acquire_lock
  trap 'rm -f "$LOCK_FILE"' EXIT
  prepare_output
  generate_report | tee "$WRITE_PATH"

  if [ -n "$MAX_ARCHIVES" ]; then
    cleanup_archives
  fi
}

main "$@"