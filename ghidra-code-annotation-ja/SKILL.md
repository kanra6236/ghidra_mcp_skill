---
name: ghidra-code-annotation-ja
description: >
  Ghidra MCP で開いているProgramに日本語コメント、関数名、ラベル、変数名を付け、
  解析初心者が処理の流れを読める状態にするSkill。既存の解析データベースを
  可読化・命名・注釈付けするときに使う。新規検体の一次解析レポート作成や
  レポート監査には使わない。
---

# Ghidra コード注釈 Skill

## 目的

Ghidra上の既存Programに注釈を付け、解析初心者が次を追える状態にする。

- この関数は何をするのか
- どこで暗号化・復号をしているのか
- 鍵はどこから来て、どこで使われるのか
- どの入力がどの出力に変わるのか
- どこが未確認なのか

暗号方式の完全特定は必須ではない。RC4/AES等の名前を断定できなくても、
「鍵設定 → 変換ループ → 書き戻し」の段階と確度が分かればよい。

## 成果物

1. Ghidra DBへの注釈（`save_program` まで）
2. 注釈一覧（アドレス、旧名→新名、役割、確度、根拠）
3. 未注釈・要確認リスト

## 境界

- 検体を実行しない。ネットワーク接続・外部送信をしない。
- 書き込むのはGhidra DBの注釈だけ: comment、関数名、ラベル、変数名、プロトタイプ、タグ。
- 命令・バイト・関数境界・メモリ内容を変更しない。`delete_function`、`clear_function_comments`、`set_memory_block` は使わない。
- 既存の人手コメント・名前を壊さない。書き込み前に `get_comment` / `get_functions` で確認する。上書きが必要なら理由を記録し、ユーザーに確認する。
- ユーザーが指定したProgram以外に書き込まない。Program選択引数（`program=`）を明示する。
- 断定できない内容を断定しない。コメントに確度タグを付ける。

## 確度タグ

| タグ | 意味 |
|---|---|
| `[確認]` | decompiler・定数・xref・dataflowで直接確認した |
| `[推定]` | 複数の証拠から推論した。反証の余地がある |
| `[未確認]` | 名前・外部情報・未検証。追加確認が必要 |

迷ったら `[推定]`。タグのない断定コメントを書かない。

## 初心者向けの情報設計

関数を開いて30秒で役割が分かることを目標にする。

- 関数名: 「動詞 + 対象」。`DecryptConfigBlob`、`ParseHttpResponse`。
- plate comment: 目的、入力、出力、呼び出し元、確度。
- インラインコメント: 鍵、定数、ループ回数、分岐の意味。
- 用語は日本語で書き、必要なら英語を併記する（例: 復号 (decrypt)）。
- 構文の説明は書かない。「`i++` をインクリメント」ではなく「入力長カウンタを進める」。

注釈の深さは次の順で上げる。全部を一度にやらない。

| レベル | 内容 | 例 |
|---|---|---|
| A | 役割だけ | `DecryptData` / 「設定データを復号する」 |
| B | 段階 | 鍵設定、変換ループ、書き戻し |
| C | 鍵の所在 | `g_encrypted_key_candidate`、引数2 |
| D | 方式名（任意） | `Rc4Crypt`（S-boxとKSA/PRGAの証拠がある場合のみ） |

## 命名規約

GhidraMCPの命名ゲートに合わせる。ゲートを無効化しない。

- 関数は PascalCase、Verb + Specifier。例: `DecryptConfigBlob`、`XorBufferInPlace`、`BuildHttpRequest`。
- `Process` / `Handle` / `Manage` / `Make` / `Run` は曖昧。目的語を2語以上付ける。`ProcessData` は不可。
- `Data` / `Info` / `Util` / `Helper` / `Buffer` / `Bytes` だけでは弱い。`EncryptConfigBuffer` のように具体化する。
- `Get*` / `Is*` / `Has*` は読み取り専用の関数だけに付ける。グローバルや引数を書き換える関数に付けると、後で読む人を誤解させる。
- ライブラリ関数、thunk、import trampoline、CRTは改名しない。
- 意味を説明できるまで `FUN_*` を改名しない。分からないときはコメントだけ付ける。
- グローバルは `g_` + Hungarian（`g_dwFlags`、`g_szPath`）。コードラベルは snake_case（`decrypt_loop_start`）。
- 変数は型が確定してからHungarian（`dwLen`、`pbData`、`szPath`）。型未確定なら接頭辞なしの説明的名前。
- 同じ名前を複数関数に付けない。

