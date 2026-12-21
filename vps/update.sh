#!/usr/bin/env bash
# ============================================================
# Alsina Scholar Updater - versi VPS (Ubuntu/Debian)
# ============================================================
# Pengganti update.ps1 (Windows). Dijalankan oleh systemd timer, 3x sehari.
# Scrape Google Scholar + SINTA -> tulis data.json yang SAMA ke KEDUA repo
# -> commit -> push. Push ke master memicu GitHub Actions deploy Pages.
#
# Pelajaran yang dibawa dari versi Windows (jangan diulang):
#  - jangan taruh clone di folder sementara (/tmp) - bisa dibersihkan;
#  - token dikirim per-perintah push/fetch, tidak disimpan di .git/config;
#  - identitas commit di-set lokal tiap run (clone fresh belum punya);
#  - data.json ditulis tanpa BOM & tanpa newline aneh;
#  - data.json harus valid & citations>0 sebelum boleh di-commit;
#  - fetch pakai refspec eksplisit agar refs/remotes/origin/master tidak basi;
#  - semua kegagalan dicatat eksplisit ke log, tidak ditelan.

set -uo pipefail

BASE="$HOME/alsina"
REPO_MAIN="$BASE/widget-statistic-jurnal"      # hero (iframe atas)
REPO_SIDE="$BASE/alsina-scholar-widget"         # sidebar
LOG="$BASE/update.log"
TOKEN_FILE="$BASE/.ghtoken"

SLUG_MAIN="opin22/widget-statistic-jurnal"
SLUG_SIDE="opin22/alsina-scholar-widget"

mkdir -p "$BASE"

log() {
  printf '%s  %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG"
}

# --- token: dari file, fallback ke env ---
TOKEN=""
if [ -f "$TOKEN_FILE" ]; then
  TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"
fi
if [ -z "$TOKEN" ]; then
  log "FATAL: token GitHub tidak ditemukan di $TOKEN_FILE"
  exit 1
fi

export GIT_TERMINAL_PROMPT=0
export GIT_ASKPASS=/bin/true
export GCM_INTERACTIVE=never

git_auth_url() { printf 'https://x-access-token:%s@github.com/%s.git' "$TOKEN" "$1"; }

# Kesehatan repo: git harus mengenalinya (HEAD & index utuh).
repo_ok() { git -C "$1" rev-parse --git-dir >/dev/null 2>&1; }

ensure_repo() {
  local dir="$1" slug="$2"
  if repo_ok "$dir"; then return 0; fi
  log "repo '$dir' tidak sehat/tidak ada; clone ulang..."
  rm -rf "$dir"
  if ! git clone --quiet "$(git_auth_url "$slug")" "$dir" 2>&1 | tee -a "$LOG"; then
    log "FATAL: clone $slug gagal"
    return 1
  fi
  # jangan simpan token di .git/config
  git -C "$dir" remote set-url origin "https://github.com/$slug.git"
  git -C "$dir" config user.name  opin22
  git -C "$dir" config user.email opin22@users.noreply.github.com
  log "clone $slug selesai (config dibersihkan, identitas disiapkan)"
}

push_repo() {
  local dir="$1" slug="$2" msg="$3"
  local out
  out="$(git -C "$dir" push "$(git_auth_url "$slug")" master 2>&1)"
  local code=$?
  if [ $code -ne 0 ]; then
    log "push GAGAL ($slug): $out"
    return 1
  fi
  log "push OK ($slug): $(printf '%s' "$out" | tail -1)"
  return 0
}

fetch_repo() {
  local dir="$1" slug="$2"
  git -C "$dir" fetch --quiet "$(git_auth_url "$slug")" \
      "master:refs/remotes/origin/master" --force 2>&1 | tee -a "$LOG" >/dev/null
}

# ---------- 0) pastikan kedua repo ada ----------
ensure_repo "$REPO_MAIN" "$SLUG_MAIN" || exit 1
ensure_repo "$REPO_SIDE" "$SLUG_SIDE" || exit 1

# ---------- 1) scrape (dari repo main; data.json == sumber tunggal) ----------
OUT="$(cd "$REPO_MAIN" && python3 scripts/update_data.py 2>&1)"
CODE=$?
log "scrape (exit=$CODE): $(printf '%s' "$OUT" | tr '\n' ' ' | cut -c1-400)"

DATA="$REPO_MAIN/data.json"

# guard: harus JSON valid & citations>0
if ! python3 - "$DATA" <<'PY' 2>/dev/null
import json,sys
d=json.load(open(sys.argv[1]))
assert int(d.get("citations",0))>0
PY
then
  log "FATAL: data.json tidak valid atau citations<=0 - run dihentikan sebelum commit"
  exit 1
fi

# ---------- 2) commit + push repo hero ----------
cd "$REPO_MAIN" || exit 1
git add data.json >/dev/null 2>&1
if [ -n "$(git status --porcelain -- data.json)" ]; then
  git commit -m "update data: $(date '+%Y-%m-%d')" >/dev/null 2>&1 \
    && log "commit hero OK" || log "commit hero GAGAL"
  push_repo "$REPO_MAIN" "$SLUG_MAIN" "hero" || true
else
  log "hero data.json tidak berubah"
fi

# ---------- 3) sinkron angka yang sama ke sidebar ----------
fetch_repo "$REPO_SIDE" "$SLUG_SIDE"
git -C "$REPO_SIDE" reset --hard origin/master >/dev/null 2>&1 || log "sidebar reset GAGAL"
cp "$DATA" "$REPO_SIDE/data.json"
cd "$REPO_SIDE" || exit 1
git add data.json >/dev/null 2>&1
if [ -n "$(git status --porcelain -- data.json)" ]; then
  git commit -m "sync data: $(date '+%Y-%m-%d')" >/dev/null 2>&1 \
    && log "commit sidebar OK" || log "commit sidebar GAGAL"
  push_repo "$REPO_SIDE" "$SLUG_SIDE" "sidebar" || true
else
  log "sidebar sudah sinkron"
fi

log "selesai: citations=$(python3 -c "import json;print(json.load(open('$DATA'))['citations'])")"
