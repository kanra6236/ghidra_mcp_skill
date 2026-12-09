#!/usr/bin/env bash
# GhidraMCP 自動注釈ランチャー
# 使い方: ~/ghidra-annotate.sh --help
set -euo pipefail

SKILL_SRC="$HOME/GhidraMCPAnalysysSkills/ghidra-code-annotation-ja"
SKILL_DST="$HOME/.codex/skills/ghidra-code-annotation-ja"
CONFIG="$HOME/.codex/config.toml"

PROGRAM=""
EXPORT_PATH="${EXPORT_PATH:-C:\\Users\\analyst\\Desktop\\sample\\annotated.gzf}"
MAX_FUNCS="${MAX_FUNCS:-40}"
DRY_RUN=0
LIST_ONLY=0
EXPORT_ONLY=0
MODEL="${MODEL:-}"
CODEX_PROFILE="${CODEX_PROFILE:-ollama-launch}"

usage() {
  cat <<'EOF'
GhidraMCP 自動注釈ランチャー

実行例:
  ~/ghidra-annotate.sh --list
  ~/ghidra-annotate.sh --program sample.exe --export 'C:\Users\flare\Desktop\share\sample.gzf'
  ~/ghidra-annotate.sh --program sample.exe --max 10 --dry-run
  ~/ghidra-annotate.sh                  # 対話式

オプション:
  -p, --program NAME   対象Program名（Ghidraで開いている名前）
  -e, --export PATH    FlareVM側の .gzf 出力先
  -n, --max N          最大注釈関数数（既定 40）
      --profile NAME   Codexプロファイル（既定 ollama-launch）
      --list           Ghidraで開いているProgram一覧を表示して終了
      --export-only    注釈は変更せず、export_programだけを実行
      --dry-run        実行せず、codexに渡すプロンプトとコマンドを表示
  -h, --help           このヘルプ

環境変数:
  GHIDRA_MCP_URL       未設定なら config.toml の値、それも無ければ http://127.0.0.1:18082
  GHIDRA_MCP_AUTH_TOKEN サーバーがBearer認証を使う場合に設定
  EXPORT_PATH / MAX_FUNCS / MODEL / CODEX_PROFILE でも既定値を上書きできます

前提:
  - FlareVM で Ghidra と GhidraMCP プラグインが起動している
  - このLinux側から 127.0.0.1:18082 へSSHトンネル等で到達できる
  - Codex CLI にログイン済み
EOF
}

die() { echo "ERROR: $*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || die "$1 が見つかりません"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--program) PROGRAM="${2:-}"; [[ -n "$PROGRAM" ]] || die "--program に値がありません"; shift 2 ;;
    -e|--export)  EXPORT_PATH="${2:-}"; [[ -n "$EXPORT_PATH" ]] || die "--export に値がありません"; shift 2 ;;
    -n|--max)     MAX_FUNCS="${2:-}"; [[ "$MAX_FUNCS" =~ ^[0-9]+$ ]] || die "--max は整数で指定してください"; shift 2 ;;
    --profile)    CODEX_PROFILE="${2:-}"; [[ -n "$CODEX_PROFILE" ]] || die "--profile に値がありません"; shift 2 ;;
    --list)       LIST_ONLY=1; shift ;;
    --export-only) EXPORT_ONLY=1; shift ;;
    --dry-run)    DRY_RUN=1; shift ;;
    -h|--help)    usage; exit 0 ;;
    *)            die "不明な引数: $1（--help を参照）" ;;
  esac
done

need codex
need python3
need curl

# スキルを ~/.codex/skills へ同期
[[ -f "$SKILL_SRC/SKILL.md" ]] || die "スキルが見つかりません: $SKILL_SRC/SKILL.md"
mkdir -p "$SKILL_DST"
if ! cmp -s "$SKILL_SRC/SKILL.md" "$SKILL_DST/SKILL.md" 2>/dev/null; then
  cp -f "$SKILL_SRC/SKILL.md" "$SKILL_DST/SKILL.md"
  echo "[skill] ghidra-code-annotation-ja を $SKILL_DST に同期しました"
fi

