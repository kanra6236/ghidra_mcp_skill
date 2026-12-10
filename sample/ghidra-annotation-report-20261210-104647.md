## 注釈サマリ

- Program: `sample12.exe`（image base `0x140000000`、557関数）
- 注釈した関数: **10 / 557**
- 方針: P1の独自実装（HTTPビーコン、RC4、Base64、ファイル操作、コマンド実行）を優先。残りはCRT・例外処理・セキュリティ・メモリ管理系のため、Skillの除外規則に従い改名していません。
- 既存コメント上書き: **0件**
- 追加タグ: `crypto`, `network`, `parser`, `file`, `process`, `execution`, `anti-analysis`, `host-id`, `reviewed`
- 保存: **済み**（`save_program` 成功、`unsaved_changes=false` を確認）
- 検体実行・外部ネットワーク接続: **なし**
- 対象Program変更: **なし**

### gzf出力

指定先 `C:\Users\analyst\Desktop\share\annotated.gzf` は既に存在したため、`export_program` が上書きを拒否しました（引数に `overwrite` はありません）。既存ファイルを破壊せず、最終版を別名で出力しました。

- 最終出力: `C:\Users\analyst\Desktop\share\annotated_20261210_02.gzf`
- サイズ: **822,574 bytes**
- SHA256: **未取得**（MCP応答にSHA256が含まれず、Ghidraホストのファイルへ直接アクセスできないため）
- 指定名 `annotated.gzf`: **未出力（既存ファイルを保持）**
- 試行残存: `annotated_20261210_01.gzf`（初回版、最終版ではない）
- `GHIDRA_MCP_FILE_ROOT`: **未確認**

FlareVM側での確認コマンド:

```powershell
Test-Path -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_20261210_02.gzf' -PathType Leaf
Get-Item -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_20261210_02.gzf' |
  Select-Object FullName, Length, LastWriteTime
Get-FileHash -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_20261210_02.gzf' -Algorithm SHA256
```

---

## 注釈一覧

| Address | 旧名 | 新名 | 役割 | 確度 | 根拠 |
|---|---|---|---|---|---|
| `0x1400010f0` | `FUN_1400010f0` | `ProcessRc4Buffer` | RC4でバッファをその場で暗号化/復号 | 確認 | 0x100回S-box初期化、KSA、PRGA、XORループ |
| `0x140001310` | `FUN_140001310` | `EncodeBase64Buffer` | バイト列をBase64文字列へ変換 | 確認 | 文字表 `0x14001e5b0`、`=`パディング、NUL終端 |
| `0x140001590` | `FUN_140001590` | `DecodeBase64Buffer` | Base64文字列をバイト列へ復号 | 確認 | 文字表 `0x14001e600`、4文字単位、末尾パディング処理 |
| `0x140001880` | `FUN_140001880` | `ProcessHttpBeaconPayload` | WinINetでHTTP POSTし応答を蓄積 | 確認 | `InternetOpenA/ConnectA/HttpOpenRequestA/SendRequestA/ReadFile`、`/get`・`/submit` |
| `0x140001bb0` | `FUN_140001bb0` | `CalculateVolumeSerialKey` | C: のボリュームシリアルから8バイト鍵を生成 | 確認/推定 | `GetVolumeInformationA("C:\\")`、`"%08X"`。RC4鍵として使用 |
| `0x140001c60` | `FUN_140001c60` | `ReadFileFromPayloadPath` | コマンドpayloadのパスからファイルを読み出す | 確認 | `CreateFileA`、`GetFileSize`、`ReadFile` |
| `0x140001dc0` | `FUN_140001dc0` | `WriteTempFileFromPayload` | payloadを一時ファイルへ書き出し、パスを返す | 確認 | `GetTempPathA`、`GetTempFileNameA`、`WriteFile` |
| `0x140001fa0` | `FUN_140001fa0` | `HandleShellCommandCaptureOutput` | `cmd.exe /c` でコマンド実行し標準出力を回収 | 確認 | `CreatePipe`、`CreateProcessA`、`ReadFile`、`"cmd.exe /c "` |
| `0x1400024c0` | `FUN_1400024c0` | `DispatchBeaconCommand` | 復号済みコマンドのtypeで処理を振り分け | 確認 | type 0〜4の分岐、type 4で終了フラグ設定 |
| `0x1400026f0` | `FUN_1400026f0` | `HandleHttpBeaconLoop` | HTTPビーコン本体。10秒間隔で指令取得・実行 | 確認 | `/get`→Base64復号→RC4復号→dispatch→RC4暗号化→`/submit`、`Sleep(10000)` |

### 追加したグローバル名

| Address | 旧名 | 新名 | 役割 | 確度 |
|---|---|---|---|---|
| `0x140022c90` | `DAT_140022c90` | `g_bBeaconExitRequested` | type 4 の終了指令で1になる終了フラグ | 確認 |

---

## 暗号関連

| Address | 関数 | 判定 | 根拠 | 未確認 |
|---|---|---|---|---|
| `0x1400010f0` | `ProcessRc4Buffer` | RC4暗号化/復号 | 256バイトS-box、KSA、PRGA、XOR | なし（アルゴリズム自体は確認） |
| `0x140001310` | `EncodeBase64Buffer` | 標準Base64エンコード | 文字表と`=`パディング | なし |
| `0x140001590` | `DecodeBase64Buffer` | 標準Base64デコード | 文字表、4文字単位、パディング補正 | 不正文字の厳密検証は未確認 |
| `0x140001bb0` | `CalculateVolumeSerialKey` | ボリュームシリアル由来の8バイト鍵 | `GetVolumeInformationA`＋`"%08X"` | 鍵＝ホスト識別子というサーバ側意味は推定 |
| `0x1400026f0` | `HandleHttpBeaconLoop` | RC4＋Base64のビーコン通信 | `/get`応答を復号、結果を暗号化して`/submit` | 実運用時のC2配置は未確認 |

---

## 未注釈・要確認

- 残り547関数はCRT、例外処理、セキュリティCookie、メモリ管理、thunk、ライブラリ関数が中心です。意味のある独自実装を確認できた10関数のみ注釈しました。関数数を40に合わせるための無理な改名はしていません。
- `DispatchBeaconCommand` の未知typeは、応答長を設定せず成功1を返します。呼び出し側で未初期化長を使う可能性があり、動作上の影響は未確認です。
- type 1（ファイル読出し）とtype 2（一時ファイル作成）のサーバ側意図は、ローカル処理から「持ち出し」「ステージング」と推定していますが、C2実装がないため断定できません。
- C2は文字列上 `127.0.0.1:8000` 固定です。実際の運用でポートフォワード等を使うかは未確認です。
- マルウェアファミリ・キャンペーン名は未確認です。
- 指定先 `annotated.gzf` は既存ファイルのため未上書きです。SHA256もMCPから取得できませんでした。

---

## 戻し方

- 保存後のためGhidraのUndoだけでは戻せない可能性があります。注釈一覧の旧名へ `rename_function` で戻してください。
- グローバルは `g_bBeaconExitRequested` を `DAT_140022c90` に戻せます。
- 既存の `annotated.gzf` は変更していません。最終版は `annotated_20261210_02.gzf` です。