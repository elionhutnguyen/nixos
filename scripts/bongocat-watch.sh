# shellcheck shell=bash

shopt -s nullglob

declare -A pids=()

cleanup() {
	local pid
	for pid in "${pids[@]}"; do
		kill "$pid" 2>/dev/null || true
	done
	wait 2>/dev/null || true
}
trap cleanup EXIT INT TERM

while true; do
	for real in "${!pids[@]}"; do
		pid="${pids[$real]}"
		if ! kill -0 "$pid" 2>/dev/null; then
			wait "$pid" 2>/dev/null || true
			unset "pids[$real]"
		fi
	done

	for dev in /dev/input/by-path/*-event-kbd /dev/input/by-id/*-event-kbd; do
		real=$(readlink -f "$dev") || continue
		[[ -r "$real" ]] || continue
		if [[ -z "${pids[$real]:-}" ]]; then
			evtest "$real" </dev/null 2>/dev/null &
			pids["$real"]=$!
		fi
	done

	sleep 2
done