# GhidraMCP URL を config.toml から取得
URL="${GHIDRA_MCP_URL:-}"
if [[ -z "$URL" && -f "$CONFIG" ]]; then
  URL="$(python3 - "$CONFIG" <<'PY'
import sys, tomllib
try:
    with open(sys.argv[1], "rb") as f:
        d = tomllib.load(f)
    print(d.get("mcp_servers", {}).get("ghidra", {}).get("env", {}).get("GHIDRA_MCP_URL", ""))
except Exception:
    print("")
PY
)"
fi
URL="${URL:-http://127.0.0.1:18082}"
URL="${URL%/}"

AUTH=()
if [[ -n "${GHIDRA_MCP_AUTH_TOKEN:-}" ]]; then
  AUTH=(-H "Authorization: Bearer ${GHIDRA_MCP_AUTH_TOKEN}")
fi

connect_hint() {
  cat >&2 <<EOF
GhidraMCP ($URL) に接続できません。次を確認してください。
  - FlareVM で Ghidra と GhidraMCP プラグインが起動しているか
  - このLinux側の 127.0.0.1:18082 へSSHトンネル等で到達できるか
  - サーバーがBearer認証を使う場合、GHIDRA_MCP_AUTH_TOKEN が設定されているか
EOF
}

if [[ $LIST_ONLY -eq 1 ]]; then
  echo "[GhidraMCP] $URL/list_open_programs"
  curl -fsS --max-time 15 "${AUTH[@]}" "$URL/list_open_programs" || { connect_hint; exit 1; }
  echo
  exit 0
fi

# 対話式の不足項目
if [[ -z "$PROGRAM" ]]; then
  read -r -p "対象Program名 (Ghidraで開いている名前): " PROGRAM
  [[ -n "$PROGRAM" ]] || die "Program名が空です"
fi
if [[ $DRY_RUN -eq 0 && -z "${EXPORT_PATH}" ]]; then
  read -r -p "FlareVM側の .gzf 出力先: " EXPORT_PATH
fi

EXPORT_PARAMS="(dry-run のため /mcp/schema は未取得)"
if [[ $DRY_RUN -eq 0 ]]; then
  echo "[1/3] GhidraMCP 接続確認: $URL"
  HEALTH="$(curl -fsS --max-time 8 "$URL/check_connection" 2>/dev/null)" || { connect_hint; exit 1; }
  echo "$HEALTH"
  if ! grep -q '"status"[[:space:]]*:[[:space:]]*"ok"' <<<"$HEALTH"; then
    die "check_connection が ok を返しませんでした: $HEALTH"
  fi

  echo "[2/3] /mcp/schema から export_program の引数を取得"
  SCHEMA_FILE="$(mktemp)"
  trap 'rm -f "$SCHEMA_FILE"' EXIT
  if ! curl -fsS --max-time 15 "${AUTH[@]}" "$URL/mcp/schema" -o "$SCHEMA_FILE"; then
    echo "ERROR: /mcp/schema の取得に失敗しました。" >&2
    echo "Bearer認証が有効な場合は GHIDRA_MCP_AUTH_TOKEN を export してください。" >&2
    exit 1
  fi
  EXPORT_PARAMS="$(python3 - "$SCHEMA_FILE" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    d = json.load(f)
for t in d.get("tools", []):
    if t.get("name") == "export_program" or t.get("path") == "/export_program":
        lines = []
        for p in t.get("params", []):
            bits = [p.get("type", "any")]
            if p.get("required"):
                bits.append("required")
            if "default" in p:
                bits.append("default=" + repr(p["default"]))
            desc = (p.get("description") or "").strip().replace("\n", " ")
            if desc:
                bits.append(desc[:120])
            lines.append(f"- {p['name']} ({', '.join(bits)})")
        print("\n".join(lines) if lines else "(引数なし)")
        break
else:
    print("(export_program が schema に見つかりません。引数名を推測しないこと)")
PY
)"
  echo "$EXPORT_PARAMS"
else
  echo "[dry-run] 接続確認と /mcp/schema 取得をスキップします"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
REPORT="$HOME/ghidra-annotation-report-$STAMP.md"
LOG="$HOME/ghidra-annotation-run-$STAMP.log"

if [[ $EXPORT_ONLY -eq 1 ]]; then
PROMPT="$(cat <<EOF
既存の注釈は変更せず、Ghidra MCP の export_program だけを実行してください。

