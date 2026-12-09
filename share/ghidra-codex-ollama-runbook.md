# Codex CLI × Ollama Cloud × GhidraMCP 構築手順書

Ubuntu の Codex CLI から、FLARE VM の Ghidra GUI で開いたプログラムを読み取る構成です。推論には **Ollama Cloud の deepseek-v4.1-flash:cloud** を使います。手順中の確認には、クラウドに結果を送ってよい自作のテスト用バイナリを使います。

## スタートアップ

構築済みの環境では、次の順で起動します。

1. **FLARE VM**で、GhidraMCP トークンを設定した PowerShell から Ghidra を起動します。CodeBrowser でテスト用バイナリを開いて **Analysis → Auto Analyze** を実行します。GhidraMCP が停止中なら **Tools → GhidraMCP → Start MCP Server** を選びます。
2. **Ubuntu タブ A**で SSH トンネルを開きます。入力するのは FLARE VM の `analyst` の Windows パスワードです。認証後、表示が止まったままならタブを開いておきます。

   ```bash
   ssh -N -o ExitOnForwardFailure=yes \
     -L 127.0.0.1:18082:127.0.0.1:8082 \
     analyst@192.168.200.100
   ```

3. **Ubuntu タブ B**で、トンネルを確認して Codex を起動します。前に作った環境変数の保存ファイルは、通常の Bash タブを開くと `~/.bashrc` から読み込まれます。

   ```bash
   cd ~/ghidra-cloud
   curl --noproxy '*' -fsS --max-time 5 \
     http://127.0.0.1:18082/check_connection
   test -n "${GHIDRA_MCP_AUTH_TOKEN:-}" && echo 'Ghidra token: OK'
   ollama launch codex
   ```

4. モデル選択が表示されたら **`deepseek-v4.1-flash:cloud`** を選びます。Codex で `/mcp` を開き、`ghidra` とツールが表示されることを確認します。次のプロンプトを入力し、確認が出たら今回の呼び出しを許可します。

   > Ghidra MCP の `get_metadata` で開いているテスト用プログラムの名前を取得してください。続いて `find_functions` を `limit=5` で呼び出し、実際に取得した関数名を表示してください。

**完了の目印**は、Ghidra で開いたプログラム名と関数名が実際に返ることです。作業を終えたら、タブ A で **Ctrl+C** を押すと SSH トンネルを閉じられます。

## 構成図

```mermaid
flowchart TB
  subgraph U["Ubuntu VM"]
    C["Codex CLI"]
    O["Ollama サービス"]
    B["GhidraMCP ブリッジ 7.0.0"]
    L["SSH ローカル転送 127.0.0.1:18082"]
    C -->|"Responses API · localhost:11434"| O
    C -->|"MCP · stdio"| B
    B -->|"HTTP · Bearer 認証"| L
  end
  Cloud["Ollama Cloud · deepseek-v4.1-flash"]
  O -->|"HTTPS · クラウド推論"| Cloud
  subgraph W["FLARE VM · 192.168.200.100"]
    S["OpenSSH Server · TCP 22"]
    G["Ghidra 12.1.4 + GhidraMCP 7.0.0"]
    S -->|"転送先 127.0.0.1:8082"| G
  end
  L -->|"SSH · TCP 22"| S
```

| 項目 | この環境の設定 |
|---|---|
| Codex の設定 | `~/.codex/config.toml` |
| Ubuntu 側のトンネル入口 | `127.0.0.1:18082` |
| SSH 接続先 | `analyst@192.168.200.100`、TCP `22` |
| FLARE VM 内の GhidraMCP | `127.0.0.1:8082`、`/check_connection` |
| Ghidra / GhidraMCP | Ghidra `12.1.4` / bethington 版 `7.0.0` |
| モデル | `deepseek-v4.1-flash:cloud` |

FLARE VM の外向きインターネット通信は遮断します。Ubuntu が Ghidra から取得した結果は、Codex が推論の文脈として Ollama Cloud に送信する場合があります。

## 初回構築

### 1. VMware のネットワークと SSH

Ubuntu から FLARE VM とインターネットに到達できる状態を用意します。FLARE VM の IP が異なる場合は、以下の SSH コマンドと受信規則を実際の値に合わせます。Ubuntu から FLARE VM への送信元 IP は次で確認します。

```bash
ip route get 192.168.200.100
```

FLARE VM の管理者 PowerShell で `Get-Service sshd` を実行します。サービスがなければ、Windows のバージョンに対応する **Features on Demand (FoD)** メディアから導入するか、別の PC で公式 Win32-OpenSSH MSI を取得して FLARE VM にコピーします。MSI は OS のアーキテクチャに合わせ、管理者 PowerShell で `msiexec.exe /i "C:\path\to\OpenSSH.msi" ADDLOCAL=Server` を実行します。標準機能を導入する場合は、マウントした FoD メディアの実際のフォルダーを `-Source` に指定します。

