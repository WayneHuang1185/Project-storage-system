#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

LLAMA_BIN_DIR="${LLAMA_BIN_DIR:-$ROOT_DIR/llama.cpp/build/bin}"
LLAMA_CLI="${LLAMA_CLI:-$LLAMA_BIN_DIR/llama-cli}"
LLAMA_BENCH="${LLAMA_BENCH:-$LLAMA_BIN_DIR/llama-bench}"
LLAMA_SERVER="${LLAMA_SERVER:-$LLAMA_BIN_DIR/llama-server}"

MODE="generate"
MODEL="$ROOT_DIR/models/gemma-4-E4B/gemma-4-E4B-it-UD-Q4_K_XL.gguf"
PROMPT="請用繁體中文簡短回答：llama.cpp 是什麼？"
PROMPT_SET=0
PROMPT_FILE=""
PREDICT="128"
CTX_SIZE="4096"
THREADS="${LLAMA_THREADS:-$(nproc 2>/dev/null || echo 4)}"
GPU_LAYERS="${LLAMA_GPU_LAYERS:-auto}"
GPU_LAYERS_SET=0
TEMP="0.7"
TOP_P="0.9"
SEED="-1"
HOST="127.0.0.1"
PORT="8080"
BENCH_PROMPT_TOKENS="512"
DRY_RUN=0
EXTRA_ARGS=()

usage() {
  cat <<'USAGE'
Usage:
  scripts/llama-test.sh [mode] [options] [-- extra llama.cpp args...]

Modes:
  generate              Run one prompt with llama-cli. Default.
  chat                  Start llama-cli conversation mode.
  bench                 Run llama-bench for throughput testing.
  server                Start llama-server.
  list                  List local .gguf models under ./models.

Common options:
  -m, --model PATH      GGUF model path. Default: models/gemma4-26B.gguf
  -p, --prompt TEXT     Prompt text for generate/chat single turn.
  -f, --file PATH       Prompt file.
  -n, --predict N       Tokens to generate. Default: 128
  -c, --ctx-size N      Context size. Default: 4096
  -t, --threads N       CPU threads. Default: nproc
  -ngl, --gpu-layers N  GPU layers: auto/all/number for cli/server; number for bench.
  --temp N              Temperature. Default: 0.7
  --top-p N             Top-p. Default: 0.9
  --seed N              Random seed. Default: -1
  --host ADDR           Server host. Default: 127.0.0.1
  --port N              Server port. Default: 8080
  --bench-prompt N      Prompt tokens for bench mode. Default: 512
  --progress            Accepted for compatibility. Bench mode always shows progress.
  --bin-dir PATH        llama.cpp build bin dir. Default: llama.cpp/build/bin
  --dry-run             Print command without running it.
  -h, --help            Show this help.

Examples:
  scripts/llama-test.sh
  scripts/llama-test.sh -p "用三句話介紹台灣夜市"
  scripts/llama-test.sh chat
  scripts/llama-test.sh bench -m models/llama-3.2-1b-instruct-q4_k_m.gguf -n 64
  scripts/llama-test.sh server -c 8192 --port 8081
  scripts/llama-test.sh -- --flash-attn on --no-warmup

Environment overrides:
  LLAMA_BIN_DIR, LLAMA_CLI, LLAMA_BENCH, LLAMA_SERVER, LLAMA_THREADS,
  LLAMA_GPU_LAYERS
USAGE
}

die() {
  printf 'Error: %s\n' "$*" >&2
  exit 1
}

resolve_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
  else
    printf '%s\n' "$ROOT_DIR/$path"
  fi
}

print_cmd() {
  printf '+'
  printf ' %q' "$@"
  printf '\n'
}

run_cmd() {
  print_cmd "$@"
  if [[ "$DRY_RUN" -eq 0 ]]; then
    exec "$@"
  fi
}