対象Program: ${PROGRAM}
出力.gzf: ${EXPORT_PATH}
GhidraMCP URL: ${URL}

export_program の引数（/mcp/schema から取得済み）:
${EXPORT_PARAMS}

手順:
1. get_project_info で読み取り専用でないことを確認する。読み取り専用なら停止して報告する。
2. 上記の引数名で export_program を1回実行する。output_dir は既存ディレクトリ、output_name はファイル名として扱う。
3. 成功したら出力パス・サイズ・SHA256を報告する。失敗したらエラー文をそのまま報告し、許可ルートを推測して別パスへ変更しない。

制約:
- rename_function, set_comment, batch_set_comments, save_program は実行しない。
- 検体を実行しない。ネットワーク接続しない。
EOF
)"
else
PROMPT="$(cat <<EOF
\$ghidra-code-annotation-ja を使って、Ghidra MCP の対象Programに日本語コメントと意味のある関数名を付けてください。

対象Program: ${PROGRAM}
最大注釈関数数: ${MAX_FUNCS}
出力.gzf: ${EXPORT_PATH}
GhidraMCP URL: ${URL}

export_program の引数（/mcp/schema から取得済み）:
${EXPORT_PARAMS}

手順:
1. list_open_programs と get_metadata で対象Programを特定する。見つからなければ書き込まず停止し、理由を報告する。
2. check_tools で set_comment, rename_function, save_program, export_program が callable か確認する。
3. 優先度P1から最大${MAX_FUNCS}関数を注釈する。1関数ごとに rename -> prototype -> variables -> plate/pre/eol の順。
4. 各関数は get_functions で読み戻し、既存コメントを消していないことを確認する。
5. 最後に save_program し、上記の引数名で export_program を実行して ${EXPORT_PATH} に .gzf を出力する。
6. 出力パス・サイズ・SHA256・注釈一覧・未確認点を日本語で報告する。

制約:
- 検体を実行しない。ネットワーク接続しない。
- delete_function, clear_function_comments, set_memory_block を使わない。
- 既存の人手コメントを上書きしない。
- 確度タグ [確認]/[推定]/[未確認] を付ける。
- 対象Programを勝手に変えない。
- 引数名が分からないツールは推測で呼ばず、報告に「未実施」と書く。
EOF
)"
fi

PROFILE_ARGS=()
if [[ "$CODEX_PROFILE" == "none" || "$CODEX_PROFILE" == "default" ]]; then
  echo "[codex] プロファイル指定なし（既定の認証設定を使用）"
else
  PROFILE_ARGS=(--profile "$CODEX_PROFILE")
  if [[ ! -f "$HOME/.codex/$CODEX_PROFILE.config.toml" ]]; then
    echo "WARNING: ~/.codex/$CODEX_PROFILE.config.toml が見つかりません。--profile を確認してください。" >&2
  else
    echo "[codex] profile=$CODEX_PROFILE"
  fi
fi

CODEX_CMD=(
  codex exec
  "${PROFILE_ARGS[@]}"
  --skip-git-repo-check
  -C "$HOME"
  -s read-only
  -c 'approval_policy="never"'
  -c 'mcp_servers.ghidra.default_tools_approval_mode="approve"'
  -o "$REPORT"
)
if [[ -n "$MODEL" ]]; then
  CODEX_CMD+=(-m "$MODEL")
fi

if [[ $DRY_RUN -eq 1 ]]; then
  echo
  echo "===== codex exec command ====="
  printf ' %q' "${CODEX_CMD[@]}"
  printf '\n\n'
  echo "===== prompt ====="
  printf '%s\n' "$PROMPT"
  echo "=============================="
  exit 0
fi

echo "[3/3] codex exec を実行（最大${MAX_FUNCS}関数）"
set +e
"${CODEX_CMD[@]}" "$PROMPT" < /dev/null 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}
set -e

echo
if [[ $STATUS -eq 0 ]]; then
  echo "完了: 最終レポート $REPORT"
  echo "実行ログ: $LOG"
else
  echo "codex exec が失敗しました (exit $STATUS)" >&2
  echo "ログ: $LOG" >&2
fi
exit "$STATUS"
