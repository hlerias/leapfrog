#!/usr/bin/env bash
# Leapfrog Labs — see https://leapfrog.lerias.org — MIT licensed
#
# Invoice Workflow demo — one command, everything configured.
# Clone the repo, run this, and it will: make a Python env, install Ollama if
# needed, pull a small local model, and run the invoice workflow end to end.
# No API key, no cost. Re-running is fast — each step is skipped if already done.
set -euo pipefail
cd "$(dirname "$0")"

# Model is chosen to match the hardware further below (GPU -> 3B, CPU-only ->
# 1.5B). Pin one explicitly to skip the auto-pick:  LLM_MODEL=qwen2.5:7b ./run.sh
GPU_MODEL="qwen2.5:3b"      # ~2 GB — a GPU handles it comfortably
CPU_MODEL="qwen2.5:1.5b"    # ~1 GB — CPU-only: ~2x faster, still reads invoices well
OLLAMA_URL="http://localhost:11434"
# Where a VM finds a model running on its host (VirtualBox NAT: host = 10.0.2.2).
# Override for other setups:  LEAPFROG_HOST_URL=http://192.168.1.10:11434 ./run.sh
HOST_URLS="${LEAPFROG_HOST_URL:-http://10.0.2.2:11434}"
WINDOWS_ONELINER="irm https://raw.githubusercontent.com/hlerias/leapfrog/main/setup-windows.ps1 | iex"

say() { printf "\n\033[1;36m==>\033[0m %s\n" "$*"; }

# True only for a GPU Ollama can actually use for inference. This box, for
# example, has an Intel iGPU + an old AMD dGPU but neither is usable — so we
# deliberately do NOT look at lspci, only at real acceleration stacks.
_has_usable_gpu() {
  # NVIDIA / CUDA
  if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L 2>/dev/null | grep -qi 'GPU'; then
    return 0
  fi
  # Apple Silicon (Metal)
  if [ "$(uname -s)" = "Darwin" ] && [ "$(uname -m)" = "arm64" ]; then
    return 0
  fi
  # AMD ROCm — only if the ROCm stack is actually installed and sees a GPU
  if [ -e /dev/kfd ] && command -v rocminfo >/dev/null 2>&1 \
     && rocminfo 2>/dev/null | grep -q 'Device Type:.*GPU'; then
    return 0
  fi
  return 1
}

printf "\033[2m%s\033[0m\n" "────────────────────────────────────────────────────────────"
printf "  \033[1;96mLeapfrog Labs\033[0m \033[2m·\033[0m \033[1mInvoice Workflow\033[0m\n"
printf "  \033[2m%s\033[0m\n" "The book is the why. This is where you build."
printf "  \033[2m%s\033[0m\n" "https://leapfrog.lerias.org"
printf "\033[2m%s\033[0m\n" "────────────────────────────────────────────────────────────"

# 1. Python environment — reuse the repo root venv if present, else local ----
say "Setting up the Python environment"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ -f "$REPO_ROOT/venv/bin/activate" ]; then
  # shellcheck disable=SC1091
  source "$REPO_ROOT/venv/bin/activate"
  echo "    reusing repo venv at $REPO_ROOT/venv"
elif [ -f "$REPO_ROOT/.venv/bin/activate" ]; then
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.venv/bin/activate"
  echo "    reusing repo venv at $REPO_ROOT/.venv"
else
  python3 -m venv .venv
  # shellcheck disable=SC1091
  source .venv/bin/activate
  pip install -r requirements.txt
fi
# ensure demo deps are present without hitting PyPI if already satisfied
python3 -c "import requests" 2>/dev/null || pip install -r requirements.txt

# 1b. Find where the model should run ----------------------------------------
# Best first: a GPU in this machine; else a model already running on the host
# computer (that is how a VM gets the host's graphics card); else this CPU.
_api_up() { curl -fsS --max-time 3 "$1/api/version" >/dev/null 2>&1; }

# Normalise a model tag the way ollama stores it ("qwen2.5" -> "qwen2.5:latest").
_tag() { case "$1" in *:*) echo "$1" ;; *) echo "$1:latest" ;; esac; }