if [[ $# -gt 0 ]]; then
  case "$1" in
    generate|chat|bench|server|list)
      MODE="$1"
      shift
      ;;
  esac
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -m|--model)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      MODEL="$(resolve_path "$2")"
      shift 2
      ;;
    -p|--prompt)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      PROMPT="$2"
      PROMPT_SET=1
      shift 2
      ;;
    -f|--file)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      PROMPT_FILE="$(resolve_path "$2")"
      PROMPT_SET=1
      shift 2
      ;;
    -n|--predict|--n-predict)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      PREDICT="$2"
      shift 2
      ;;
    -c|--ctx-size)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      CTX_SIZE="$2"
      shift 2
      ;;
    -t|--threads)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      THREADS="$2"
      shift 2
      ;;
    -ngl|--gpu-layers|--n-gpu-layers)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      GPU_LAYERS="$2"
      GPU_LAYERS_SET=1
      shift 2
      ;;
    --temp|--temperature)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      TEMP="$2"
      shift 2
      ;;
    --top-p)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      TOP_P="$2"
      shift 2
      ;;
    --seed)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      SEED="$2"
      shift 2
      ;;
    --host)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      HOST="$2"
      shift 2
      ;;
    --port)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      PORT="$2"
      shift 2
      ;;
    --bench-prompt)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      BENCH_PROMPT_TOKENS="$2"
      shift 2
      ;;
    --progress)
      shift
      ;;
    --bin-dir)
      [[ $# -ge 2 ]] || die "$1 requires a value"
      LLAMA_BIN_DIR="$(resolve_path "$2")"
      LLAMA_CLI="$LLAMA_BIN_DIR/llama-cli"
      LLAMA_BENCH="$LLAMA_BIN_DIR/llama-bench"
      LLAMA_SERVER="$LLAMA_BIN_DIR/llama-server"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --)
      shift
      EXTRA_ARGS+=("$@")
      break
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

if [[ "$MODE" == "list" ]]; then
  find "$ROOT_DIR/models" -type f -name '*.gguf' -printf '%p\n' | sort
  exit 0
fi

[[ -f "$MODEL" ]] || die "model not found: $MODEL"

case "$MODE" in
  generate)
    [[ -x "$LLAMA_CLI" ]] || die "llama-cli not executable: $LLAMA_CLI"
    cmd=("$LLAMA_CLI" -m "$MODEL" -c "$CTX_SIZE" -n "$PREDICT" -t "$THREADS" -ngl "$GPU_LAYERS" --temp "$TEMP" --top-p "$TOP_P" --seed "$SEED" --single-turn)
    if [[ -n "$PROMPT_FILE" ]]; then
      [[ -f "$PROMPT_FILE" ]] || die "prompt file not found: $PROMPT_FILE"
      cmd+=(-f "$PROMPT_FILE")
    else
      cmd+=(-p "$PROMPT")
    fi
    cmd+=("${EXTRA_ARGS[@]}")
    run_cmd "${cmd[@]}"
    ;;
  chat)
    [[ -x "$LLAMA_CLI" ]] || die "llama-cli not executable: $LLAMA_CLI"
    cmd=("$LLAMA_CLI" -m "$MODEL" -c "$CTX_SIZE" -n "$PREDICT" -t "$THREADS" -ngl "$GPU_LAYERS" --temp "$TEMP" --top-p "$TOP_P" --seed "$SEED" --conversation --multiline-input)
    if [[ -n "$PROMPT_FILE" ]]; then
      [[ -f "$PROMPT_FILE" ]] || die "prompt file not found: $PROMPT_FILE"
      cmd+=(-f "$PROMPT_FILE" --single-turn)
    elif [[ "$PROMPT_SET" -eq 1 ]]; then
      cmd+=(-p "$PROMPT" --single-turn)
    fi
    cmd+=("${EXTRA_ARGS[@]}")
    run_cmd "${cmd[@]}"
    ;;
  bench)
    [[ -x "$LLAMA_BENCH" ]] || die "llama-bench not executable: $LLAMA_BENCH"
    cmd=("$LLAMA_BENCH" -m "$MODEL" -t "$THREADS" -p "$BENCH_PROMPT_TOKENS" -n "$PREDICT" --progress)
    if [[ "$GPU_LAYERS_SET" -eq 1 || "${LLAMA_GPU_LAYERS:-}" != "" ]]; then
      [[ "$GPU_LAYERS" =~ ^[0-9]+([,-][0-9]+)*$ ]] || die "bench mode requires numeric --gpu-layers, got: $GPU_LAYERS"
      cmd+=(-ngl "$GPU_LAYERS")
    fi
    cmd+=("${EXTRA_ARGS[@]}")
    run_cmd "${cmd[@]}"
    ;;
  server)
    [[ -x "$LLAMA_SERVER" ]] || die "llama-server not executable: $LLAMA_SERVER"
    cmd=("$LLAMA_SERVER" -m "$MODEL" -c "$CTX_SIZE" -t "$THREADS" -ngl "$GPU_LAYERS" --host "$HOST" --port "$PORT")
    cmd+=("${EXTRA_ARGS[@]}")
    run_cmd "${cmd[@]}"
    ;;
  *)
    die "unsupported mode: $MODE"
    ;;
esac
