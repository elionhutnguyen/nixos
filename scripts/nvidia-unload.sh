# shellcheck shell=bash

usage() {
	cat <<'EOF'
Usage: nvidia-unload [-h|--help]

Attempt to unload NVIDIA kernel modules cleanly before shutdown so
nv_pci_shutdown cannot hang poweroff on RTX 50-series laptops.
EOF
}

case "${1:-}" in
-h | --help)
	usage
	exit 0
	;;
"") ;;
*)
	usage >&2
	exit 1
	;;
esac

modules=(nvidia_drm nvidia_modeset nvidia_uvm nvidia)

for attempt in 1 2 3; do
	remaining=0
	for mod in "${modules[@]}"; do
		if [[ -d "/sys/module/$mod" ]]; then
			modprobe -r "$mod" 2>/dev/null || true
		fi
	done
	for mod in "${modules[@]}"; do
		if [[ -d "/sys/module/$mod" ]]; then
			remaining=1
			break
		fi
	done
	if ((remaining == 0)); then
		exit 0
	fi
	if ((attempt < 3)); then
		sleep 0.5
	fi
done

exit 0
