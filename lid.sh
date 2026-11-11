#!/bin/sh
# Runs as root. Blocks lid-close sleep until the timer ends, the app stops it,
# the app exits, or the battery gets low. Always restores normal sleep on exit.

APP_PID="$1"
END_EPOCH="$2"
STOP_FILE="$3"

/usr/bin/pmset -a disablesleep 1

counter=0
while :; do
	if ! /bin/kill -0 "$APP_PID" 2>/dev/null; then
		break
	fi
	if [ -f "$STOP_FILE" ]; then
		break
	fi
	now=$(/bin/date +%s)
	if [ "$END_EPOCH" -gt 0 ] && [ "$now" -ge "$END_EPOCH" ]; then
		break
	fi
	counter=$((counter + 1))
	if [ $((counter % 30)) -eq 0 ]; then
		batt=$(/usr/bin/pmset -g batt)
		case "$batt" in
			*"Battery Power"*)
				pct=$(printf '%s\n' "$batt" | /usr/bin/sed -n 's/^.*[^0-9]\([0-9][0-9]*\)%;.*$/\1/p' | /usr/bin/head -n 1)
				if [ -n "$pct" ] && [ "$pct" -le 15 ]; then
					break
				fi
				;;
		esac
	fi
	/bin/sleep 1
done

/usr/bin/pmset -a disablesleep 0
