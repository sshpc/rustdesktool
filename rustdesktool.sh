#!/usr/bin/env bash

set -u

export LANG="${LANG:-en_US.UTF-8}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUSTDESK_SERVER_VERSION="${RUSTDESK_SERVER_VERSION:-1.1.15}"
INSTALL_DIRECTORY="${INSTALL_DIRECTORY:-/usr/local/rustdesk-server}"
MACOS_BUILD_DIRECTORY="${MACOS_BUILD_DIRECTORY:-${TMPDIR:-/tmp}/rustdesktool-build}"
LINUX_SERVICE_DIRECTORY="${LINUX_SERVICE_DIRECTORY:-/usr/lib/systemd/system}"
MACOS_SERVICE_DIRECTORY="${MACOS_SERVICE_DIRECTORY:-/Library/LaunchDaemons}"
HBBS_SERVICE_NAME="RustDeskHbbs"
HBBR_SERVICE_NAME="RustDeskHbbr"
HBBS_LAUNCHD_LABEL="com.rustdesk.hbbs"
HBBR_LAUNCHD_LABEL="com.rustdesk.hbbr"
HBBS_LAUNCHD_PLIST="${MACOS_SERVICE_DIRECTORY}/${HBBS_LAUNCHD_LABEL}.plist"
HBBR_LAUNCHD_PLIST="${MACOS_SERVICE_DIRECTORY}/${HBBR_LAUNCHD_LABEL}.plist"
LOG_DIRECTORY="${INSTALL_DIRECTORY}/logs"
TIMEOUT_SECONDS=10
RELEASE="unknown"
ARCH_LABEL="unknown"
DOWNLOAD_ARCHIVE_NAME=""
DOWNLOAD_EXTRACTED_DIRECTORY=""
INSTALL_TYPE=""
REMOVE_TYPE=""
UPDATE_TYPE=""
SUDO=""
PLATFORM_SUPPORTS_NATIVE_BINARIES="false"

PROXY_HOSTS=(
    "https://gh.ddlc.top"
    "https://gh-proxy.com"
    "https://edgeone.gh-proxy.com"
    "https://cdn.gh-proxy.com"
    "https://hk.gh-proxy.com"
)

color_red() {
    printf '\033[0;31m%b\033[0m\n' "$1"
}

color_green() {
    printf '\033[0;32m%b\033[0m\n' "$1"
}

color_yellow() {
    printf '\033[0;33m%b\033[0m\n' "$1"
}

color_blue() {
    printf '\033[0;36m%b\033[0m\n' "$1"
}

wait_input() {
    echo
    read -r -n1 -p "Press any key to continue... (Ctrl+C to quit)"
    echo
}

loading() {
    local pid="$1"
    local delay=0.1
    local spin='|/-\'

    if command -v tput >/dev/null 2>&1; then
        tput civis 2>/dev/null || true
    fi

    while kill -0 "$pid" 2>/dev/null; do
        local first_char="${spin%${spin#?}}"
        printf "\r\033[0;36m[ %s ] working...\033[0m" "$first_char"
        spin="${spin#?}${first_char}"
        sleep "$delay"
    done

    if command -v tput >/dev/null 2>&1; then
        tput cnorm 2>/dev/null || true
    fi

    printf "\r\033[K"
}

run_privileged() {
    if [[ -n "$SUDO" ]]; then
        "$SUDO" "$@"
    else
        "$@"
    fi
}

require_command() {
    local command_name="$1"
    local hint="$2"
    if ! command -v "$command_name" >/dev/null 2>&1; then
        color_red "Missing dependency: ${command_name}"
        color_yellow "$hint"
        exit 1
    fi
}

download_file() {
    local url="$1"
    local output="$2"
    local candidates=("$url")
    local candidate=""

    for base in "${PROXY_HOSTS[@]}"; do
        candidates+=("${base}/${url}")
    done

    rm -f "$output"

    for candidate in "${candidates[@]}"; do
        if command -v curl >/dev/null 2>&1; then
            if curl -fsL --connect-timeout "$TIMEOUT_SECONDS" "$candidate" -o "$output" >/dev/null 2>&1; then
                return 0
            fi
        elif command -v wget >/dev/null 2>&1; then
            if wget -q --timeout="$TIMEOUT_SECONDS" "$candidate" -O "$output" >/dev/null 2>&1; then
                return 0
            fi
        else
            color_red "curl or wget is required for downloading files."
            return 1
        fi
    done

    rm -f "$output"
    return 1
}