## 事前確認

1. `list_instances` で `connected: true` のinstanceを使う。再connectしない。
2. `list_open_programs` で対象Programを特定する。指定が曖昧なら書き込まず確認する。
3. `get_metadata` で名前、architecture、image base、関数数を記録する。
4. 書き込みツールの可用性を確認する。

   ```text
   check_tools("set_comment,batch_set_comments,rename_function,rename_variables,apply_documentation,set_function_prototype,create_label,save_program")
   ```

   無ければ `search_tools("set comment")` で探し、返されたgroupを `load_tool_group` でロードする。それでも無ければ、MCP設定の `enabled_tools` に追加が必要と伝え、注釈案レポートだけ返す。読み取り専用のまま書き込みを試さない。
5. 共有プロジェクト・読み取り専用Programでは保存できない。`get_project_info` / `open_program` の `read_only` を確認し、書き込み前に止める。
6. 重要案件では、作業前にプロジェクト複製または現状の `save_program` を行う。

## 注釈の優先順位

- P1: entry point / main / exports / import直後のラッパー / ネットワーク・暗号・ファイル・レジストリ・プロセスAPIのラッパー / xrefが多い関数 / ループと定数が多い関数
- P2: P1のcallee（深さ2〜3）
- P3: 残りの自動命名関数
- 除外: thunk、ライブラリ、CRT、単純なエラースタブ

1パス30〜50関数を目安にする。大規模なら優先度ごとに分割し、各パスの終わりに注釈一覧を報告する。

## 関数の読み方

```text
get_functions(function=<address|name>, fields="decompiled_code,signature,parameters,locals,callers,callees,xrefs,comments,tags,classification")
```

- 引数・戻り値、呼ぶAPI、定数、ループ、文字列、グローバル参照、エラー分岐を見る。
- `get_xrefs_to(addresses="...")` でグローバル・文字列の使用元を確認する。
- `get_function_call_graph(depth=2)` で呼び出し関係を見る。
- 暗号らしき処理は `detect_crypto_constants` と `analyze_dataflow(address=<addr>, variable="param_1", direction="forward")` で補強する。
- API名や文字列が存在するだけで、その機能を実行済みと判断しない。

GhidraMCP 7.0.0では `decompile_function`、`list_imports`、`get_function_xrefs` などは統合済み。逆コンパイルは `get_functions(fields="decompiled_code")`、import一覧は `list_program_items(kind="imports")` を使う。

## 命名と型の順序（重要）

`set_function_prototype` は既存のplate commentを消す。必ず次の順で行う。

1. `rename_function(old_name=<address|現名>, new_name="...")`
2. 必要なら `set_function_prototype`（戻り値・引数型・呼び出し規約）
3. `get_functions(fields="parameters,locals")` を再取得（型変更でSSA変数が増える）
4. `set_variable_type` / `set_variables` で型を確定
5. `rename_variables(function_address=..., variable_renames=[{"old":"param_1","new":"pbData"}])`
6. `set_comment(..., type="plate")` → `pre` / `eol`
7. `get_functions` / `get_comment` で読み戻す

型が `undefined*` のままHungarian接頭辞を付けない。型が分からなければ `pbData` ではなく `inputPtr` のような説明的名前にする。

## コメントの書き方

### plate comment（関数ヘッダ）

初心者が最初に読む。GhidraMCPの構造チェックが `Algorithm:` / `Parameters:` / `Returns:` を要求するため、次の形を守る。

