# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: ollama-warm <ensure [--ac-only]|touch|stop|status|lock-path|-h|--help>

Shared RTD3-safe warm-window Ollama launcher used by gcm and local_worker MCP.

Env overrides:
  OLLAMA_WARM_IDLE_AC   Idle timeout in seconds on AC power (default: 180)
  OLLAMA_WARM_IDLE_BAT  Idle timeout in seconds on battery (default: 30)
  OLLAMA_MODELS         Models directory (default: $XDG_DATA_HOME/ollama/models)
EOF
}

if (($# == 0)); then
	usage >&2
	exit 1
fi

ac_only=0
case "$1" in
-h | --help)
	usage
	exit 0
	;;
ensure)
	cmd="$1"
	shift
	if (($# == 1)) && [[ "$1" == "--ac-only" ]]; then
		ac_only=1
	elif (($# != 0)); then
		printf 'ollama-warm: invalid arguments for ensure: %s\n' "$*" >&2
		usage >&2
		exit 1
	fi
	;;
touch | stop | status | lock-path | _watchdog)
	cmd="$1"
	shift
	if (($# != 0)); then
		printf 'ollama-warm: %s takes no arguments\n' "$cmd" >&2
		usage >&2
		exit 1
	fi
	;;
*)
	printf 'ollama-warm: unknown subcommand: %s\n' "$1" >&2
	usage >&2
	exit 1
	;;
esac

STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/ollama-warm-${UID}"
START_LOCK="$STATE_DIR/start.lock"
INFLIGHT_LOCK="$STATE_DIR/inflight.lock"
LAST_USED_FILE="$STATE_DIR/last_used"
SERVER_PID_FILE="$STATE_DIR/server.pid"
WATCHDOG_PID_FILE="$STATE_DIR/watchdog.pid"

OLLAMA_WARM_IDLE_AC="${OLLAMA_WARM_IDLE_AC:-180}"
OLLAMA_WARM_IDLE_BAT="${OLLAMA_WARM_IDLE_BAT:-30}"

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR"

is_on_battery() {
	local status_file status
	for status_file in /sys/class/power_supply/BAT*/status; do
		[[ -r "$status_file" ]] || continue
		IFS= read -r status <"$status_file" || continue
		status="${status#"${status%%[![:space:]]*}"}"
		status="${status%"${status##*[![:space:]]}"}"
		if [[ "${status,,}" == "discharging" ]]; then
			return 0
		fi
	done
	return 1
}

is_ollama_pid() {
	local pid="$1" cmdline
	[[ "$pid" =~ ^[0-9]+$ ]] || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	[[ -r "/proc/$pid/cmdline" ]] || return 1
	cmdline=$(tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null || true)
	[[ "$cmdline" == *ollama* ]]
}

is_reachable() {
	curl -fsS --max-time 0.5 http://127.0.0.1:11434/api/tags >/dev/null 2>&1
}

read_pid_file() {
	local file="$1" pid=""
	if [[ -r "$file" ]]; then
		IFS= read -r pid <"$file" || true
		pid="${pid#"${pid%%[![:space:]]*}"}"
		pid="${pid%"${pid##*[![:space:]]}"}"
	fi
	printf '%s' "$pid"
}

read_last_used() {
	local ts="0"
	if [[ -r "$LAST_USED_FILE" ]]; then
		IFS= read -r ts <"$LAST_USED_FILE" || true
		ts="${ts#"${ts%%[![:space:]]*}"}"
		ts="${ts%"${ts##*[![:space:]]}"}"
	fi
	if [[ ! "$ts" =~ ^[0-9]+$ ]]; then
		ts="0"
	fi
	printf '%s' "$ts"
}

write_last_used() {
	date +%s >"$LAST_USED_FILE"
}

stop_pid_graceful() {
	local pid="$1" _i
	kill -TERM "$pid" 2>/dev/null || return 0
	for _i in $(seq 1 20); do
		if ! kill -0 "$pid" 2>/dev/null; then
			return 0
		fi
		sleep 0.25
	done
	kill -KILL "$pid" 2>/dev/null || true
}

start_watchdog() {
	local wd_pid
	wd_pid=$(read_pid_file "$WATCHDOG_PID_FILE")
	if [[ "$wd_pid" =~ ^[0-9]+$ ]] && kill -0 "$wd_pid" 2>/dev/null; then
		return 0
	fi
	setsid "$0" _watchdog </dev/null >/dev/null 2>&1 8>&- 9>&- &
	printf '%s\n' "$!" >"$WATCHDOG_PID_FILE"
}

read_dgpu_runtime_status() {
	local dev vendor cls rt name out=""
	for dev in /sys/bus/pci/devices/*; do
		[[ -r "$dev/vendor" && -r "$dev/class" ]] || continue
		IFS= read -r vendor <"$dev/vendor" || continue
		IFS= read -r cls <"$dev/class" || continue
		if [[ "${vendor,,}" == "0x10de" && "${cls,,}" == 0x03* ]]; then
			name="${dev##*/}"
			rt="unknown"
			if [[ -r "$dev/power/runtime_status" ]]; then
				IFS= read -r rt <"$dev/power/runtime_status" || true
			fi
			if [[ -z "$out" ]]; then
				out="${name}:${rt}"
			else
				out="${out}, ${name}:${rt}"
			fi
		fi
	done
	printf '%s' "${out:-not-found}"
}

cmd_touch() {
	write_last_used
}

cmd_ensure() {
	if ((ac_only)) && is_on_battery; then
		exit 2
	fi
	write_last_used
	exec 8>"$START_LOCK"
	if ! flock -w 10 8; then
		printf 'ollama-warm: timed out waiting for start lock\n' >&2
		exit 1
	fi

	local managed_pid
	if is_reachable; then
		managed_pid=$(read_pid_file "$SERVER_PID_FILE")
		if [[ -n "$managed_pid" ]] && is_ollama_pid "$managed_pid"; then
			start_watchdog
		fi
		exec 8>&-
		return 0
	fi

	if ! command -v ollama >/dev/null 2>&1; then
		exec 8>&-
		printf 'ollama-warm: ollama binary not found in PATH\n' >&2
		exit 1
	fi

	OLLAMA_HOST=127.0.0.1:11434 \
		OLLAMA_MODELS="${OLLAMA_MODELS:-${XDG_DATA_HOME:-$HOME/.local/share}/ollama/models}" \
		OLLAMA_KEEP_ALIVE=3m \
		OLLAMA_FLASH_ATTENTION=1 \
		OLLAMA_KV_CACHE_TYPE=q8_0 \
		OLLAMA_MAX_LOADED_MODELS=1 \
		setsid ollama serve </dev/null >/dev/null 2>&1 8>&- &
	managed_pid=$!
	printf '%s\n' "$managed_pid" >"$SERVER_PID_FILE"

	local ready=0 _i
	for _i in $(seq 1 80); do
		if is_reachable; then
			ready=1
			break
		fi
		if ! kill -0 "$managed_pid" 2>/dev/null; then
			break
		fi
		sleep 0.25
	done

	if ((! ready)); then
		stop_pid_graceful "$managed_pid"
		rm -f -- "$SERVER_PID_FILE"
		exec 8>&-
		printf 'ollama-warm: failed to start ollama serve on 127.0.0.1:11434\n' >&2
		exit 1
	fi

	start_watchdog
	write_last_used
	exec 8>&-
}

cmd_stop() {
	exec 8>"$START_LOCK"
	if ! flock -w 10 8; then
		printf 'ollama-warm: timed out waiting for start lock\n' >&2
		exit 1
	fi

	local srv_pid wd_pid
	srv_pid=$(read_pid_file "$SERVER_PID_FILE")
	if [[ -n "$srv_pid" ]] && is_ollama_pid "$srv_pid"; then
		stop_pid_graceful "$srv_pid"
	fi

	wd_pid=$(read_pid_file "$WATCHDOG_PID_FILE")
	if [[ "$wd_pid" =~ ^[0-9]+$ ]] && kill -0 "$wd_pid" 2>/dev/null; then
		kill -TERM "$wd_pid" 2>/dev/null || true
	fi

	rm -f -- "$SERVER_PID_FILE" "$WATCHDOG_PID_FILE"
	exec 8>&-
}

cmd_status() {
	local power_source="ac" dgpu reachable="stopped" managed_pid="none" raw_pid last_used now idle="n/a"
	if is_on_battery; then
		power_source="battery"
	fi
	dgpu=$(read_dgpu_runtime_status)
	if is_reachable; then
		reachable="reachable"
	fi
	raw_pid=$(read_pid_file "$SERVER_PID_FILE")
	if [[ -n "$raw_pid" ]] && is_ollama_pid "$raw_pid"; then
		managed_pid="$raw_pid"
	fi
	last_used=$(read_last_used)
	if ((last_used > 0)); then
		now=$(date +%s)
		if ((now >= last_used)); then
			idle=$((now - last_used))
		else
			idle=0
		fi
	fi
	printf 'power_source: %s\ndgpu_runtime_status: %s\nserver_127_0_0_1_11434: %s\nmanaged_pid: %s\nidle_seconds: %s\n' \
		"$power_source" "$dgpu" "$reachable" "$managed_pid" "$idle"
}

cmd_watchdog() {
	local srv_pid now last_used idle limit
	while true; do
		sleep 10
		srv_pid=$(read_pid_file "$SERVER_PID_FILE")
		if [[ -z "$srv_pid" ]] || ! is_ollama_pid "$srv_pid"; then
			rm -f -- "$SERVER_PID_FILE" "$WATCHDOG_PID_FILE"
			exit 0
		fi
		now=$(date +%s)
		last_used=$(read_last_used)
		idle=$((now - last_used))
		if is_on_battery; then
			limit="$OLLAMA_WARM_IDLE_BAT"
		else
			limit="$OLLAMA_WARM_IDLE_AC"
		fi
		if ((idle >= limit)); then
			exec 8>"$START_LOCK"
			if flock -n 8; then
				exec 9>"$INFLIGHT_LOCK"
				if flock -n -x 9; then
					srv_pid=$(read_pid_file "$SERVER_PID_FILE")
					if [[ -z "$srv_pid" ]] || ! is_ollama_pid "$srv_pid"; then
						rm -f -- "$SERVER_PID_FILE" "$WATCHDOG_PID_FILE"
						exec 9>&-
						exec 8>&-
						exit 0
					fi
					now=$(date +%s)
					last_used=$(read_last_used)
					idle=$((now - last_used))
					if is_on_battery; then
						limit="$OLLAMA_WARM_IDLE_BAT"
					else
						limit="$OLLAMA_WARM_IDLE_AC"
					fi
					if ((idle >= limit)); then
						stop_pid_graceful "$srv_pid"
						rm -f -- "$SERVER_PID_FILE" "$WATCHDOG_PID_FILE"
						exec 9>&-
						exec 8>&-
						exit 0
					fi
				fi
				exec 9>&-
			fi
			exec 8>&-
		fi
	done
}

cmd_lock_path() {
	printf '%s\n' "$INFLIGHT_LOCK"
}

case "$cmd" in
ensure) cmd_ensure ;;
touch) cmd_touch ;;
stop) cmd_stop ;;
status) cmd_status ;;
lock-path) cmd_lock_path ;;
_watchdog) cmd_watchdog ;;
esac
