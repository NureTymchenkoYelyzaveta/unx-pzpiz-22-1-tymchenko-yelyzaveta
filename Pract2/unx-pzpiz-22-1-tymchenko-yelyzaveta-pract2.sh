#!/bin/bash

# Якщо змінна ще не задана, а користувач до неї звернувся - скрипт зупиниться
set -u

# Перевірка, чи в LANG, LC_MESSAGES або LC_ALL задана українська локалізація
is_uk_locale() {
  local v="${LC_ALL:-}"
  [[ -z "$v" ]] && v="${LC_MESSAGES:-}"
  [[ -z "$v" ]] && v="${LANG:-}"
  [[ "$v" =~ ^uk_UA ]] || [[ "$v" =~ ^uk_ua ]]
}

# Вибір тексту повідомлення залежно від локалізації
msg() {
  if is_uk_locale; then
    printf '%s\n' "$1"
  else
    printf '%s\n' "$2"
  fi
}

# Запис помилок у файл журналу у заданому форматі
ERROR_LOG=""
log_error() {
  [[ -z "$ERROR_LOG" ]] && return 0
  local ts
  ts="$(LC_ALL=C date '+%Y-%m-%d %H:%M:%S %z')" || ts="?"
  printf '[%s] %s\n' "$ts" "$*" >>"$ERROR_LOG" 2>/dev/null || true
}

# Запис у журнал помилок, виведення повідомлення в stderr і завершення з кодом 1
die() {
  log_error "$1"
  printf '%s\n' "$1" >&2
  exit 1
}

# Виведення допомоги по використанню скрипта
usage() {
  if is_uk_locale; then
    cat <<'EOF' >&2
Використання: unx-pzpiz-22-1-tymchenko-yelyzaveta-pract2.sh [-h|--help] [-n num] [file]

  Запуск без жодного аргумента заборонено (використайте -h або вкажіть файл).

  -h, --help   Переглянути довідку
  -n num       Залишити не більше num останніх архівних файлів у каталозі журналу
  file         Файл для запису рядка з датою (якщо не вказано разом з -n: ~/log/task2.out)

Приклад:
  ./unx-pzpiz-22-1-tymchenko-yelyzaveta-pract2.sh -n 5 ./logs/info.txt
EOF
  else
    cat <<'EOF' >&2
Usage: unx-pzpiz-22-1-tymchenko-yelyzaveta-pract2.sh [-h|--help] [-n num] [file]

  Running with no arguments is not allowed (use -h or specify the file).

  -h, --help   Show help information
  -n num       Keep at most num newest archive files in the log directory
  file         Output file for the date line (if omitted with -n only: ~/log/task2.out)

Example:
  ./unx-pzpiz-22-1-tymchenko-yelyzaveta-pract2.sh -n 5 ./logs/info.txt
EOF
  fi
}