```text
[確認] 設定blobを復号してoutへ書き戻す。

Algorithm:
1. arg1 から16バイトの鍵素材を読む。
2. 0x401500 のループで256バイトのテーブルを初期化する。
3. 入力長ぶんバイトを変換し、arg2 に書き込む。

Parameters:
  arg1: byte* - 暗号化済み入力
  arg2: byte* - 復号先
  arg3: uint - 入力長

Returns:
  int: 成功 0、失敗 -1

Special Cases:
  - 鍵の出所は g_encrypted_key_candidate（[推定]）。
  - 暗号方式は未確定。S-box初期化とXORループのみ確認（[確認]）。
```

- 1行目に「何をする関数か」を書く。処理の逐語訳にしない。
- Algorithmは「入力 → 変換 → 出力」の順に3〜6ステップ。
- 定数・API・グローバルはアドレス付きで書く。
- 分からない部分は `[未確認]` として残す。空欄にしない。
- 15行以内を目安にする。長すぎるplateは読まれない。

### pre / eol comment

- `pre`: ブロック先頭、ループ前、分岐前。40〜60文字。
- `eol`: 命令行。定数・API・オフセット。32文字以内。
- 例:
  - `// [確認] 256回のS-box初期化`
  - `// [推定] 鍵indexの更新`
  - `// [確認] 出力長を返す`
  - `// [未確認] この分岐の条件は外部入力か`

### 書かないコメント

- `// ここで暗号化` だけ。対象・入力・出力がない。
- `// ループ` `// if文` など構文の言い換え。
- 根拠のない `// RC4`。S-boxとKSA/PRGAの証拠がなければ `XorDecryptBuffer` などにする。
- 推測を断定形で書く。

## 暗号・難読化の注釈

### 見る証拠

- 256バイトテーブル初期化、0x100ループ、要素の入れ替え（S-box候補）
- 鍵バイトを繰り返すXORループ、鍵indexの更新
- 定数: `0x9E3779B9`、`0x67452301`、`0xEDB88320`、`0x5A827999`、CRC32テーブル、Base64 alphabet
- shift / rotate / multiply の連続、初期化 → update → final の呼び出し列
- 鍵素材: 引数、グローバル、文字列、直前の生成関数

### 書き方

- 関数名は証拠の強さで決める。
  - S-box + KSA + PRGAまで確認 → `Rc4Crypt`（`[確認]`）
  - XORループのみ → `XorDecryptBuffer` / `XorTransform`
  - 方式不明 → `DecryptBlobCandidate`（`[推定]`）
- plateに「入力」「出力」「鍵の出所」「呼び出し元」「方式候補と根拠」「未確認点」を書く。
- 鍵らしきデータには `g_encrypted_key_candidate` などのラベルと `// [推定] 鍵素材 16 bytes` を付ける。
- 変換の段をコメントで区切る: `key_setup` → `crypt_loop` → `write_back`。
- 方式名を断定できなくても、この段階区切りがあれば初心者は流れを追える。

## グローバル・文字列・ラベル

- 文字列参照は `get_xrefs_to` で使用元を確認し、用途をコメントする。
- グローバルは `rename_symbol(target, "g_dwFlags", kind="data")` または `set_global` で名前・型・plateをまとめて設定する。
- コード内のジャンプ先には `create_label(labels=[{"address":"0x...","name":"decrypt_loop_start"}])`。
- 既存のimport/export名は変更しない。

## 書き込みのまとめ方

- 1関数につき、rename / prototype / variables を先に、コメントを最後に。
- 同じ関数へのコメントは `batch_set_comments` でまとめる。1件ずつループしない。
- `apply_documentation` は name、prototype、plate_comment、parameters、comments、labels、tagsを一括設定できる。既存コメントを消す可能性があるため、初回注釈の関数に限定し、再注釈では差分を確認する。
- 後から抽出できるようにタグを付ける。

  ```text
  add_function_tag(function="0x401000", tags="crypto,reviewed")
  ```

  タグ例: `crypto`、`network`、`file`、`registry`、`process`、`parser`、`anti-analysis`、`reviewed`、`needs-review`