```powershell
Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' `
  -Source 'E:\LanguagesAndOptionalFeatures' -LimitAccess
```

インストール後、Windows の SSH 受信を Ubuntu の IP に絞ります。下の入力欄には `ip route get` の `src` に表示された IPv4 アドレスを入力します。

```powershell
$ubuntuIp = Read-Host 'Ubuntu の src IPv4 アドレス'
$ruleName = 'OpenSSH-Server-In-TCP'
if (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) {
    Set-NetFirewallRule -Name $ruleName -Enabled True -LocalAddress 192.168.200.100 -RemoteAddress $ubuntuIp
} else {
    New-NetFirewallRule -Name $ruleName -DisplayName 'OpenSSH from Ubuntu' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 22 -LocalAddress 192.168.200.100 -RemoteAddress $ubuntuIp
}
Start-Service sshd
Get-Service sshd
Get-NetFirewallRule -Name $ruleName | Get-NetFirewallAddressFilter
```

`sshd` の状態が `Running` で、`RemoteAddress` が Ubuntu の IP であることを確認します。既存の TCP 22 許可規則が適用される場合は、そちらも確認します。初回 SSH 接続時は、表示されたフィンガープリントを FLARE VM 側のホスト鍵と照合します。

### 2. FLARE VM に GhidraMCP を入れる

1. **Ghidra 12.1.4** と、そのリリースに対応する JDK を入れます。GhidraMCP 7.0.0 の配布資料では **Java 21 LTS** が指定されています。
2. bethington 版リリースの **`GhidraMCP-7.0.0.zip`** を取得し、Ghidra の **File → Install Extensions → +** から追加します。再起動後、**File → Configure** のプラグイン一覧で GhidraMCP を有効にします。
3. **Edit → Tool Options → GhidraMCP HTTP Server** でポートを **`8082`** に設定します。**Tools → GhidraMCP → Server Status** で実際の待ち受けを確認します。
4. トークンを反映するため、Ghidra を完全に終了します。次を PowerShell で実行し、同じ PowerShell から Ghidra を起動します。パスは実際のものに置き換えます。

   ```powershell
   $token = Read-Host 'GhidraMCP token' -AsSecureString
   $env:GHIDRA_MCP_AUTH_TOKEN = [pscredential]::new('ghidra', $token).GetNetworkCredential().Password
   & 'C:\path\to\ghidra_12.1.4_PUBLIC\ghidraRun.bat'
   ```

5. FLARE VM 内で応答を確認します。`status` が `ok`、`server_kind` が `gui`、`version` が `7.0.0` なら疎通しています。

   ```powershell
   curl.exe --noproxy "*" -fsS http://127.0.0.1:8082/check_connection
   ```

### 3. Ubuntu に Codex CLI、Ollama、ブリッジを入れる

インストール済みの項目は飛ばします。`uv` がなければ、先に公式手順で導入します。

```bash
curl -fsSL https://chatgpt.com/codex/install.sh | sh
curl -fsSL https://ollama.com/install.sh | sh
uv tool install https://github.com/bethington/ghidra-mcp/releases/download/v7.0.0/ghidra_mcp_bridge-7.0.0-py3-none-any.whl
command -v bridge-mcp-ghidra
codex --version
ollama --version
```

Ollama サービスが停止している場合は `sudo systemctl start ollama` で起動します。Ollama アカウントにサインインし、クラウドモデルを選択できるようにします。

```bash
ollama signin
ollama pull deepseek-v4.1-flash:cloud
```

`ollama launch codex` は Ubuntu の Ollama サービスを経由してクラウドモデルを使います。この起動経路の認証は `ollama signin` で行います。`OLLAMA_API_KEY` は Ollama Cloud API を直接呼ぶときのキーです。

### 4. GhidraMCP トークンを Ubuntu で読み込む

FLARE VM の Ghidra 起動時と同じトークンを、Codex を起動する Bash タブに設定します。

```bash
read -rsp 'GhidraMCP token: ' GHIDRA_MCP_AUTH_TOKEN
printf '\n'
export GHIDRA_MCP_AUTH_TOKEN
```

シェルの再起動後も使う場合は、所有者のみアクセス可能な `~/.config/ghidra-cloud/env.sh` に保存し、`~/.bashrc` から読み込みます。以下は、そのファイルに既存の `OLLAMA_API_KEY` などがあれば保持しながら、GhidraMCP トークンの行を更新します。トークンはローカルに平文保存されます。

```bash
(
  set -e
  : "${GHIDRA_MCP_AUTH_TOKEN:?GhidraMCP token is missing}"
  umask 077
  dir="$HOME/.config/ghidra-cloud"
  mkdir -p "$dir"
  chmod 700 "$dir"
  file="$dir/env.sh"
  tmp=$(mktemp "$dir/env.XXXXXX")
  trap 'rm -f -- "$tmp"' EXIT
  if [ -f "$file" ]; then
    sed '/^export GHIDRA_MCP_AUTH_TOKEN=/d' "$file" > "$tmp"
  fi
  printf '\nexport GHIDRA_MCP_AUTH_TOKEN=%q\n' "$GHIDRA_MCP_AUTH_TOKEN" >> "$tmp"
  mv -- "$tmp" "$file"
  line='[ ! -r "$HOME/.config/ghidra-cloud/env.sh" ] || . "$HOME/.config/ghidra-cloud/env.sh"'
  grep -Fxq "$line" "$HOME/.bashrc" ||
    printf '\n%s\n' "$line" >> "$HOME/.bashrc"
)
```

### 5. Codex CLI にブリッジを登録する

`mkdir -p ~/.codex ~/ghidra-cloud` を実行してから、`nano ~/.codex/config.toml` で下の設定を追加します。すでに同名のテーブルがある場合は、そのテーブルを編集します。`command` は `command -v bridge-mcp-ghidra` の出力に合わせます。

```toml
[mcp_servers.ghidra]
command = "/home/ubuntu/.local/bin/bridge-mcp-ghidra"
env_vars = ["GHIDRA_MCP_AUTH_TOKEN"]
enabled_tools = ["get_metadata", "find_functions", "get_functions"]
default_tools_approval_mode = "prompt"