ensure_linux_package_tools() {
    if [[ "$RELEASE" == "linux" && -z "$INSTALL_TYPE" ]]; then
        color_red "Unsupported Linux distribution."
        exit 1
    fi
}

ensure_linux_dependency() {
    local binary_name="$1"
    local package_name="$2"

    if command -v "$binary_name" >/dev/null 2>&1; then
        return 0
    fi

    ensure_linux_package_tools
    color_yellow "Installing missing package: ${package_name}"
    run_privileged bash -lc "${INSTALL_TYPE} ${package_name}" || {
        color_red "Failed to install ${package_name}."
        exit 1
    }
}

ensure_macos_prerequisites() {
    require_command "git" "Install Xcode Command Line Tools first: xcode-select --install"
    require_command "cargo" "Install Rust first, for example: brew install rust"

    if ! xcode-select -p >/dev/null 2>&1; then
        color_red "Xcode Command Line Tools are not installed."
        color_yellow "Run: xcode-select --install"
        exit 1
    fi
}

detect_architecture() {
    local machine_arch
    machine_arch="$(uname -m)"

    case "$machine_arch" in
        x86_64|amd64)
            ARCH_LABEL="amd64"
            DOWNLOAD_ARCHIVE_NAME="rustdesk-server-linux-amd64.zip"
            DOWNLOAD_EXTRACTED_DIRECTORY="amd64"
            ;;
        arm64|aarch64)
            ARCH_LABEL="arm64"
            DOWNLOAD_ARCHIVE_NAME="rustdesk-server-linux-arm64v8.zip"
            DOWNLOAD_EXTRACTED_DIRECTORY="arm64v8"
            ;;
        *)
            ARCH_LABEL="$machine_arch"
            DOWNLOAD_ARCHIVE_NAME=""
            DOWNLOAD_EXTRACTED_DIRECTORY=""
            ;;
    esac
}

check_system() {
    local uname_out
    uname_out="$(uname -s)"

    case "$uname_out" in
        Linux)
            RELEASE="linux"
            PLATFORM_SUPPORTS_NATIVE_BINARIES="true"
            if [[ -f /etc/os-release ]]; then
                if grep -qi "centos\|red hat\|rocky\|almalinux" /etc/os-release; then
                    INSTALL_TYPE='yum -y install'
                    REMOVE_TYPE='yum -y remove'
                    UPDATE_TYPE='yum -y update'
                elif grep -qi "ubuntu\|debian" /etc/os-release; then
                    INSTALL_TYPE='apt -y install'
                    REMOVE_TYPE='apt -y autoremove'
                    UPDATE_TYPE='apt update'
                elif grep -qi "alpine" /etc/os-release; then
                    INSTALL_TYPE='apk add'
                    REMOVE_TYPE='apk del'
                    UPDATE_TYPE='apk update'
                fi
            fi
            ;;
        Darwin)
            RELEASE="macos"
            PLATFORM_SUPPORTS_NATIVE_BINARIES="false"
            ;;
        *)
            color_red "Unsupported operating system: ${uname_out}"
            exit 1
            ;;
    esac

    detect_architecture

    if [[ "$RELEASE" == "linux" && -z "$INSTALL_TYPE" ]]; then
        color_red "This Linux distribution is not supported by the script."
        exit 1
    fi

    if [[ "$RELEASE" == "macos" && "$ARCH_LABEL" != "amd64" && "$ARCH_LABEL" != "arm64" ]]; then
        color_red "macOS is only supported on amd64 and arm64."
        exit 1
    fi

    if [[ "$RELEASE" == "linux" && "$ARCH_LABEL" != "amd64" && "$ARCH_LABEL" != "arm64" ]]; then
        color_red "Linux native install currently supports amd64 and arm64 only."
        exit 1
    fi

    if [[ "$(id -u)" -eq 0 ]]; then
        SUDO=""
    elif command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
    else
        color_red "This script needs root privileges or sudo."
        exit 1
    fi
}

linux_hbbs_service_file() {
    printf '%s/%s.service' "$LINUX_SERVICE_DIRECTORY" "$HBBS_SERVICE_NAME"
}

