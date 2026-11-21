#!/usr/bin/env bash
set -euo pipefail
umask 022

fail() {
    printf 'Media Vault: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)/$(uname -m)" == Linux/aarch64 ]] ||
    fail 'Ubuntu Linux on ARM64 is required.'
# shellcheck source=/dev/null
source /etc/os-release
[[ "${ID:-}" == ubuntu ]] || fail 'Ubuntu is required.'

readonly python=/usr/bin/python3.12
readonly platform=linux/aarch64/python3.12
readonly app=/opt/media-vault
readonly state=/var/lib/media-vault
readonly config=/etc/media-vault
readonly account=media-vault

build_bundle() {
    [[ -x "$python" ]] || fail 'Ubuntu Python 3.12 is required.'
    local output="${MEDIA_VAULT_BUNDLE:?Set MEDIA_VAULT_BUNDLE to a new bundle path.}"
    local scratch
    scratch=$(mktemp -d)
    trap "rm -rf -- $(printf '%q' "$scratch")" EXIT

    "$python" -I -m venv "$scratch/build"
    local build_python="$scratch/build/bin/python"
    local -a pip=("$build_python" -I -m pip --isolated --disable-pip-version-check)
    "${pip[@]}" install --only-binary=:all: --require-hashes --no-deps -r scripts/build-linux.lock
    "$build_python" -I -m hatchling build -t wheel -d "$scratch/wheel"

    uv --no-config export --frozen --no-dev --no-emit-project --format requirements-txt \
        --output-file "$scratch/runtime.lock"
    "${pip[@]}" install --only-binary=:all: --require-hashes --no-deps --no-compile \
        --target "$scratch/lib" -r "$scratch/runtime.lock"
    local -a wheels=("$scratch"/wheel/*.whl)
    [[ ${#wheels[@]} == 1 && -f "${wheels[0]}" ]] || fail 'Expected one product wheel.'
    local wheel_hash
    read -r wheel_hash _ < <(sha256sum -- "${wheels[0]}")
    printf './%s --hash=sha256:%s\n' "${wheels[0]##*/}" "$wheel_hash" > "$scratch/wheel/product.lock"
    (
        cd "$scratch/wheel"
        "${pip[@]}" install --no-index --only-binary=:all: --require-hashes --no-deps --no-compile \
            --target "$scratch/lib" -r product.lock
    )
    # The CLI launcher uses the installed modules. Wheel-generated scripts
    # contain the build virtual environment's interpreter path.
    rm -rf -- "$scratch/lib/bin"
    printf '%s\n' "$platform" > "$scratch/platform"
    tar -C "$scratch" -czf "$scratch/bundle.tar.gz" platform lib
    (set -o noclobber; cat "$scratch/bundle.tar.gz" > "$output")
    sha256sum -- "$output"
}

lock_installation() {
    [[ "$EUID" == 0 ]] || fail 'Run this target as root.'
    # Serialize changes under the root-owned installation parent.
    exec 9>/opt/.media-vault.lock
    flock 9
}

managed_installation() {
    [[ -d "$app" && ! -L "$app" && "$(stat -c %u -- "$app")" == 0 &&
        -f "$app/.bundle-sha256" && ! -L "$app/.bundle-sha256" ]]
}

install_bundle() {
    [[ -x "$python" ]] || fail 'Ubuntu Python 3.12 is required.'
    local bundle="${MEDIA_VAULT_BUNDLE:?Set MEDIA_VAULT_BUNDLE to the release bundle path.}"
    local digest="${MEDIA_VAULT_BUNDLE_SHA256:?Set MEDIA_VAULT_BUNDLE_SHA256 from the release receipt.}"
    [[ "$digest" =~ ^[0-9a-f]{64}$ ]] || fail 'Invalid bundle SHA-256.'
    lock_installation

    if [[ -e "$app" || -L "$app" ]]; then
        managed_installation || fail "Unmanaged installation path: $app"
        [[ "$(<"$app/.bundle-sha256")" == "$digest" ]] ||
            fail 'A different bundle is installed. Uninstall it before replacing it.'
        [[ -x "$app/media-catalog" ]] || fail 'Installed launcher is missing.'
        return
    fi

    local scratch
    scratch=$(mktemp -d /opt/.media-vault.XXXXXXXX)
    trap "rm -rf -- $(printf '%q' "$scratch")" EXIT
    cp -- "$bundle" "$scratch/bundle.tar.gz"
    printf '%s  %s\n' "$digest" "$scratch/bundle.tar.gz" | sha256sum --check --status ||
        fail 'Release bundle hash mismatch.'
    mkdir "$scratch/app"
    "$python" -I - "$scratch" <<'PY'
import sys
import tarfile
from pathlib import PurePosixPath

scratch = sys.argv[1]
with tarfile.open(f"{scratch}/bundle.tar.gz", "r:gz") as bundle:
    members = bundle.getmembers()
    names = set()
    for member in members:
        path = PurePosixPath(member.name)
        if (not path.parts or ".." in path.parts or path in names
                or not (member.isdir() or member.isfile())
                or not (path.parts[0] == "lib" or (path.parts == ("platform",) and member.isfile()))):
            raise SystemExit(f"Unexpected release bundle member: {member.name}")
        names.add(path)
        member.mode = 0o755 if member.isdir() else 0o644
    bundle.extractall(f"{scratch}/app", members=members, filter="data")
PY
    [[ -f "$scratch/app/platform" && "$(<"$scratch/app/platform")" == "$platform" &&
        -f "$scratch/app/lib/media_toolkit/catalog.py" ]] || fail 'Bundle lacks the expected ARM64 CLI.'
    if ! getent passwd "$account" >/dev/null; then
        useradd --system --user-group --home-dir "$state" --shell /usr/sbin/nologin -- "$account"
    fi
    local entry name password uid gid comment home shell
    entry=$(getent passwd "$account")
    IFS=: read -r name password uid gid comment home shell <<< "$entry"
    [[ "$name" == "$account" && "$uid" != 0 && "$gid" != 0 &&
        "$home" == "$state" && "$shell" == /usr/sbin/nologin ]] ||
        fail "Account $account conflicts with the application account."
    [[ ! -L "$state" && ! -L "$config" ]] || fail 'Config or state path is a symlink.'
    [[ -d "$state" ]] || install -d -m 0750 -o "$uid" -g "$gid" -- "$state"
    [[ "$(stat -c %u -- "$state")" == "$uid" ]] || fail "Unexpected data directory owner: $state"
    [[ -d "$config" ]] || install -d -m 0755 -- "$config"
    [[ "$(stat -c %u -- "$config")" == 0 ]] || fail "Unexpected config directory owner: $config"
    cat > "$scratch/app/media-catalog" <<'LAUNCHER'
#!/usr/bin/env bash
set -euo pipefail
[[ "$(id -un)" == media-vault ]] || {
    printf 'Run as the media-vault application user.\n' >&2
    exit 1
}
export HOME=/var/lib/media-vault MEDIA_VAULT_CONFIG_DIR=/etc/media-vault
exec /usr/bin/python3.12 -I -B -c '
import sys
sys.path.insert(0, "/opt/media-vault/lib")
from media_toolkit.catalog import cli
cli(prog_name="media-catalog")
' "$@"
LAUNCHER
    chmod 0755 "$scratch/app/media-catalog"
    printf '%s\n' "$digest" > "$scratch/app/.bundle-sha256"
    mv -T -- "$scratch/app" "$app"
}

uninstall_bundle() {
    lock_installation
    if [[ -e "$app" || -L "$app" ]]; then
        managed_installation || fail "Unmanaged installation path: $app"
        rm -rf -- "$app"
    fi
}

case "${1:-}" in
    build) build_bundle ;;
    install) install_bundle ;;
    uninstall) uninstall_bundle ;;
    *) fail 'Expected build, install, or uninstall.' ;;
esac