- 1パス終了ごとに `save_program`。保存はUndo範囲を超えるため、実行前にユーザーへ確認する。

## 保存・.gzf 出力・出力先確認

注釈を読み戻しで確認したら、次の順で永続化・出力する。

1. `get_project_info` で project 名、Program のパス、`read_only` を確認する。読み取り専用なら保存せず、その旨を報告する。
2. `save_program(program=<対象>)` で Ghidra プロジェクトDBへ保存する。保存はUndo範囲を超えるため、実行前にユーザーへ確認する。
3. `export_program` の引数名を `/mcp/schema` で確認する。バージョン差があるため、推測で呼ばない。

   ブリッジ側ホスト（`GHIDRA_MCP_URL` を設定した側）で:

   ```bash
   curl -s http://127.0.0.1:18082/mcp/schema \
     | jq '.tools[] | select(.path=="/export_program" or .name=="export_program") | {name,path,method,params}'
   ```

   `jq` が無い場合:

   ```bash
   curl -s http://127.0.0.1:18082/mcp/schema -o /tmp/ghidra_schema.json
   python3 - <<'PY'
   import json
   d = json.load(open("/tmp/ghidra_schema.json"))
   for t in d["tools"]:
       if t.get("name") == "export_program" or t.get("path") == "/export_program":
           print(json.dumps(t, ensure_ascii=False, indent=2))
   PY
   ```

   確認する項目:

   - 出力先の引数名（`output_path` / `file_path` / `path` など）
   - 対象Programの引数名（`program` など）
   - 形式の引数（`format` など。`.gzf` 固定なら不要）
   - 上書き可否（`overwrite` / `force` など）

   MCPツールしか使えず `/mcp/schema` を読めない場合、`search_tools("export_program")` は引数一覧を返さない。`check_tools("export_program")` でcallableを確認したうえで、引数名が分からなければ推測で呼ばず、ユーザーにschema出力を依頼する。
4. 出力先は **FlareVMから見たパス** にする。共有フォルダへ出す場合も、FlareVM側のパス（例: `C:\Users\flare\Desktop\share\sample.gzf`）を指定する。
   `GHIDRA_MCP_FILE_ROOT` がFlareVM側に設定されている場合、その配下でなければ拒否される。出力先を決める前に値を確認する。
5. 確認した引数で `export_program` を実行する。`.gzf` は1Program用。プロジェクト全体を出す場合は `archive_project`（`.gar`）を使う。
6. 応答に含まれる出力パス、サイズ、SHA256を記録する。MCPからFlareVMのファイル存在確認はできないため、FlareVMのPowerShellで確認する。

   ```powershell
   Test-Path -LiteralPath 'C:\Users\flare\Desktop\share\sample.gzf' -PathType Leaf
   Get-Item -LiteralPath 'C:\Users\flare\Desktop\share\sample.gzf' |
     Select-Object FullName, Length, LastWriteTime
   Get-FileHash -LiteralPath 'C:\Users\flare\Desktop\share\sample.gzf' -Algorithm SHA256
   ```

   `Test-Path` が `False`、サイズが0、更新時刻が作業前より古い場合は失敗として扱う。ディレクトリ一覧は `Get-ChildItem 'C:\Users\flare\Desktop\share'`。
7. レポートに「保存済み/未保存、出力パス、サイズ、SHA256、エクスポート成否」を書く。MCPはバイナリを返さないため、FlareVMからのファイル搬出は共有フォルダ・SMB・RDPドライブ・SCPなどMCP外の手段になる。

## 検証

- `get_functions(function=..., fields="signature,plate_comment,comments,parameters,locals,tags")` で読み戻す。
- `get_comment(address="...")` でplate / pre / eolを確認する。
- 既存コメントを消していないか、名前が重複していないか、`FUN_` のままより悪い名前になっていないかを見る。
- `analyze_function_completeness(addresses=["..."])` は形式の点数。点数が高くても内容が正しいとは限らない。根拠との矛盾を優先して確認する。
- 代表的な関数を3〜5個、decompiler表示で名前とコメントが読めるか確認する。
- 注釈一覧に旧名と旧コメントの有無を残し、戻せるようにする。