linux_hbbr_service_file() {
    printf '%s/%s.service' "$LINUX_SERVICE_DIRECTORY" "$HBBR_SERVICE_NAME"
}

linux_service_installed() {
    [[ -f "$(linux_hbbs_service_file)" && -f "$(linux_hbbr_service_file)" ]]
}

macos_service_installed() {
    [[ -f "$HBBS_LAUNCHD_PLIST" && -f "$HBBR_LAUNCHD_PLIST" ]]
}

linux_services_running() {
    systemctl is-active --quiet "$HBBS_SERVICE_NAME" && systemctl is-active --quiet "$HBBR_SERVICE_NAME"
}

macos_services_running() {
    pgrep -f "${INSTALL_DIRECTORY}/hbbs" >/dev/null 2>&1 && pgrep -f "${INSTALL_DIRECTORY}/hbbr" >/dev/null 2>&1
}

check_rustdesk_status() {
    if [[ "$RELEASE" == "linux" ]]; then
        if ! linux_service_installed; then
            echo "not installed"
            return
        fi
        if linux_services_running; then
            echo "running"
        else
            echo "stopped"
        fi
        return
    fi

    if ! macos_service_installed; then
        echo "not installed"
        return
    fi

    if macos_services_running; then
        echo "running"
    else
        echo "stopped"
    fi
}

