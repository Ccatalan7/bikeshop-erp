#!/usr/bin/env bash
# What the production database's machine is doing with its memory and its
# two disks, from its own counters (Supabase's Metrics API).
#
# Why this exists: Supabase's «Your project is depleting its Disk IO Budget»
# is about the machine's disk *activity*, not about space, and on a small
# compute it is usually not the data either. The machine has two disks: the
# system one, where swap lives, and the data one (`/data`). When memory runs
# short the kernel pages to the system disk, and that is the activity the
# budget counts. On 2026-12-03 the system disk had read 603 GB since the
# machine started and the data disk 13 GB: 98 % of the reading was memory.
# `pg_stat_database` (99.999 % of reads from cache) could not show it.
#
#   machine_pressure.sh              one reading: totals since the machine started
#   machine_pressure.sh --watch 5    plus the rate of each of the next 5 minutes
#
# The counters refresh once a minute: sampling faster only repeats a value.
# The key is read from the Keychain (or SUPABASE_SECRET_KEY) into a variable
# and handed to curl on stdin: never printed, never in the process arguments.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

minutes=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --watch)
      minutes="${2:-}"
      [[ "$minutes" =~ ^[0-9]+$ && "$minutes" -ge 1 && "$minutes" -le 60 ]] ||
        die "--watch takes the minutes to watch, 1 to 60"
      shift 2
      ;;
    -h | --help)
      sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

require_command curl
require_command python3

project_ref="$(tr -d '[:space:]' <"$DB_ROOT/supabase/.temp/project-ref")"
[[ -n "$project_ref" ]] || die "Production project ref is unavailable"

work="$(mktemp -d "${TMPDIR:-/tmp}/machine-pressure.XXXXXX")"
trap 'rm -f "$work"/sample-* 2>/dev/null; rmdir "$work" 2>/dev/null || true' EXIT

sample() {
  local out="$1" key code
  key="$(credential_value \
    "Vinabike ERP Supabase secret key" "supabase" "SUPABASE_SECRET_KEY")"
  code="$(
    curl -sS -o "$out" -w '%{http_code}' --max-time 30 -K - <<CFG
url = "https://${project_ref}.supabase.co/customer/v1/privileged/metrics"
user = "service_role:${key}"
CFG
  )"
  unset key
  [[ "$code" == "200" ]] || die "The metrics endpoint answered HTTP $code"
}

sample "$work/sample-0"
for ((minute = 1; minute <= minutes; minute++)); do
  sleep 60
  sample "$work/sample-$minute"
done

python3 - "$project_ref" "$work" "$minutes" <<'PY'
import datetime
import re
import sys

ref, work, minutes = sys.argv[1], sys.argv[2], int(sys.argv[3])
LINE = re.compile(r'^([a-zA-Z_:][a-zA-Z0-9_:]*)(\{[^}]*\})?\s+(\S+)')


def read(path):
    values = {}
    for raw in open(path, encoding='utf-8', errors='replace'):
        match = LINE.match(raw)
        if not match:
            continue
        name, labels, value = match.groups()
        try:
            number = float(value)
        except ValueError:
            continue
        labels = dict(re.findall(r'(\w+)="([^"]*)"', labels or ''))
        values.setdefault(name, []).append((labels, number))
    return values


def one(values, name, **wanted):
    for labels, number in values.get(name, []):
        if all(labels.get(key) == value for key, value in wanted.items()):
            return number
    return 0.0


def disk_of(values, mountpoint):
    for labels, _ in values.get('node_filesystem_size_bytes', []):
        if labels.get('mountpoint') == mountpoint:
            device = labels.get('device', '').rsplit('/', 1)[-1]
            # A partition names its disk: nvme0n1p2 -> nvme0n1, sda1 -> sda.
            part = (re.fullmatch(r'(nvme\d+n\d+)p\d+', device)
                    or re.fullmatch(r'([a-z]+)\d+', device))
            return part.group(1) if part else device
    return None


def gb(number):
    return f'{number / 1e9:,.1f} GB'


def mb(number):
    return f'{number / 1048576:,.0f} MB'