_has_model() {   # _has_model URL TAG
  curl -fsS --max-time 5 "$1/api/tags" 2>/dev/null \
    | python3 -c 'import sys,json; t=sys.argv[1]; sys.exit(0 if any(m.get("name")==t for m in json.load(sys.stdin).get("models",[])) else 1)' "$(_tag "$2")"
}

# Download a model on a (possibly remote) Ollama through its API, with progress.
_pull_via_api() {   # _pull_via_api URL TAG
  curl -fsSN --max-time 3600 "$1/api/pull" -d "{\"model\":\"$2\"}" | python3 -c '
import sys, json
for line in sys.stdin:
    try: m = json.loads(line)
    except ValueError: continue
    if "error" in m: print("\n    " + m["error"]); sys.exit(1)
    done, total = m.get("completed"), m.get("total")
    if total: print("\r    %s  %3d%%" % (m.get("status","")[:40].ljust(40), 100*(done or 0)//total), end="", flush=True)
print()'
}

# Load the model once and ask Ollama where it put it. Prints a % on the GPU.
_gpu_percent() {   # _gpu_percent URL TAG
  curl -fsS --max-time 600 "$1/api/generate" \
    -d "{\"model\":\"$2\",\"prompt\":\"Say OK.\",\"stream\":false,\"options\":{\"num_predict\":2}}" >/dev/null 2>&1 || { echo -1; return; }
  curl -fsS --max-time 5 "$1/api/ps" 2>/dev/null | python3 -c '
import sys, json
t = sys.argv[1]
for m in json.load(sys.stdin).get("models", []):
    if m.get("name") == t and m.get("size"):
        print(round(100 * m.get("size_vram", 0) / m["size"])); break
else: print(-1)' "$(_tag "$2")" 2>/dev/null || echo -1
}

PLACEMENT_PCT=-1   # set by _report_placement: % of the model on the GPU, -1 = unknown
_report_placement() {   # _report_placement URL TAG WHERE
  say "Checking where the model runs (the first load can take a minute)"
  local pct; pct="$(_gpu_percent "$1" "$2")"
  PLACEMENT_PCT="$pct"
  if [ "$pct" -ge 90 ] 2>/dev/null; then
    printf "    \033[32m✓ on the graphics card of %s (%s%% GPU) — fast\033[0m\n" "$3" "$pct"
  elif [ "$pct" -gt 0 ] 2>/dev/null; then
    printf "    \033[33m~ partly on the graphics card of %s (%s%% GPU), the rest on its CPU\033[0m\n" "$3" "$pct"
  elif [ "$pct" = "0" ]; then
    echo "    on the CPU of $3 — works, just slower"
  else
    echo "    (couldn't tell — the model didn't answer a quick test; carrying on)"
  fi
}

_virt="$(systemd-detect-virt --vm 2>/dev/null || true)"
_in_wsl() { grep -qi microsoft /proc/version 2>/dev/null; }
# Look for a model on the host when asked to, or when in a VM (WSL is handled
# like a normal machine: it sees the GPU itself and shares localhost with Windows).
_look_on_host() {
  [ -n "${LEAPFROG_HOST_URL:-}" ] && return 0
  _in_wsl && return 1
  [ -n "$_virt" ] && [ "$_virt" != "none" ]
}

_gpu_help_box() {
  printf "\n\033[1;33m┌─ Your graphics card is outside this VM ──────────────────────┐\033[0m\n"
  printf "\033[33m│\033[0m  A virtual machine can't use the computer's graphics card, so\n"
  printf "\033[33m│\033[0m  here the model would run on the CPU: it works, but slowly.\n"
  printf "\033[33m│\033[0m  To use the graphics card, run the model on Windows instead:\n"
  printf "\033[33m│\033[0m\n"
  printf "\033[33m│\033[0m   1. On Windows, open \033[1mPowerShell\033[0m (Start menu, type PowerShell)\n"
  printf "\033[33m│\033[0m   2. Paste this line and press Enter:\n"
  printf "\033[33m│\033[0m        \033[1m%s\033[0m\n" "$WINDOWS_ONELINER"
  printf "\033[33m│\033[0m   3. When it asks where you run the labs, choose \033[1m1 (my VM)\033[0m.\n"
  printf "\033[33m│\033[0m      It will ask you to shut this VM down once — that's expected.\n"
  printf "\033[33m│\033[0m   4. Start the VM again and run \033[1m./run.sh\033[0m — it finds the model.\n"
  printf "\033[33m│\033[0m\n"
  printf "\033[33m│\033[0m  (Copy-paste between the VM and Windows: VM menu Devices >\n"
  printf "\033[33m│\033[0m   Shared Clipboard > Bidirectional.)\n"
  printf "\033[1;33m└──────────────────────────────────────────────────────────────┘\033[0m\n"
}

say "Looking for the best place to run the model"
SERVER=""          # a model server that is NOT on this machine (the host)
if [ -n "${LLM_BASE_URL:-}" ]; then
  echo "    LLM_BASE_URL is set — using your own model server: $LLM_BASE_URL"
  export LLM_API_KEY="${LLM_API_KEY:-ollama}" LLM_MODEL="${LLM_MODEL:-$GPU_MODEL}"
  say "Running the invoice workflow with model '$LLM_MODEL'"
  python invoice_workflow.py "$@"
  exit $?
fi

if _has_usable_gpu; then
  echo "    this machine has a usable GPU — the model will run here"
elif _look_on_host; then
  # In a VM: the host's GPU is only reachable through a model running on the host.
  while :; do
    for u in $HOST_URLS; do
      if _api_up "$u"; then SERVER="$u"; break; fi
    done
    [ -n "$SERVER" ] && break
    echo "    no model found on the host computer (looked at $HOST_URLS)"
    _gpu_help_box
    if [ -t 0 ]; then
      printf "\n  Press \033[1mEnter\033[0m to carry on with the CPU for now, or type \033[1mr\033[0m + Enter to look again: "
      read -r _ans || _ans=""
      case "$_ans" in r|R) say "Looking for the model on the host again"; continue ;; esac
    fi
    break
  done
fi

if [ -n "$SERVER" ]; then
  printf "    \033[32m✓ found a model server on the host computer: %s\033[0m\n" "$SERVER"
  # Use the model the host already has if it is one of ours, else the GPU one.
  if [ -n "${LLM_MODEL:-}" ]; then MODEL="$LLM_MODEL"
  elif _has_model "$SERVER" "$GPU_MODEL"; then MODEL="$GPU_MODEL"
  elif _has_model "$SERVER" "$CPU_MODEL"; then MODEL="$CPU_MODEL"
  else MODEL="$GPU_MODEL"; fi
  if ! _has_model "$SERVER" "$MODEL"; then
    say "Downloading '$MODEL' on the host computer (first time only, ~1-2 GB)"
    _pull_via_api "$SERVER" "$MODEL" || { echo "    download failed — check the host has internet access" >&2; exit 1; }
  fi
  _report_placement "$SERVER" "$MODEL" "the host computer"
  # The host has no usable graphics card: the bigger model would be too slow on
  # its CPU, so switch to the lighter one (unless the user pinned a model).
  if [ "$PLACEMENT_PCT" = "0" ] && [ -z "${LLM_MODEL:-}" ] && [ "$MODEL" = "$GPU_MODEL" ]; then
    MODEL="$CPU_MODEL"
    echo "    switching to the lighter '$MODEL' — much faster on a CPU"
    if ! _has_model "$SERVER" "$MODEL"; then
      say "Downloading '$MODEL' on the host computer (first time only, ~1 GB)"
      _pull_via_api "$SERVER" "$MODEL" || { echo "    download failed — check the host has internet access" >&2; exit 1; }
    fi
    _report_placement "$SERVER" "$MODEL" "the host computer"
  fi
  export LLM_BASE_URL="$SERVER/v1" LLM_API_KEY="${LLM_API_KEY:-ollama}" LLM_MODEL="$MODEL"
  say "Running the invoice workflow with model '$MODEL' on the host computer"
  python invoice_workflow.py "$@"
  exit $?
fi

if [ -n "${LLM_MODEL:-}" ]; then
  MODEL="$LLM_MODEL"
  echo "    using pinned model: $MODEL (LLM_MODEL is set)"
elif _has_usable_gpu; then
  MODEL="$GPU_MODEL"
  echo "    using '$MODEL' on this machine's GPU"
else
  MODEL="$CPU_MODEL"
  echo "    using the lighter '$MODEL' on this machine's CPU (works, just slower)"
fi

# 2. Pick a backend: Ollama if reachable, Hugging Face transformers otherwise -
# Both are local and free. Ollama is faster; transformers works where
# ollama.com is blocked (common on corporate networks).
export PATH="$HOME/.local/bin:$PATH"          # find a prior userspace install

_ollama_reachable() {
  curl -fsS --max-time 5 "https://ollama.com" >/dev/null 2>&1
}

_use_transformers() {   # _use_transformers REASON [script args...]
  local why="$1"; shift
  say "$why — switching to the Hugging Face transformers backend (no server needed)"
  export LLM_BACKEND=transformers
  if ! python -c "import torch, transformers" 2>/dev/null; then
    printf "\n\033[1;33m┌─ Heads up: installing PyTorch ───────────────────────────────┐\033[0m\n"
    printf "\033[33m│\033[0m  The engine that runs the model inside Python. It is \033[1mbig\033[0m\n"
    printf "\033[33m│\033[0m  (1-3 GB) and pip can look frozen while it unpacks. That is\n"
    printf "\033[33m│\033[0m  normal. \033[1mFirst run only.\033[0m\n"
    printf "\033[1;33m└──────────────────────────────────────────────────────────────┘\033[0m\n"
    pip install -r requirements-transformers.txt \
      || { echo "    could not install PyTorch — try: python invoice_workflow.py --offline" >&2; exit 1; }
  fi
  _HF_MODEL="${HF_MODEL:-Qwen/Qwen2.5-0.5B-Instruct}"
  _HF_CACHE="$HOME/.cache/huggingface/hub"
  # only show the download warning if the model isn't cached yet
  if ! find "$_HF_CACHE" -name "*.safetensors" 2>/dev/null | grep -q .; then
    printf "\n\033[1;33m┌─ Heads up: downloading the model ────────────────────────────┐\033[0m\n"
    printf "\033[33m│\033[0m  '%s'\n" "$_HF_MODEL"
    printf "\033[33m│\033[0m  is a \033[1mbig download\033[0m (~500 MB – 1 GB). \033[1mFirst run only\033[0m —\n"
    printf "\033[33m│\033[0m  it can take several minutes on a slow connection.\n"
    printf "\033[33m│\033[0m  Every run after this reuses the cached model and is instant.\n"
    printf "\033[1;33m└──────────────────────────────────────────────────────────────┘\033[0m\n"
  else
    echo "    model: $_HF_MODEL (cached — will be instant)"
  fi
  say "Running the invoice workflow with transformers backend"
  python invoice_workflow.py "$@"
  exit $?
}

# Ollama ships the Linux build as a .tar.zst. Unpacking it needs zstd, which a
# fresh Ubuntu (WSL, minimal installs) often lacks; Python 3.14+ can do it too.
_unzstd_cmd() {
  if command -v zstd >/dev/null 2>&1; then echo zstd
  elif python3 -c "import compression.zstd" 2>/dev/null; then echo python
  else return 1; fi
}

# Download + unpack Ollama into ~/.local, best-effort. Returns non-zero on any
# failure so the caller can switch to transformers instead of aborting. Called
# from an `if`, so set -e is relaxed inside it and a failure won't kill the script.
_install_ollama_linux() {
  local arch="$1" tmp="/tmp/leapfrog-ollama.tar.zst" how ok=1
  how="$(_unzstd_cmd)" || {
    echo "    Can't unpack Ollama: the 'zstd' tool is missing. Install it with:" >&2
    echo "        sudo apt install -y zstd      (then run ./run.sh again)" >&2
    return 1
  }
  mkdir -p "$HOME/.local"
  echo "    Heads up: Ollama is about 1.5 GB — the first time takes a few minutes."
  # Show progress, and give up only if the download stalls (under 1 KB/s for a
  # minute) — never on a fixed time limit, which slow company networks would hit.
  if curl -fL --progress-bar --retry 2 --speed-limit 1024 --speed-time 60 \
       "https://ollama.com/download/ollama-linux-${arch}.tar.zst" -o "$tmp"; then
    echo "    Unpacking (about a minute) ..."
    if [ "$how" = zstd ]; then
      zstd -dc "$tmp" | tar -C "$HOME/.local" -xf - && ok=0
    else
      python3 -c 'import sys, shutil, compression.zstd as z; shutil.copyfileobj(z.open(sys.argv[1]), sys.stdout.buffer)' "$tmp" \
        | tar -C "$HOME/.local" -xf - && ok=0
    fi
  fi
  rm -f "$tmp"
  [ "$ok" -eq 0 ] && [ -x "$HOME/.local/bin/ollama" ]
}

if command -v ollama >/dev/null 2>&1; then
  # already installed — skip the download entirely
  say "Ollama already installed — skipping download"
elif _ollama_reachable; then
  say "Ollama not found — trying to install it into \$HOME/.local (no sudo needed)"
  os="$(uname -s)"; arch="$(uname -m)"
  case "$arch" in x86_64|amd64) arch=amd64 ;; aarch64|arm64) arch=arm64 ;; esac
  if [ "$os" = "Linux" ]; then
    if _install_ollama_linux "$arch"; then
      export PATH="$HOME/.local/bin:$PATH"
      echo "    installed to $HOME/.local/bin/ollama"
    else
      _use_transformers "Ollama could not be installed" "$@"
    fi
  elif [ "$os" = "Darwin" ]; then
    if command -v brew >/dev/null 2>&1; then
      brew install ollama
    else
      echo "    (For the faster Ollama path, install it from https://ollama.com/download and re-run.)" >&2
      _use_transformers "macOS without Homebrew" "$@"
    fi
  fi