menu() {
    local options=("$@")
    local num_options="${#options[@]}"
    local max_len=0
    local i=0
    local label=""
    local number=""
    local action_index=0

    printf "\033[H\033[2J"
    color_green "# RustDesk Server installer"
    color_green "# Repo <https://github.com/sshpc/rustdesktool>"
    color_blue "# Platform: ${RELEASE} (${ARCH_LABEL})"
    color_blue "# Install mode: $(if [[ "$RELEASE" == "linux" ]]; then echo "official Linux binary"; else echo "build from source for macOS"; fi)"
    color_blue "# Service status: [$(check_rustdesk_status)]"
    echo
    color_blue ">~~~~~~~~~~~~~~ rustdesk-server tool ~~~~~~~~~~~~< v: ${RUSTDESK_SERVER_VERSION}"
    echo

    for ((i = 0; i < num_options; i += 2)); do
        label="${options[i]}"
        if (( ${#label} > max_len )); then
            max_len="${#label}"
        fi
    done

    for ((i = 0; i < num_options; i += 4)); do
        printf "%s%*s  " "$((i / 2 + 1)): ${options[i]}" "$((max_len - ${#options[i]}))" ""
        if [[ -n "${options[i + 2]:-}" ]]; then
            printf "%s" "$((i / 2 + 2)): ${options[i + 2]}"
        fi
        echo
        echo
    done

    color_red "q: quit"
    echo
    read -r -p "Select an action: " number

    if [[ "$number" == "q" ]]; then
        exit 0
    fi

    if [[ "$number" =~ ^[0-9]+$ ]] && (( number >= 1 && number <= num_options / 2 )); then
        action_index=$((2 * (number - 1) + 1))
        "${options[action_index]}"
        wait_input
        main
        return
    fi

    color_red "Invalid selection."
    wait_input
    main
}

write_linux_service_files() {
    run_privileged mkdir -p "$LINUX_SERVICE_DIRECTORY"

    run_privileged tee "$(linux_hbbr_service_file)" >/dev/null <<EOF
[Unit]
Description=RustDesk Hbbr
After=network.target

[Service]
User=root
Type=simple
WorkingDirectory=${INSTALL_DIRECTORY}
ExecStart=${INSTALL_DIRECTORY}/hbbr
ExecStop=/bin/kill -TERM \$MAINPID
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

    run_privileged tee "$(linux_hbbs_service_file)" >/dev/null <<EOF
[Unit]
Description=RustDesk Hbbs
After=network.target

[Service]
User=root
Type=simple
WorkingDirectory=${INSTALL_DIRECTORY}
ExecStart=${INSTALL_DIRECTORY}/hbbs
ExecStop=/bin/kill -TERM \$MAINPID
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

    run_privileged systemctl daemon-reload
    run_privileged systemctl enable "$HBBS_SERVICE_NAME"
    run_privileged systemctl enable "$HBBR_SERVICE_NAME"
}

write_macos_launchd_files() {
    run_privileged mkdir -p "$MACOS_SERVICE_DIRECTORY"
    run_privileged mkdir -p "$LOG_DIRECTORY"

    run_privileged tee "$HBBR_LAUNCHD_PLIST" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${HBBR_LAUNCHD_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${INSTALL_DIRECTORY}/hbbr</string>
    </array>
    <key>WorkingDirectory</key>
    <string>${INSTALL_DIRECTORY}</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${LOG_DIRECTORY}/hbbr.log</string>
    <key>StandardErrorPath</key>
    <string>${LOG_DIRECTORY}/hbbr.err.log</string>
</dict>
</plist>
EOF

    run_privileged tee "$HBBS_LAUNCHD_PLIST" >/dev/null <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${HBBS_LAUNCHD_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${INSTALL_DIRECTORY}/hbbs</string>
    </array>
    <key>WorkingDirectory</key>
    <string>${INSTALL_DIRECTORY}</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${LOG_DIRECTORY}/hbbs.log</string>
    <key>StandardErrorPath</key>
    <string>${LOG_DIRECTORY}/hbbs.err.log</string>
</dict>
</plist>
EOF

    run_privileged chmod 644 "$HBBS_LAUNCHD_PLIST" "$HBBR_LAUNCHD_PLIST"
}

launchd_bootout_if_loaded() {
    local label="$1"
    if run_privileged launchctl print "system/${label}" >/dev/null 2>&1; then
        run_privileged launchctl bootout "system/${label}" >/dev/null 2>&1 || true
    fi
}

start_linux_services() {
    color_blue "Starting RustDesk services..."
    run_privileged systemctl start "$HBBS_SERVICE_NAME"
    run_privileged systemctl start "$HBBR_SERVICE_NAME"
    color_green "RustDesk services started."
}

start_macos_services() {
    color_blue "Starting launchd services..."
    launchd_bootout_if_loaded "$HBBR_LAUNCHD_LABEL"
    launchd_bootout_if_loaded "$HBBS_LAUNCHD_LABEL"
    run_privileged launchctl bootstrap system "$HBBR_LAUNCHD_PLIST"
    run_privileged launchctl bootstrap system "$HBBS_LAUNCHD_PLIST"
    run_privileged launchctl enable "system/${HBBR_LAUNCHD_LABEL}" >/dev/null 2>&1 || true
    run_privileged launchctl enable "system/${HBBS_LAUNCHD_LABEL}" >/dev/null 2>&1 || true
    run_privileged launchctl kickstart -k "system/${HBBR_LAUNCHD_LABEL}" >/dev/null 2>&1 || true
    run_privileged launchctl kickstart -k "system/${HBBS_LAUNCHD_LABEL}" >/dev/null 2>&1 || true
    color_green "launchd services started."
}

stop_linux_services() {
    color_blue "Stopping RustDesk services..."
    run_privileged systemctl stop "$HBBS_SERVICE_NAME" >/dev/null 2>&1 || true
    run_privileged systemctl stop "$HBBR_SERVICE_NAME" >/dev/null 2>&1 || true
    color_yellow "RustDesk services stopped."
}

stop_macos_services() {
    color_blue "Stopping launchd services..."
    launchd_bootout_if_loaded "$HBBS_LAUNCHD_LABEL"
    launchd_bootout_if_loaded "$HBBR_LAUNCHD_LABEL"
    color_yellow "launchd services stopped."
}

start_service() {
    if [[ "$RELEASE" == "linux" ]]; then
        start_linux_services
    else
        start_macos_services
    fi
}

stop_service() {
    if [[ "$RELEASE" == "linux" ]]; then
        stop_linux_services
    else
        stop_macos_services
    fi
}

view_status() {
    echo

    if [[ "$RELEASE" == "linux" ]]; then
        color_blue "RustDeskHbbs status:"
        systemctl status "$HBBS_SERVICE_NAME" --no-pager 2>/dev/null | awk '/Active:|Loaded:/'
        color_blue "RustDeskHbbr status:"
        systemctl status "$HBBR_SERVICE_NAME" --no-pager 2>/dev/null | awk '/Active:|Loaded:/'
        color_blue "Listening ports:"
        if command -v ss >/dev/null 2>&1; then
            ss -lntu | grep -E ':(21115|21116|21117|21118|21119)\b' || true
        else
            netstat -tuln 2>/dev/null | grep -E ':(21115|21116|21117|21118|21119)\b' || true
        fi
        return
    fi

    color_blue "launchd services:"
    if run_privileged launchctl print "system/${HBBS_LAUNCHD_LABEL}" >/dev/null 2>&1; then
        run_privileged launchctl print "system/${HBBS_LAUNCHD_LABEL}" 2>/dev/null | awk -F'= ' '/state =/ {print "hbbs state: " $2; exit}'
    else
        echo "hbbs state: not loaded"
    fi

    if run_privileged launchctl print "system/${HBBR_LAUNCHD_LABEL}" >/dev/null 2>&1; then
        run_privileged launchctl print "system/${HBBR_LAUNCHD_LABEL}" 2>/dev/null | awk -F'= ' '/state =/ {print "hbbr state: " $2; exit}'
    else
        echo "hbbr state: not loaded"
    fi

    color_blue "Running processes:"
    pgrep -fal "${INSTALL_DIRECTORY}/hbbs" || true
    pgrep -fal "${INSTALL_DIRECTORY}/hbbr" || true

    color_blue "Listening ports:"
    lsof -nP -iTCP -sTCP:LISTEN | grep -E ':(21115|21116|21117|21118|21119)' || true
    lsof -nP -iUDP | grep -E ':(21115|21116|21117|21118|21119)' || true
}

view_key() {
    local key_file="${INSTALL_DIRECTORY}/id_ed25519.pub"
    echo
    if [[ -f "$key_file" ]]; then
        color_blue "Public key:"
        cat "$key_file"
    else
        color_yellow "Public key not found yet."
        color_yellow "Start the service first, then wait a few seconds and try again."
    fi
    echo
}

print_public_ip() {
    local public_ip=""
    if command -v curl >/dev/null 2>&1; then
        public_ip="$(curl -fsL --connect-timeout "$TIMEOUT_SECONDS" https://ipinfo.io/ip 2>/dev/null || true)"
    elif command -v wget >/dev/null 2>&1; then
        public_ip="$(wget -q -T "$TIMEOUT_SECONDS" -O- https://ipinfo.io/ip 2>/dev/null || true)"
    fi

    if [[ -n "$public_ip" ]]; then
        color_green "Public IP:"
        echo "$public_ip"
        echo
    fi
}

install_linux() {
    local archive_path="${TMPDIR:-/tmp}/${DOWNLOAD_ARCHIVE_NAME}.$$"
    local download_url="https://github.com/rustdesk/rustdesk-server/releases/download/${RUSTDESK_SERVER_VERSION}/${DOWNLOAD_ARCHIVE_NAME}"

    ensure_linux_dependency "unzip" "unzip"

    if linux_service_installed; then
        color_yellow "Existing Linux service detected. Reinstalling cleanly..."
        perform_uninstall "force"
    fi

    color_blue "Preparing installation directory..."
    run_privileged mkdir -p "$INSTALL_DIRECTORY"
    run_privileged mkdir -p "$LOG_DIRECTORY"

    color_blue "Downloading official RustDesk Server binary for Linux..."
    if ! download_file "$download_url" "$archive_path"; then
        color_red "Failed to download ${DOWNLOAD_ARCHIVE_NAME}."
        exit 1
    fi

    color_blue "Extracting archive..."
    run_privileged unzip -oq "$archive_path" -d "$INSTALL_DIRECTORY"
    run_privileged install -m 755 "${INSTALL_DIRECTORY}/${DOWNLOAD_EXTRACTED_DIRECTORY}/hbbs" "${INSTALL_DIRECTORY}/hbbs"
    run_privileged install -m 755 "${INSTALL_DIRECTORY}/${DOWNLOAD_EXTRACTED_DIRECTORY}/hbbr" "${INSTALL_DIRECTORY}/hbbr"
    run_privileged rm -rf "${INSTALL_DIRECTORY}/${DOWNLOAD_EXTRACTED_DIRECTORY}"
    rm -f "$archive_path"

    color_blue "Writing systemd service files..."
    write_linux_service_files

    start_linux_services
    sleep 2

    echo
    color_green "Linux installation finished."
    view_key
    print_public_ip
    color_yellow "Please allow TCP/UDP ports 21115-21119 in your firewall."
}

install_macos() {
    local source_archive="${MACOS_BUILD_DIRECTORY}/rustdesk-server-${RUSTDESK_SERVER_VERSION}.tar.gz"
    local source_url="https://github.com/rustdesk/rustdesk-server/archive/refs/tags/${RUSTDESK_SERVER_VERSION}.tar.gz"
    local extracted_source_dir="${MACOS_BUILD_DIRECTORY}/rustdesk-server-${RUSTDESK_SERVER_VERSION}"
    local macos_source_directory="${MACOS_BUILD_DIRECTORY}/rustdesk-server"

    ensure_macos_prerequisites

    if macos_service_installed; then
        color_yellow "Existing macOS service detected. Reinstalling cleanly..."
        perform_uninstall "force"
    fi

    color_blue "Preparing installation directory..."
    run_privileged mkdir -p "$INSTALL_DIRECTORY"
    run_privileged mkdir -p "$LOG_DIRECTORY"
    mkdir -p "$MACOS_BUILD_DIRECTORY"

    color_blue "Downloading official RustDesk Server source tarball..."
    if ! download_file "$source_url" "$source_archive"; then
        color_red "Failed to download RustDesk Server source for ${RUSTDESK_SERVER_VERSION}."
        exit 1
    fi

    rm -rf "$extracted_source_dir" "$macos_source_directory"
    color_blue "Extracting source archive..."
    tar -xzf "$source_archive" -C "$MACOS_BUILD_DIRECTORY"
    mv "$extracted_source_dir" "$macos_source_directory"
    rm -f "$source_archive"

    color_blue "Building hbbs and hbbr from source for macOS..."
    (
        cd "$macos_source_directory" || exit 1
        cargo build --release >/dev/null 2>&1
    ) &
    local build_pid=$!
    loading "$build_pid"
    if ! wait "$build_pid"; then
        color_red "cargo build failed."
        color_yellow "Please verify Rust toolchain and Xcode Command Line Tools are installed."
        exit 1
    fi

    run_privileged install -m 755 "${macos_source_directory}/target/release/hbbs" "${INSTALL_DIRECTORY}/hbbs"
    run_privileged install -m 755 "${macos_source_directory}/target/release/hbbr" "${INSTALL_DIRECTORY}/hbbr"

    color_blue "Writing launchd plists..."
    write_macos_launchd_files

    start_macos_services
    sleep 3

    echo
    color_green "macOS installation finished."
    view_key
    print_public_ip
    color_yellow "Please allow TCP/UDP ports 21115-21119 in the macOS firewall or upstream router."
}

install() {
    if [[ "$RELEASE" == "linux" ]]; then
        install_linux
    else
        install_macos
    fi
}

uninstall_linux() {
    stop_linux_services || true
    run_privileged systemctl disable "$HBBS_SERVICE_NAME" >/dev/null 2>&1 || true
    run_privileged systemctl disable "$HBBR_SERVICE_NAME" >/dev/null 2>&1 || true
    run_privileged rm -rf "$INSTALL_DIRECTORY"
    run_privileged rm -f "$(linux_hbbs_service_file)" "$(linux_hbbr_service_file)"
    run_privileged systemctl daemon-reload >/dev/null 2>&1 || true
}

uninstall_macos() {
    stop_macos_services || true
    run_privileged rm -rf "$INSTALL_DIRECTORY"
    run_privileged rm -f "$HBBS_LAUNCHD_PLIST" "$HBBR_LAUNCHD_PLIST"
    rm -rf "$MACOS_BUILD_DIRECTORY"
}

perform_uninstall() {
    local mode="${1:-ask}"
    local confirm=""
    if [[ "$mode" != "force" ]]; then
        read -r -p "Confirm uninstall? (y/N): " confirm
        [[ "$confirm" == "y" || "$confirm" == "Y" ]] || return 0
    fi

    if [[ "$RELEASE" == "linux" ]]; then
        uninstall_linux
    else
        uninstall_macos
    fi

    color_blue "RustDesk Server has been uninstalled."
}

uninstall() {
    perform_uninstall "ask"
}

update_self() {
    color_yellow "Self-update is disabled in this macOS-capable fork."
    color_yellow "If you want newer upstream changes, merge them through git and keep the macOS patches."
}

main() {
    local options=(
        "Install" install
        "Uninstall" uninstall
        "View status" view_status
        "View public key" view_key
        "Start service" start_service
        "Stop service" stop_service
        "Update script" update_self
    )
    menu "${options[@]}"
}

check_system
main