first = read(f'{work}/sample-0')
system_disk = disk_of(first, '/')
data_disk = disk_of(first, '/data')
uptime = sum(
    number for labels, number in first.get('node_cpu_seconds_total', [])
    if labels.get('cpu') == '0')
started = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(
    seconds=uptime)
total = one(first, 'node_memory_MemTotal_bytes')
available = one(first, 'node_memory_MemAvailable_bytes')
swap_total = one(first, 'node_memory_SwapTotal_bytes')
swap_used = swap_total - one(first, 'node_memory_SwapFree_bytes')


def disk(values, device, what):
    return one(values, f'node_disk_{what}', device=device)


sys_read = disk(first, system_disk, 'read_bytes_total')
sys_written = disk(first, system_disk, 'written_bytes_total')
data_read = disk(first, data_disk, 'read_bytes_total')
data_written = disk(first, data_disk, 'written_bytes_total')
page = 4096
swapped_in = one(first, 'node_vmstat_pswpin') * page
swapped_out = one(first, 'node_vmstat_pswpout') * page
iowait = one(first, 'node_cpu_seconds_total', cpu='0', mode='iowait')
steal = one(first, 'node_cpu_seconds_total', cpu='0', mode='steal')

print(f'Machine of {ref}: up about {uptime / 86400:.1f} days '
      f'(since about {started:%Y-%m-%d %H:%M} UTC)')
print(f'Memory  {mb(total)} in all · {mb(available)} available · '
      f'swap {mb(swap_used)} of {mb(swap_total)} in use')
print('Since it started:')
print(f'  system disk ({system_disk}, swap lives here)  '
      f'{gb(sys_read)} read · {gb(sys_written)} written')
print(f'  data disk   ({data_disk}, /data)             '
      f'{gb(data_read)} read · {gb(data_written)} written')
print(f'  swapped in {gb(swapped_in)} · swapped out {gb(swapped_out)} · '
      f'{one(first, "node_vmstat_pgmajfault") / 1e6:,.1f} M pages brought '
      'back from disk')
if uptime:
    print(f'  CPU waiting on disk {100 * iowait / uptime:.1f} % · '
          f'taken by the host {100 * steal / uptime:.1f} %')
read_all = sys_read + data_read
if read_all:
    share = 100 * sys_read / read_all
    print(f'  → {share:.0f} % of what was read from disk was the system disk')
    if share >= 80 and swap_total and swap_used / swap_total >= 0.25:
        print('  → The disk work is memory, not data: the machine is short '
              'of RAM and pages to disk.')
        print('    Look for what ran together (cron stalls, 5xx by hour) with '
              'scripts/db/hosted_logs.sh.')

if minutes:
    print()
    print('Next minutes (each line is one minute; the counters refresh once '
          'a minute):')
    print(f'{"":>3} {"swap in/s":>10} {"swap out/s":>11} {"sys reads/s":>12} '
          f'{"sys MB/s":>9} {"data wr/s":>10} {"avail MB":>9} {"swap MB":>8} '
          f'{"load1":>6}')
    previous = first
    for minute in range(1, minutes + 1):
        current = read(f'{work}/sample-{minute}')

        def rate(name, **wanted):
            return (one(current, name, **wanted) -
                    one(previous, name, **wanted)) / 60

        print(
            f'{minute:>3} '
            f'{rate("node_vmstat_pswpin"):>10.0f} '
            f'{rate("node_vmstat_pswpout"):>11.0f} '
            f'{rate("node_disk_reads_completed_total", device=system_disk):>12.0f} '
            f'{rate("node_disk_read_bytes_total", device=system_disk) / 1048576:>9.2f} '
            f'{rate("node_disk_writes_completed_total", device=data_disk):>10.1f} '
            f'{one(current, "node_memory_MemAvailable_bytes") / 1048576:>9.0f} '
            f'{(swap_total - one(current, "node_memory_SwapFree_bytes")) / 1048576:>8.0f} '
            f'{one(current, "node_load1"):>6.2f}')
        previous = current
PY