# Перетворення шляху на абсолютний
resolve_target_path() {
  local p=$1
  [[ $p == /* ]] || p="$(pwd)/$p"
  local d b
  d=$(dirname -- "$p")
  b=$(basename -- "$p")
  if ! mkdir -p -- "$d"; then
    return 1
  fi
  d=$(cd -- "$d" 2>/dev/null && pwd) || return 1
  printf '%s/%s\n' "$d" "$b"
}

# Перевірка, що каталог існує, доступний для запису і дозволяє створити тимчасовий файл
dir_writable() {
  local d=$1
  [[ -d "$d" ]] || return 1
  [[ -w "$d" ]] || return 1
  local t
  t=$(mktemp "$d/.pract2_write_test.XXXXXX" 2>/dev/null) || return 1
  rm -f "$t"
  return 0
}

# Визначення найбільшого суфікса NNNN серед файлів ім'я-YYYYMMDD-NNNN за сьогоднішню дату; якщо немає - виводить -1
max_archive_index() {
  local dir=$1 base=$2 ymd=$3
  local max=-1 f suf
  shopt -s nullglob
  for f in "$dir/$base-$ymd"-[0-9][0-9][0-9][0-9]; do
    [[ -f "$f" ]] || continue
    suf=${f##*-}
    [[ "$suf" =~ ^[0-9]{4}$ ]] || continue
    ((10#$suf > max)) && max=$((10#$suf))
  done
  shopt -u nullglob
  echo "$max"
}

# Отримання шляху для нового запису
prepare_log_write_path() {
  local target_abs=$1
  local dir base ymd max_n new_n mv_dest
  dir=$(dirname -- "$target_abs")
  base=$(basename -- "$target_abs")
  ymd=$(LC_ALL=C date '+%Y%m%d')
  max_n=$(max_archive_index "$dir" "$base" "$ymd")

  if [[ -f "$target_abs" ]]; then
    if ((max_n < 0)); then
      mv_dest=$(printf '%s/%s-%s-%04d' "$dir" "$base" "$ymd" 0)
      mv -- "$target_abs" "$mv_dest" || return 1
      new_n=1
    else
      mv_dest=$(printf '%s/%s-%s-%04d' "$dir" "$base" "$ymd" $((max_n + 1)))
      mv -- "$target_abs" "$mv_dest" || return 1
      new_n=$((max_n + 2))
    fi
  else
    if ((max_n < 0)); then
      printf '%s\n' "$target_abs"
      return 0
    fi
    new_n=$((max_n + 1))
  fi
  printf '%s/%s-%s-%04d\n' "$dir" "$base" "$ymd" "$new_n"
}

# Видалення найстаріших архівів, залишаючи не більше ніж здану кількість останніх архівів
prune_archives() {
  local dir=$1 base=$2 keep=$3
  local -a files=()
  local f
  shopt -s nullglob
  for f in "$dir/$base"-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9]; do
    [[ -f "$f" ]] || continue
    files+=("$f")
  done
  shopt -u nullglob
  ((${#files[@]} <= keep)) && return 0
  local -a sorted
  mapfile -t sorted < <(printf '%s\n' "${files[@]}" | sort)
  local i del=$(( ${#sorted[@]} - keep ))
  for ((i = 0; i < del; i++)); do
    rm -f -- "${sorted[i]}" || die "$(msg "Не вдалося видалити старий архів: ${sorted[i]}" "Could not remove old archive: ${sorted[i]}")"
  done
}

# Запис одного рядка з датою у форматі RFC 2822
write_date_line() {
  local target=$1
  LC_ALL=C date '+Date: %a, %d %b %Y %H:%M:%S %z' >"$target"
}

# Обробка параметрів
parse_args() {
  KEEP_NUM=""
  OUT_FILE=""
  local opt
  for opt in "$@"; do
    if [[ "$opt" == "--help" ]]; then
      usage
      exit 0
    fi
  done
  OPTIND=1
  while getopts ":hn:" opt; do
    case $opt in
      h)
        usage
        exit 0
        ;;
      n)
        KEEP_NUM=$OPTARG
        ;;
      :)
        die "$(msg "Параметр -${OPTARG} потребує значення." "Option -${OPTARG} requires a value.")"
        ;;
      \?)
        die "$(msg "Невідомий параметр: -${OPTARG}" "Unknown option: -${OPTARG}")"
        ;;
    esac
  done
  shift $((OPTIND - 1))
  if (($# > 1)); then
    die "$(msg "Зайві аргументи: $*" "Extra arguments: $*")"
  fi
  if (($# == 1)); then
    OUT_FILE=$1
  fi
}

main() {
  if (($# == 0)); then
    die "$(msg "Аргументи не передано. Використайте ключ -h (або --help) для довідки або вкажіть шлях до файла журналу." "No arguments were passed. Use -h (or --help) for help or specify the log file path.")"
  fi

  parse_args "$@"

  # Перевірка значення -n, якщо параметр заданий
  if [[ -n "$KEEP_NUM" ]]; then
    if ! [[ "$KEEP_NUM" =~ ^[1-9][0-9]*$ ]]; then
      die "$(msg "Параметр -n має бути цілим числом ≥ 1." "The -n parameter must be an integer >= 1.")"
    fi
  fi

  local default_out="${HOME}/log/task2.out"
  [[ -z "$OUT_FILE" ]] && OUT_FILE="$default_out"

  local target_dir target_base target_abs
  target_abs=$(resolve_target_path "$OUT_FILE") || die "$(msg "Не вдалося створити або відкрити каталог для файла: $OUT_FILE" "Could not create or access directory for file: $OUT_FILE")"
  target_dir=$(dirname -- "$target_abs")
  target_base=$(basename -- "$target_abs")

  ERROR_LOG="${target_dir}/task2.errors.log"

  dir_writable "$target_dir" || die "$(msg "Немає прав на запис у каталог: $target_dir" "No write permission for directory: $target_dir")"

  # Блокування повторного запуску через file lock
  local lock_file="${TMPDIR:-/tmp}/unx-pzpiz-22-1-tymchenko-yelyzaveta-pract2.lock"
  exec {LOCK_FD}>"$lock_file" || die "$(msg "Не вдалося відкрити файл блокування." "Could not open lock file.")"
  if ! flock -n "$LOCK_FD"; then
    die "$(msg "Скрипт уже виконується (блокування)." "Another instance is already running (lock).")"
  fi

  if [[ -e "$target_abs" ]] && [[ ! -f "$target_abs" ]]; then
    die "$(msg "Шлях існує і не є звичайним файлом: $target_abs" "Path exists and is not a regular file: $target_abs")"
  fi

  local write_path
  write_path=$(prepare_log_write_path "$target_abs") || die "$(msg "Не вдалося підготувати або перейменувати файли журналу." "Could not prepare or rename log files.")"

  write_date_line "$write_path" || die "$(msg "Не вдалося записати файл: $write_path" "Could not write file: $write_path")"

  if [[ -n "$KEEP_NUM" ]]; then
    prune_archives "$target_dir" "$target_base" "$KEEP_NUM"
  fi

  exit 0
}

main "$@"
