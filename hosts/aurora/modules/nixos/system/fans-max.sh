#!/usr/bin/env bash
set -euo pipefail
case ${1:-max} in
  max|5200) mode=${1:-max} ;;
  *) echo "Usage: $0 [max|5200]" >&2; exit 2 ;;
esac
exec 9>/run/aurora-manual-fans.lock
flock -n 9 || { echo 'Another fan controller is running.' >&2; exit 1; }
for d in /sys/class/hwmon/hwmon*; do
  [[ -r "$d/name" && $(<"$d/name") == macsmc_hwmon ]] || continue
  for i in 1 2; do
    [[ -w "$d/fan${i}_target" ]] || { echo 'Run with sudo.' >&2; exit 1; }
    min=$(<"$d/fan${i}_min")
    max=$(<"$d/fan${i}_max")
    rpm[$i]=$max
    if [[ $mode == 5200 ]]; then rpm[$i]=5200; fi
    (( min > 0 && min <= rpm[i] && rpm[i] <= max )) || exit 1
  done
  lease=$(</sys/module/macsmc_hwmon/parameters/fan_lease_s)
  (( lease >= 10 )) || lease=10
  interval=$((lease / 4))
  (( interval <= 30 )) || interval=30
  restore() {
    for i in 1 2; do
      echo 0 > "$d/fan${i}_target" || echo "Driver declined automatic mode on fan $i. Check thermal guard." >&2
    done
  }
  trap restore EXIT
  trap 'exit 0' INT TERM HUP
  printf 'Targets %s / %s RPM. Renewing every %ss. Ctrl+C restores automatic mode.\n' "${rpm[1]}" "${rpm[2]}" "$interval"
  next=0
  while true; do
    if (( SECONDS >= next )); then
      for i in 1 2; do
        echo "${rpm[i]}" > "$d/fan${i}_target" || { echo "Driver declined fan $i target. Stopping." >&2; exit 1; }
      done
      next=$((SECONDS+interval))
    fi
    printf 'Actual RPM  %s / %s\n' "$(<"$d/fan1_input")" "$(<"$d/fan2_input")"
    sleep 2
  done
done
echo 'Mac SMC fan controller unavailable' >&2
exit 1
