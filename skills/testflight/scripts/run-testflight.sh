#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage:
  run-testflight.sh --env-file /path/to/.testflight.env [--sync] [--build-number N] [--dry-run]
EOF
}

expand_local_path() {
    local value="${1:-}"
    if [[ -z "$value" ]]; then
        printf '%s\n' ""
    elif [[ "$value" == "~" ]]; then
        printf '%s\n' "$HOME"
    elif [[ "$value" == ~/* ]]; then
        printf '%s\n' "$HOME/${value#~/}"
    else
        printf '%s\n' "$value"
    fi
}

emit_export() {
    local key="$1"
    local value="$2"
    if [[ -n "$value" ]]; then
        printf 'export %s=%q\n' "$key" "$value"
    fi
}

copy_local_sync() {
    local source_dir="$1"
    local dest_dir="$2"
    mkdir -p "$dest_dir"

    if [[ -n "${TF_SYNC_FILES:-}" ]]; then
        local item
        for item in ${TF_SYNC_FILES}; do
            mkdir -p "$dest_dir/$(dirname "$item")"
            cp -R "$source_dir/$item" "$dest_dir/$item"
        done
    else
        cp -R "$source_dir"/. "$dest_dir"/
    fi
}

sync_remote_tar() {
    local host="$1"
    local source_dir="$2"
    local raw_dest="$3"

    if [[ -n "${TF_SYNC_FILES:-}" ]]; then
        (
            cd "$source_dir"
            tar -cf - ${TF_SYNC_FILES}
        ) | ssh "$host" bash -s -- "$raw_dest" <<'EOF'
set -euo pipefail
expand_path() {
    local value="${1:-}"
    if [[ "$value" == "~" ]]; then
        printf '%s\n' "$HOME"
    elif [[ "$value" == ~/* ]]; then
        printf '%s\n' "$HOME/${value#~/}"
    else
        printf '%s\n' "$value"
    fi
}
dest="$(expand_path "$1")"
mkdir -p "$dest"
tar -xf - -C "$dest"
EOF
    else
        tar -cf - -C "$source_dir" . | ssh "$host" bash -s -- "$raw_dest" <<'EOF'
set -euo pipefail
expand_path() {
    local value="${1:-}"
    if [[ "$value" == "~" ]]; then
        printf '%s\n' "$HOME"
    elif [[ "$value" == ~/* ]]; then
        printf '%s\n' "$HOME/${value#~/}"
    else
        printf '%s\n' "$value"
    fi
}
dest="$(expand_path "$1")"
mkdir -p "$dest"
tar -xf - -C "$dest"
EOF
    fi
}

ENV_FILE=""
BUILD_NUMBER=""
SYNC=0
DRY_RUN=0

while (($#)); do
    case "$1" in
        --env-file)
            ENV_FILE="${2:-}"
            shift 2
            ;;
        --build-number)
            BUILD_NUMBER="${2:-}"
            shift 2
            ;;
        --sync)
            SYNC=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ -z "$ENV_FILE" ]]; then
    echo "error: --env-file is required" >&2
    exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
    echo "error: env file not found: $ENV_FILE" >&2
    exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

MAC_HOST="${TF_MAC_HOST:-local}"
PROJECT_DIR_RAW="${TF_PROJECT_DIR:-}"
DEPLOY_SCRIPT="${TF_DEPLOY_SCRIPT:-deploy-testflight.sh}"

if [[ -z "$PROJECT_DIR_RAW" ]]; then
    echo "error: TF_PROJECT_DIR is required" >&2
    exit 1
fi

if ((SYNC)); then
    if [[ -z "${TF_SYNC_SOURCE:-}" || -z "${TF_SYNC_DEST:-}" ]]; then
        echo "error: TF_SYNC_SOURCE and TF_SYNC_DEST are required in sync mode" >&2
        exit 1
    fi
fi

if [[ -z "$MAC_HOST" || "$MAC_HOST" == "local" ]]; then
    PROJECT_DIR="$(expand_local_path "$PROJECT_DIR_RAW")"
    if ((SYNC)); then
        SYNC_SOURCE="$(expand_local_path "${TF_SYNC_SOURCE:-}")"
        SYNC_DEST="$(expand_local_path "${TF_SYNC_DEST:-}")"
        if ((DRY_RUN)); then
            echo "+ sync local files from $SYNC_SOURCE to $SYNC_DEST"
        else
            copy_local_sync "$SYNC_SOURCE" "$SYNC_DEST"
        fi
    fi

    if ((DRY_RUN)); then
        if [[ -n "$BUILD_NUMBER" ]]; then
            echo "+ cd $PROJECT_DIR && ./$DEPLOY_SCRIPT $BUILD_NUMBER"
        else
            echo "+ cd $PROJECT_DIR && ./$DEPLOY_SCRIPT"
        fi
        exit 0
    fi

    (
        cd "$PROJECT_DIR"
        if [[ -n "$BUILD_NUMBER" ]]; then
            "./$DEPLOY_SCRIPT" "$BUILD_NUMBER"
        else
            "./$DEPLOY_SCRIPT"
        fi
    )
    exit 0
fi

if ((SYNC)); then
    SYNC_SOURCE="$(expand_local_path "${TF_SYNC_SOURCE:-}")"
    if ((DRY_RUN)); then
        echo "+ sync remote files from $SYNC_SOURCE to $MAC_HOST:${TF_SYNC_DEST}"
    else
        sync_remote_tar "$MAC_HOST" "$SYNC_SOURCE" "${TF_SYNC_DEST}"
    fi
fi

if ((DRY_RUN)); then
    if [[ -n "$BUILD_NUMBER" ]]; then
        echo "+ ssh $MAC_HOST <run $DEPLOY_SCRIPT in $PROJECT_DIR_RAW with build $BUILD_NUMBER>"
    else
        echo "+ ssh $MAC_HOST <run $DEPLOY_SCRIPT in $PROJECT_DIR_RAW with auto build number>"
    fi
    exit 0
fi

{
    echo "set -euo pipefail"
    emit_export TF_PROJECT_DIR "${TF_PROJECT_DIR:-}"
    emit_export TF_DEPLOY_SCRIPT "${TF_DEPLOY_SCRIPT:-}"
    emit_export TF_SCHEME "${TF_SCHEME:-}"
    emit_export TF_XCODEPROJ "${TF_XCODEPROJ:-}"
    emit_export TF_IOS_DIR "${TF_IOS_DIR:-}"
    emit_export TF_API_KEY "${TF_API_KEY:-}"
    emit_export TF_API_ISSUER "${TF_API_ISSUER:-}"
    emit_export TF_TEAM_ID "${TF_TEAM_ID:-}"
    emit_export TF_KEYCHAIN "${TF_KEYCHAIN:-}"
    emit_export TF_KEYCHAIN_PASS "${TF_KEYCHAIN_PASS:-}"
    cat <<'EOF'
expand_path() {
    local value="${1:-}"
    if [[ "$value" == "~" ]]; then
        printf '%s\n' "$HOME"
    elif [[ "$value" == ~/* ]]; then
        printf '%s\n' "$HOME/${value#~/}"
    else
        printf '%s\n' "$value"
    fi
}
project_dir="$(expand_path "$1")"
deploy_script="$2"
build_number="${3:-}"
cd "$project_dir"
if [[ -n "$build_number" ]]; then
    "./$deploy_script" "$build_number"
else
    "./$deploy_script"
fi
EOF
} | ssh "$MAC_HOST" bash -s -- "$PROJECT_DIR_RAW" "$DEPLOY_SCRIPT" "$BUILD_NUMBER"