else
  _use_transformers "ollama.com is unreachable from this network" "$@"
fi

if ! command -v ollama >/dev/null 2>&1; then
  _use_transformers "Ollama was installed but isn't on the PATH" "$@"
fi

# 3. Ollama running? --------------------------------------------------------
if ! curl -fsS "$OLLAMA_URL/api/tags" >/dev/null 2>&1; then
  say "Starting the Ollama service"
  # nohup + setsid: keep the model server running after this script (and its
  # terminal) ends, so the labs can use it next.
  nohup setsid ollama serve >/tmp/leapfrog-ollama.log 2>&1 &
  for _ in $(seq 1 30); do
    curl -fsS "$OLLAMA_URL/api/tags" >/dev/null 2>&1 && break
    sleep 1
  done
fi

# 4. Model pulled? ----------------------------------------------------------
# Match the EXACT tag, not just the family: llama3.2:1b is a different model
# from llama3.2:latest, and matching only "llama3.2" would wrongly skip the
# pull when a sibling tag is already present (then the API 404s at run time).
# A bare name (no ":tag") is stored by ollama as ":latest", so normalise that.
_want="$MODEL"; case "$_want" in *:*) ;; *) _want="$_want:latest" ;; esac
if ! ollama list 2>/dev/null | awk '{print $1}' | grep -qx "$_want"; then
  printf "\n\033[1;33m┌─ Heads up: downloading the model ────────────────────────────┐\033[0m\n"
  printf "\033[33m│\033[0m  '%s' is a \033[1mbig download\033[0m (~1-2 GB). First run only —\n" "$MODEL"
  printf "\033[33m│\033[0m  it can take a few minutes on a slow connection. Progress below.\n"
  printf "\033[33m│\033[0m  Every run after this reuses it and is instant.\n"
  printf "\033[1;33m└──────────────────────────────────────────────────────────────┘\033[0m\n"
  say "Pulling the model '$MODEL'"
  ollama pull "$MODEL"
fi

_report_placement "$OLLAMA_URL" "$MODEL" "this machine"

# 5. Run the workflow against Ollama ----------------------------------------
export LLM_BASE_URL="$OLLAMA_URL/v1"
export LLM_API_KEY="${LLM_API_KEY:-ollama}"
export LLM_MODEL="$MODEL"
say "Running the invoice workflow with Ollama model '$MODEL'"
python invoice_workflow.py "$@"
