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

mkdir -p "${CAL_DATA_DIR}/koreader" || {
    cleanup_cal
    exit 1
}
REAL_DATA_DIR="$(pwd)"
if [ -n "${APPIMAGE:-}${FLATPAK:-}${KO_MULTIUSER:-}" ]; then
    if [ -n "${XDG_CONFIG_HOME:-}" ]; then
        REAL_DATA_DIR="${XDG_CONFIG_HOME%/}/koreader"
    elif [ -n "${HOME:-}" ]; then
        REAL_DATA_DIR="${HOME%/}/.config/koreader"
    fi
fi
for _cfg in settings.reader.lua defaults.custom.lua; do
    if [ -f "${REAL_DATA_DIR}/${_cfg}" ]; then
        cp "${REAL_DATA_DIR}/${_cfg}" "${CAL_DATA_DIR}/koreader/${_cfg}" || {
            cleanup_cal
            exit 1
        }
    fi
done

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
if [ -z "${KO_BATTERY_CAL_LOG_FILE:-}" ]; then
    KO_BATTERY_CAL_LOG_FILE="${REAL_DATA_DIR}/batterystat.log"
fi
export KO_MULTIUSER XDG_CONFIG_HOME KO_BATTERY_CAL_VM KO_BATTERY_CAL_PIDFILE KO_BATTERY_CAL_LOG_FILE

"${CAL_BIN}" tools/battery_calibrate.lua "$@"
RETURN_VALUE=$?
cleanup_cal
exit "${RETURN_VALUE}"
