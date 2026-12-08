#!/bin/sh
set -eu
job=$(/usr/bin/mktemp -d "$NIIMBOT_JOBS/job.XXXXXXXX")
trap '/bin/rm -rf "$job"' EXIT
trap 'exit 1' HUP INT TERM
/bin/cp "$1" "$job/document"
printf '%s\n' "${IPP_COPIES:-1}" > "$job/copies"
/usr/bin/touch "$job/ready"
while [ ! -f "$job/result" ]; do
    /bin/kill -0 "$NIIMBOT_APP_PID" 2>/dev/null || exit 1
    [ -d "$job" ] || exit 1
    /bin/sleep 0.25
done
result=$(/bin/cat "$job/result")
[ "$result" = OK ] || { printf 'ERROR: %s\n' "${result#ERROR }" >&2; exit 1; }
