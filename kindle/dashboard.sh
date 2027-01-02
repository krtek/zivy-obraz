#!/bin/sh
# Name: Dashboard
# Suspends between refreshes. To stop: hold the power button and restart.

URL="https://raw.githubusercontent.com/krtek/zivy-obraz/main/dashboard/dashboard-kindle.png"
EVERY=3600
PID=/tmp/dashboard.pid
IMG=/tmp/dashboard.png
LOG=/mnt/us/documents/dashboard.log

log() { echo "$(date '+%F %T') $*" >>$LOG; }

refresh() {
	# Wi-Fi needs a while to reconnect after a suspend
	for try in 1 2 3 4 5 6 7 8 9 10 11 12; do
		if curl -fsSL -m 30 -o $IMG "$URL"; then
			eips -c
			eips -f -g $IMG
			log "drawn (eips $?), battery $(lipc-get-prop com.lab126.powerd battLevel)%"
			return
		fi
		sleep 5
	done
	log "download failed, battery $(lipc-get-prop com.lab126.powerd battLevel)%"
}

suspend() {
	armed=
	for alarm in /sys/class/rtc/rtc*/wakealarm; do
		echo 0 >$alarm
		echo "+$EVERY" >$alarm && armed="$armed $alarm"
	done
	# never suspend without an alarm, or nothing would wake us
	if [ -z "$armed" ]; then
		log "no wake alarm, staying awake"
		sleep $EVERY
		return
	fi
	before=$(date +%s)
	echo mem >/sys/power/state || log "suspend failed"
	slept=$(($(date +%s) - before))
	log "woke after ${slept}s"
	# woken early (button, cable) or suspend refused: don't spin
	[ $slept -lt $((EVERY - 60)) ] && sleep 60
}

kill "$(cat $PID 2>/dev/null)" 2>/dev/null
log "started"
lipc-set-prop com.lab126.powerd flIntensity 0 >>$LOG 2>&1
lipc-set-prop com.lab126.powerd preventScreenSaver 1 >>$LOG 2>&1
(
	trap '' HUP
	sleep 10
	while true; do
		refresh
		sleep 15 # let the e-ink finish before suspending
		suspend
	done
) >>$LOG 2>&1 &
echo $! > $PID