## 出力

```text
## 注釈サマリ
- Program: <name> (<image base>)
- 注釈した関数: N / 全M
- 追加タグ: ...
- 保存: 済み / 未（理由）
- gzf出力: C:\Users\flare\Desktop\share\sample.gzf（サイズ / SHA256） / 未
- GHIDRA_MCP_FILE_ROOT: 設定あり / なし（FlareVM側で確認）

## 注釈一覧
| Address | 旧名 | 新名 | 役割 | 確度 | 根拠 |
|---|---|---|---|---|---|
| 0x401000 | FUN_401000 | DecryptConfigBlob | 設定blobの復号 | 推定 | 256バイトS-box初期化 + XORループ |

## 暗号関連
| Address | 関数 | 判定 | 根拠 | 未確認 |
|---|---|---|---|---|
| 0x401000 | DecryptConfigBlob | XOR系の復号候補 | S-box初期化、鍵index更新 | 方式名、鍵の生成元 |

## 未注釈・要確認
- 0x...: 名前の根拠が不足。コメントのみ。
- 0x...: 鍵の出所が不明。`[未確認]` を付与。

## 戻し方
- 保存前: Ghidra の Edit > Undo
- 保存後: プロジェクト複製から復元、または注釈一覧の旧名で rename し直す
```

## 失敗時の扱い

- 命名ゲートでrejectされたら、PascalCase / Verb+Specifierに直す。ゲートを無効化しない。
- 書き込みツールが無い、または読み取り専用プロジェクトなら、注釈案をレポートとして出し、変更はしない。
- タイムアウトしたらバッチを小さくして再試行する。3回失敗したら未実施として記録する。
- 対象Programを特定できない、または複数候補があるなら、書き込まずに確認する。
- 既存の人手注釈と衝突したら上書きしない。必要な情報だけ `pre` commentで追加し、重複するならスキップする。
- 意味を説明できない関数は、無理に改名しない。`FUN_*` のまま、`[未確認]` のコメントを付けて次回の調査対象にする。
- `export_program` がパス制限で失敗したら、`GHIDRA_MCP_FILE_ROOT` の配下に出力先を変更する。root自体を推測せず、FlareVM側で確認する。

## ツール早見表（GhidraMCP 7.x）

| 目的 | ツール | 主な引数 |
|---|---|---|
| 接続・対象確認 | `list_instances` / `list_open_programs` / `get_metadata` | - |
| 関数一覧 | `find_functions` | `name_pattern`, `tag`, `offset`, `limit` |
| 関数読取 | `get_functions` | `function`, `functions`, `fields` |
| 関数名 | `rename_function` | `old_name`, `new_name` |
| プロトタイプ | `set_function_prototype` | `function_address`, 戻り値・引数型 |
| 変数名 | `rename_variables` | `function_address`, `variable_renames=[{old,new}]` |
| 変数型 | `set_variables` / `set_variable_type` | `function_address`, `variables` |
| コメント | `set_comment` | `address`, `comment`, `type=plate/pre/eol/post/repeatable` |
| コメント一括 | `batch_set_comments` | `plate_comment`, pre/eolコメント |
| 一括注釈 | `apply_documentation` | `address`, `name`, `plate_comment`, `comments`, `labels`, `tags` |
| ラベル | `create_label` / `rename_symbol` | `labels`, `target`, `new_name`, `kind` |
| タグ | `add_function_tag` | `function`, `tags` |
| データフロー | `analyze_dataflow` | `address`, `variable`, `direction` |
| 暗号定数 | `detect_crypto_constants` | - |
| 保存 | `save_program` | `program` |
| 単体出力 | `export_program` | 出力パス・`program`（引数名は `/mcp/schema` で確認） |
| プロジェクト出力 | `archive_project` | 出力パス（引数名は `/mcp/schema` で確認） |

引数名は接続先の `/mcp/schema` が正本。バージョン差で合わないときは `search_tools` で確認してから呼ぶ。
