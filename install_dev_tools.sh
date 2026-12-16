#!/usr/bin/env bash
#
# install_dev_tools.sh
# Installs DevOps engineer tools on Ubuntu / Debian:
#   - Docker Engine
#   - Docker Compose (the `docker compose` plugin)
#   - Python 3.9+ (with pip and venv)
#   - Django (via pip)
#
# Each tool is installed only if it is not already present on the system.
#
# Usage:
#   chmod u+x install_dev_tools.sh
#   ./install_dev_tools.sh

set -euo pipefail

readonly MIN_PYTHON_MAJOR=3
readonly MIN_PYTHON_MINOR=9
readonly DJANGO_VENV="${HOME}/.venvs/django"

PYTHON_BIN="python3"
DOCKER_REPO_READY=false
DOCKER_FROM_DISTRO=false

# ---------- Helpers ----------

log()  { printf '\033[1;34m[INFO]\033[0m  %s\n' "$*"; }
ok()   { printf '\033[1;32m[OK]\033[0m    %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Returns 0 only for a native Linux binary. In WSL, Windows executables
# (e.g. the Docker Desktop CLI stub) leak into PATH from /mnt/<drive>/.
native_command_exists() {
    local path
    path="$(command -v "$1" 2>/dev/null)" || return 1
    [[ "${path}" != /mnt/* ]]
}

# Run privileged commands through sudo (unless we are already root)
if [[ "${EUID}" -eq 0 ]]; then
    SUDO=""
else
    command_exists sudo || die "sudo is required (or run the script as root)."
    SUDO="sudo"
fi

apt_install() {
    ${SUDO} env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

# ---------- System check ----------

check_os() {
    [[ -r /etc/os-release ]] || die "Cannot detect the OS (/etc/os-release is missing)."
    # shellcheck disable=SC1091
    . /etc/os-release

    case "${ID:-}" in
        ubuntu|debian) ;;
        *) die "Only Ubuntu / Debian are supported (detected: ${ID:-unknown})." ;;
    esac

    OS_ID="${ID}"
    OS_CODENAME="${VERSION_CODENAME:-}"
    [[ -n "${OS_CODENAME}" ]] || die "Cannot detect the release codename."

    log "System: ${PRETTY_NAME:-${OS_ID}}"
}

# ---------- Docker ----------

setup_docker_repo() {
    [[ "${DOCKER_REPO_READY}" == true ]] && return 0

    ${SUDO} apt-get update -y
    apt_install ca-certificates curl gnupg
    DOCKER_REPO_READY=true

    # Brand-new releases may not be in the Docker repository yet:
    # fall back to the packages from the distribution itself.
    local repo_url="https://download.docker.com/linux/${OS_ID}"
    if ! curl -fsSI "${repo_url}/dists/${OS_CODENAME}/Release" >/dev/null 2>&1; then
        warn "The Docker repository has no '${OS_CODENAME}' release, using ${OS_ID} packages instead."
        DOCKER_FROM_DISTRO=true
        return 0
    fi

    log "Adding the official Docker apt repository..."
    ${SUDO} install -m 0755 -d /etc/apt/keyrings
    ${SUDO} curl -fsSL "https://download.docker.com/linux/${OS_ID}/gpg" \
        -o /etc/apt/keyrings/docker.asc
    ${SUDO} chmod a+r /etc/apt/keyrings/docker.asc

    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/${OS_ID} ${OS_CODENAME} stable" \
        | ${SUDO} tee /etc/apt/sources.list.d/docker.list >/dev/null

    ${SUDO} apt-get update -y
}

install_docker() {
    if native_command_exists docker; then
        ok "Docker is already installed: $(docker --version)"
        return 0
    fi

    log "Installing Docker..."
    setup_docker_repo
    if [[ "${DOCKER_FROM_DISTRO}" == true ]]; then
        apt_install docker.io
    else
        apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin
    fi

    # Enable the service on boot (if the system runs systemd)
    if command_exists systemctl && [[ -d /run/systemd/system ]]; then
        ${SUDO} systemctl enable --now docker
    else
        warn "systemd not found - start Docker manually: sudo service docker start"
    fi

    # Allow the current user to use Docker without sudo
    local target_user="${SUDO_USER:-${USER:-}}"
    if [[ -n "${target_user}" && "${target_user}" != "root" ]]; then
        ${SUDO} usermod -aG docker "${target_user}"
        warn "User ${target_user} was added to the docker group. Log out and back in for it to take effect."
    fi

    ok "Docker installed: $(docker --version)"
}

# ---------- Docker Compose ----------

install_docker_compose() {
    if native_command_exists docker && docker compose version >/dev/null 2>&1; then
        ok "Docker Compose is already installed: $(docker compose version)"
        return 0
    fi
    if native_command_exists docker-compose; then
        ok "Docker Compose (standalone) is already installed: $(docker-compose --version)"
        return 0
    fi

    log "Installing Docker Compose (plugin)..."
    setup_docker_repo
    if [[ "${DOCKER_FROM_DISTRO}" == false ]]; then
        apt_install docker-compose-plugin
    elif [[ "${OS_ID}" == "ubuntu" ]]; then
        apt_install docker-compose-v2
    else
        apt_install docker-compose
    fi

    ok "Docker Compose installed: $(docker compose version)"
}

# ---------- Python ----------

# Returns 0 if the interpreter exists and its version is >= 3.9
python_version_ok() {
    local bin="$1"
    command_exists "${bin}" || return 1
    "${bin}" -c "import sys; sys.exit(0 if sys.version_info >= (${MIN_PYTHON_MAJOR}, ${MIN_PYTHON_MINOR}) else 1)" \
        2>/dev/null
}

# pip and venv are required to install Django
ensure_python_tools() {
    if "${PYTHON_BIN}" -m pip --version >/dev/null 2>&1 \
        && "${PYTHON_BIN}" -m venv --help >/dev/null 2>&1 \
        && "${PYTHON_BIN}" -c "import ensurepip" >/dev/null 2>&1; then
        return 0
    fi

    log "Installing pip and venv for ${PYTHON_BIN}..."
    local venv_pkg="python3-venv"
    [[ "${PYTHON_BIN}" != "python3" ]] && venv_pkg="${PYTHON_BIN}-venv"
    apt_install python3-pip "${venv_pkg}"
}

install_python() {
    if python_version_ok python3; then
        ok "Python is already installed: $(python3 --version)"
    else
        log "Installing Python ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}+..."
        ${SUDO} apt-get update -y
        apt_install python3

        # On older releases (e.g. Ubuntu 20.04) python3 is 3.8, so install 3.9 separately
        if ! python_version_ok python3; then
            log "System python3 is older than ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}, installing python3.9..."
            apt_install python3.9
            PYTHON_BIN="python3.9"
        fi

        python_version_ok "${PYTHON_BIN}" \
            || die "Failed to install Python ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}+."
        ok "Python installed: $("${PYTHON_BIN}" --version)"
    fi

    ensure_python_tools
}

# ---------- Django ----------

django_installed() {
    "${PYTHON_BIN}" -m django --version >/dev/null 2>&1 \
        || { [[ -x "${DJANGO_VENV}/bin/python" ]] \
             && "${DJANGO_VENV}/bin/python" -m django --version >/dev/null 2>&1; }
}

django_version() {
    "${PYTHON_BIN}" -m django --version 2>/dev/null \
        || "${DJANGO_VENV}/bin/python" -m django --version
}

install_django() {
    if django_installed; then
        ok "Django is already installed: $(django_version)"
        return 0
    fi

    log "Installing Django via pip..."

    # Newer Ubuntu (23.04+) and Debian (12+) block pip installs into the system Python (PEP 668),
    # so Django is installed into a dedicated virtual environment.
    "${PYTHON_BIN}" -m venv "${DJANGO_VENV}"
    "${DJANGO_VENV}/bin/python" -m pip install --upgrade pip
    "${DJANGO_VENV}/bin/python" -m pip install django

    # Make django-admin available on PATH
    mkdir -p "${HOME}/.local/bin"
    ln -sf "${DJANGO_VENV}/bin/django-admin" "${HOME}/.local/bin/django-admin"
    if [[ ":${PATH}:" != *":${HOME}/.local/bin:"* ]]; then
        warn "Add ~/.local/bin to PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.bashrc"
    fi

    ok "Django installed: $(django_version) (venv: ${DJANGO_VENV})"
}

# ---------- Main ----------

main() {
    check_os
    install_docker
    install_docker_compose
    install_python
    install_django
    echo
    ok "All tools are installed."
}

main "$@"