[mcp_servers.ghidra.env]
GHIDRA_MCP_URL = "http://127.0.0.1:18082"
```

Codex はブリッジを stdio で起動します。ブリッジの接続先は Ubuntu のループバック上にある SSH 転送の入口です。トークンは環境変数から渡し、公開する MCP ツールは名前を列挙した読み取り用の３つに絞ります。

### 6. 認証付き読み取りを確認する

「スタートアップ」の手順で SSH トンネルを起動し、Ubuntu タブ B で次を実行します。`200` と実際の関数名が返ることを確認してから、Codex で同じ読み取りを試します。

```bash
curl --noproxy '*' -sS -i --max-time 10 \
  -H "Authorization: Bearer $GHIDRA_MCP_AUTH_TOKEN" \
  'http://127.0.0.1:18082/find_functions?limit=5'

codex mcp list
```

以前の検証用に FLARE VM の `18080` に TCP 転送と受信規則を残している場合は、SSH 経由で動くことを確認した後、その検証用の転送と受信規則を無効化できます。

## よくある詰まりどころ

| 症状 | 確認する箇所 |
|---|---|
| SSH で `Permission denied` | FLARE VM の `analyst` の Windows パスワードを使います。再試行しても失敗する場合は、Windows のイベントビューアーの `OpenSSH/Operational` を確認します。 |
| `18082` に接続できない | Ubuntu タブ A の SSH が認証後も動いているか、FLARE VM の GhidraMCP が `8082` で待ち受けているか確認します。 |
| `/check_connection` は成功するが `/find_functions` は `401` | トンネルは疎通しています。Ghidra 起動時のトークンと Ubuntu タブ B の値が一致するか確認します。 |
| `codex mcp list` で `enabled`、`Auth: Unsupported` と出る | stdio ブリッジの登録状態を示します。実行時のツール公開は Codex の `/mcp`、実動作はテスト用バイナリの関数取得で確認します。 |
| ブリッジのログに `Refusing to auto-connect to non-local URL` | `GHIDRA_MCP_URL` を `http://127.0.0.1:18082` に設定します。 |
| `/health` が `404` | この版の接続確認には `/check_connection` を使います。 |
| Codex 起動後にクラウド認証エラーが出る | Ubuntu の Ollama サービス、`ollama signin`、`deepseek-v4.1-flash:cloud` の選択を確認します。 |

## 公式資料

- [Ollama による Codex CLI の起動](https://docs.ollama.com/integrations/codex)
- [Codex CLI のインストール](https://learn.chatgpt.com/docs/codex/cli)
- [Codex の MCP 設定](https://learn.chatgpt.com/docs/extend/mcp)
- [GhidraMCP の配布リリース](https://github.com/bethington/ghidra-mcp/releases)
- [Windows OpenSSH の導入](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_install_firstuse)
- [Windows OpenSSH のオフライン導入](https://learn.microsoft.com/en-us/troubleshoot/windows-server/system-management-components/cant-install-openssh-features)
- [Win32-OpenSSH の MSI 導入](https://github.com/PowerShell/Win32-OpenSSH/wiki/Install-Win32-OpenSSH-Using-MSI)
- [uv のインストール](https://docs.astral.sh/uv/getting-started/installation/)
