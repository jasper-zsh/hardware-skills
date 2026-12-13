#!/usr/bin/env bash
# Bootstrap hardware-skills on a workstation or fresh machine and mount all
# managed hardware skills globally via scripts/install.sh.
#
# Copy this file to <hardware-project>/scripts/init-skills.sh.

set -euo pipefail

DEFAULT_LOCAL_DIR="/Volumes/DataSSD/Users/jasper/Codes/hardware-skills"
DEFAULT_SHARE_DIR="${HOME}/.local/share/hardware-skills"
DEFAULT_REPO_URL="https://github.com/jasper-zsh/hardware-skills.git"

DO_UPDATE=0
DRY_RUN=0
INSTALL_ARGS=()

usage() {
  cat <<'EOF'
Usage: scripts/init-skills.sh [options]

Options:
  --update            If hardware-skills already exists and has a clean git working
                      tree, run `git pull --ff-only` before installing.
  --claude            Forward `--claude` to install.sh (also symlink ~/.claude/skills/).
  --skip-sync         Forward `--skip-sync` to install.sh (skip upstream sync).
  --replace-managed   Forward `--replace-managed` to install.sh (backup & replace
                      existing targets for managed skill names).
  --dry-run           Print resolved paths and planned commands without modifying files.
  -h, --help          Show this help.

Environment variables:
  HARDWARE_SKILLS_DIR   Explicit local checkout path (overrides auto-detection).
  HARDWARE_SKILLS_REPO  Git URL to clone when no local checkout exists
                        (default: https://github.com/jasper-zsh/hardware-skills.git).
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --update)
      DO_UPDATE=1
      ;;
    --claude|--skip-sync|--replace-managed)
      INSTALL_ARGS+=("$1")
      ;;
    --dry-run)
      DRY_RUN=1
      INSTALL_ARGS+=("--dry-run")
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "[init-skills] Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

resolve_skills_dir() {
  if [ -n "${HARDWARE_SKILLS_DIR:-}" ]; then
    printf '%s\n' "${HARDWARE_SKILLS_DIR}"
    return 0
  fi
  if [ -d "${DEFAULT_LOCAL_DIR}" ] && [ -f "${DEFAULT_LOCAL_DIR}/scripts/install.sh" ]; then
    printf '%s\n' "${DEFAULT_LOCAL_DIR}"
    return 0
  fi
  if [ -d "${DEFAULT_SHARE_DIR}" ] && [ -f "${DEFAULT_SHARE_DIR}/scripts/install.sh" ]; then
    printf '%s\n' "${DEFAULT_SHARE_DIR}"
    return 0
  fi
  printf '%s\n' "${DEFAULT_SHARE_DIR}"
}

SKILLS_DIR="$(resolve_skills_dir)"
REPO_URL="${HARDWARE_SKILLS_REPO:-${DEFAULT_REPO_URL}}"

if [ -d "${SKILLS_DIR}/.git" ] && [ -f "${SKILLS_DIR}/scripts/install.sh" ]; then
  echo "[init-skills] Reusing local hardware-skills at: ${SKILLS_DIR}"
  if [ "${DO_UPDATE}" -eq 1 ]; then
    if [ -z "$(git -C "${SKILLS_DIR}" status --porcelain)" ]; then
      if [ "${DRY_RUN}" -eq 1 ]; then
        echo "[init-skills] [dry-run] Would run: git -C '${SKILLS_DIR}' pull --ff-only"
      else
        echo "[init-skills] Working tree is clean; pulling latest changes..."
        git -C "${SKILLS_DIR}" pull --ff-only
      fi
    else
      echo "[init-skills] Working tree is dirty at ${SKILLS_DIR}; skipping git pull --ff-only." >&2
    fi
  fi
elif [ -e "${SKILLS_DIR}" ]; then
  echo "[init-skills] Path exists but is not a valid hardware-skills checkout: ${SKILLS_DIR}" >&2
  echo "[init-skills] Set HARDWARE_SKILLS_DIR to another path or inspect the existing directory." >&2
  exit 1
else
  if [ "${DRY_RUN}" -eq 1 ]; then
    echo "[init-skills] [dry-run] Would clone ${REPO_URL} into ${SKILLS_DIR}"
    echo "[init-skills] [dry-run] Would run: bash '${SKILLS_DIR}/scripts/install.sh' ${INSTALL_ARGS[*]:-}"
    exit 0
  fi
  echo "[init-skills] Cloning ${REPO_URL} into ${SKILLS_DIR}..."
  mkdir -p "$(dirname "${SKILLS_DIR}")"
  git clone "${REPO_URL}" "${SKILLS_DIR}"
fi

if [ ! -f "${SKILLS_DIR}/scripts/install.sh" ]; then
  echo "[init-skills] Missing installer: ${SKILLS_DIR}/scripts/install.sh" >&2
  exit 1
fi

echo "[init-skills] Running ${SKILLS_DIR}/scripts/install.sh ${INSTALL_ARGS[*]:-}"
if [ "${#INSTALL_ARGS[@]}" -gt 0 ]; then
  bash "${SKILLS_DIR}/scripts/install.sh" "${INSTALL_ARGS[@]}"
else
  bash "${SKILLS_DIR}/scripts/install.sh"
fi
