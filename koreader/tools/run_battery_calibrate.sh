#!/bin/sh

case "$0" in
    */*)
        _cal_dir="${0%/*}"
        case "${_cal_dir}" in
            "") _cal_dir="/" ;;
            /*) ;;
            *) _cal_dir="./${_cal_dir}" ;;
        esac
        ;;
    *) _cal_dir="." ;;
esac
CDPATH="" cd "${_cal_dir%/}/.." || exit 1

CAL_TMP_DIR="."
for _cand in "${TMPDIR:-}" /var/tmp /tmp ./tmp; do
    if [ -n "${_cand}" ] && [ -d "${_cand}" ] && [ -w "${_cand}" ]; then
        CAL_TMP_DIR="${_cand%/}"
        break
    fi
done

CAL_DATA_DIR="${CAL_TMP_DIR}/koreader-batt-cal.$$"
CAL_PID_FILE="${CAL_DATA_DIR}/worker.pids"
_cal_cleaned=0

cleanup_cal() {
    if [ "${_cal_cleaned}" -eq 1 ]; then
        return
    fi
    _cal_cleaned=1
    _had_pids=0
    if [ -f "${CAL_PID_FILE}" ]; then
        while IFS= read -r _pid || [ -n "${_pid}" ]; do
            case "${_pid}" in
                ""|*[!0-9]*)
                    continue
                    ;;
            esac
            if [ "${_pid}" -gt 1 ]; then
                if kill "${_pid}" 2>/dev/null; then
                    _had_pids=1
                fi
            fi
        done <"${CAL_PID_FILE}"
    fi
    if [ "${_had_pids}" -eq 1 ]; then
        sleep 1
        while IFS= read -r _pid || [ -n "${_pid}" ]; do
            case "${_pid}" in
                ""|*[!0-9]*)
                    continue
                    ;;
            esac
            if [ "${_pid}" -gt 1 ]; then
                kill -9 "${_pid}" 2>/dev/null
            fi
        done <"${CAL_PID_FILE}"
    fi
    rm -rf "${CAL_DATA_DIR}"
}

rm -rf "${CAL_DATA_DIR}"
trap 'cleanup_cal' 0
trap 'cleanup_cal; exit 143' 15
trap 'cleanup_cal; exit 130' 2

mkdir -p "${CAL_DATA_DIR}/koreader" || {
    cleanup_cal
    exit 1
}
if [ -f "./settings.reader.lua" ]; then
    cp "./settings.reader.lua" "${CAL_DATA_DIR}/koreader/settings.reader.lua" || {
        cleanup_cal
        exit 1
    }
fi

CAL_BIN=""
if [ -x "./luajit" ]; then
    CAL_BIN="./luajit"
elif [ -x "./lua" ]; then
    CAL_BIN="./lua"
else
    echo "Neither ./luajit nor ./lua is executable!" >&2
    cleanup_cal
    exit 1
fi

sync

KO_MULTIUSER=1
XDG_CONFIG_HOME="${CAL_DATA_DIR}"
KO_BATTERY_CAL_VM="${CAL_BIN}"
KO_BATTERY_CAL_PIDFILE="${CAL_PID_FILE}"
export KO_MULTIUSER XDG_CONFIG_HOME KO_BATTERY_CAL_VM KO_BATTERY_CAL_PIDFILE

"${CAL_BIN}" tools/battery_calibrate.lua "$@"
RETURN_VALUE=$?
cleanup_cal
exit "${RETURN_VALUE}"
