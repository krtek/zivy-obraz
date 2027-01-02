#!/bin/sh
# Name: Dashboard
# Suspends between refreshes. To close: press the power button, then tap the bottom right corner.

URL="https://raw.githubusercontent.com/krtek/zivy-obraz/main/dashboard/dashboard-kindle.png"
EVERY=3600
PID=/tmp/dashboard.pid
IMG=/tmp/dashboard.png
LIGHT=/tmp/dashboard.light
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

stop() {
	kill $MAIN 2>/dev/null
	lipc-set-prop com.lab126.powerd preventScreenSaver 0
	lipc-set-prop com.lab126.powerd flIntensity "$(cat $LIGHT)"
	rm -f $PID $LIGHT
	eips -c
	lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home
	log "closed"
}

# reads raw input events (16 bytes: time, type, code, value) and closes on a corner tap
watch_touch() {
	x=0 y=0
	while set -- $(dd bs=16 count=1 <&3 2>/dev/null | od -An -tu2) && [ $# -ge 7 ]; do
		case "$5 $6" in
		"3 53") x=$7 ;;
		"3 54") y=$7 ;;
		"0 0")
			if [ $x -gt 920 ] && [ $y -gt 1300 ]; then
				stop
				return
			fi
			;;
		esac
	done 3<$1
}

find_touch() {
	for dev in /sys/class/input/event*; do
		case "$(cat $dev/device/name)" in
		*touch* | *Touch* | *cyttsp* | *_mt* | *zforce*)
			echo /dev/input/${dev##*/}
			return
			;;
		esac
	done
}

kill $(cat $PID 2>/dev/null) 2>/dev/null
log "started"
[ -f $LIGHT ] || lipc-get-prop com.lab126.powerd flIntensity >$LIGHT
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
MAIN=$!

TOUCH=$(find_touch)
if [ -n "$TOUCH" ]; then
	(
		trap '' HUP
		# wait until the launching tap is over
		sleep 5
		watch_touch $TOUCH
	) >>$LOG 2>&1 &
	log "watching $TOUCH"
else
	log "no touchscreen found: $(cat /sys/class/input/event*/device/name)"
fi
echo $MAIN $! >$PID
