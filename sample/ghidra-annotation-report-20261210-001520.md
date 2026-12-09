## 注釈サマリ

- **Program**: `sample1.exe`（image base `0x140000000`, x86:LE:64, 478関数）
- **今回の注釈**: 18関数（上限40以内）。既存注釈済みの `DownloadPersistAndLaunchMalware` は検証のみで変更なし。
- **内訳**: plate/pre/eol 追加 14関数、既存 plate を保持したままコメント追加 1関数、タグのみ 3関数
- **改名**: 0件（理由は後述。対象の未命名関数はすべて静的リンク CRT 内部処理のため、Skill の「ライブラリ/CRT は改名しない」に従いました）
- **保存**: 済み（`save_program` 成功）
- **タグ追加**: `crt`, `startup`, `malware-path`, `security`, `memory`, `error-handling`, `exception`, `text-conversion`, `loader`, `reviewed`
- **既存注釈の破壊**: なし（`comments_overwritten: 0` を確認。`__scrt_common_main_seh` / `__security_init_cookie` の Library plate は保持）

### `.gzf` 出力

| 項目 | 結果 |
|---|---|
| 指定パス `C:\Users\analyst\Desktop\share\annotated.gzf` | **未実施**（既存ファイルがあり `export_program` が上書き拒否） |
| 最終出力 | `C:\Users\analyst\Desktop\share\annotated_final.gzf` |
| サイズ | **635,427 bytes** |
| SHA256 | **未取得**（理由は「未確認点」参照） |
| 中間出力 | `C:\Users\analyst\Desktop\share\annotated_20261210.gzf`（634,587 bytes、追加2件注釈前） |

指定名で必要な場合は、既存 `annotated.gzf` を削除/リネームしたうえで再エクスポートが必要です（既存ファイルは保護のため上書きしていません）。

---

## 注釈一覧

| Address | 旧名 | 新名 | 役割 | 確度 | 根拠 |
|---|---|---|---|---|---|
| 0x1400013d8 | entry | entry（変更なし） | PEエントリ。Cookie初期化→CRT起動 | 確認 | `CALL 0x1400018cc` / `JMP 0x140001264` |
| 0x140001264 | __scrt_common_main_seh | 同名 | CRT共通起動。main相当を呼ぶ | 確認/推定 | `0x140001365 CALL main`、各preコメント |
| 0x140001000 | DownloadPersistAndLaunchMalware | 変更なし（既存） | ダウンロード→`%APPDATA%`保存→Run永続化→起動 | 確認/未確認 | 既存注釈を読み戻し検証のみ |
| 0x140001b80 | FUN_140001b80 | 変更なし | .NETマネージド実行ファイル判定 | 推定 | PE/COMディレクトリ検査 |
| 0x140001790 | FUN_140001790 | 変更なし | 読み取り専用セクション判定 | 推定 | セクションヘッダ走査 |
| 0x140001160 | __security_check_cookie | 同名 | /GS スタックCookie検証 | 確認 | `DAT_140019000` と比較 |
| 0x1400018cc | __security_init_cookie | 同名 | Cookie初期化（タグのみ） | 確認 | 既存Library plate保持 |
| 0x14000dee0 | FUN_14000dee0 | 変更なし | memset相当のメモリ充填 | 確認(挙動)/推定(memset) | 充填ループ、AVX/SSE |
| 0x14000694c | FUN_14000694c | 変更なし | HeapFree＋errno反映 | 確認 | `HeapFree`/`GetLastError` |
| 0x1400068b4 | FUN_1400068b4 | 変更なし | スレッド別errnoポインタ取得 | 確認/推定 | 取得値+0x20を返す |
| 0x14000243c | FUN_14000243c | 変更なし | PTD取得、失敗時abort | 推定 | `__vcrt_getptd_noexit` |
| 0x140005b0c | FUN_140005b0c | 変更なし | abort/fastfail終了処理 | 推定 | SIGABRT、`int 0x29` |
| 0x140006778 | FUN_140006778 | 変更なし | ロケール/スレッドデータ解放 | 推定/未確認 | `FUN_140006610(NULL,0)` |
| 0x140008314 | FUN_140008314 | 変更なし | WideCharToMultiByteラッパー | 推定 | `WideCharToMultiByte` 呼び出し |
| 0x140001f90 | FUN_140001f90 | 変更なし | C++例外/SEHディスパッチャ | 推定 | `RtlUnwindEx`、ハンドラ表走査 |
| 0x140002604 | FUN_140002604 | 変更なし | api-ms-win-* 遅延ロード解決 | 確認 | `LoadLibraryExW`/`GetProcAddress` |
| 0x140009484 | FUN_140009484 | 変更なし | Cookie難読化付き遅延ロード解決 | 確認/推定 | 回転/XORキャッシュ、同API |
| 0x140001b3c | __scrt_get_show_window_mode | 同名 | 表示モード取得（タグのみ） | 確認 | `GetStartupInfoW` |
| 0x140004f3c | _get_narrow_winmain_command_line | 同名 | コマンドライン解析（タグのみ） | 確認 | 引用符/マルチバイト解析 |

---

## 暗号関連

| 項目 | 判定 | 根拠 |
|---|---|---|
| 暗号処理 | 明確な暗号実装は未確認 | 逆コンパイル上はダウンロード・レジストリ・起動のみ。`detect_crypto_constants` は「Not yet implemented」 |
| XOR/回転処理 | 暗号ではない | `0x140009484` は遅延ロードキャッシュを security cookie で難読化する CRT 実装（推定） |
| 暗号化された設定/鍵 | 未確認 | 本検体には該当する文字列・定数・ループが見当たらない |

`detect_malware_behaviors` は `FUN_140002604` / `FUN_140009484` を defense_evasion と判定しましたが、内容は `api-ms-win-*` を解決する正規の CRT 遅延ロード処理であり、誤検知と判断して注釈に明記しました（[推定]）。

---

## 未実施・未確認点

1. **関数改名は未実施**
   - 未命名の `FUN_*` はすべて静的リンク CRT 内部処理でした。Skill の「ライブラリ関数・CRT は改名しない」に従い、コメントとタグで可読化しました。
   - 唯一のマルウェア固有関数 `DownloadPersistAndLaunchMalware` は既に意味のある名前が付いており、変更していません。

2. **改名候補（未適用・承認後に適用可能）**

| Address | 現名 | 候補名 | 根拠 |
|---|---|---|---|
| 0x14000dee0 | FUN_14000dee0 | FillMemoryBuffer | memset相当 |
| 0x14000694c | FUN_14000694c | FreeHeapBlockWithErrno | HeapFree＋errno |
| 0x1400068b4 | FUN_1400068b4 | GetThreadErrnoPointer | errno領域を返す |
| 0x14000243c | FUN_14000243c | EnsureThreadDataOrAbort | PTD取得/失敗時abort |
| 0x140005b0c | FUN_140005b0c | AbortProcessFastFail | abort/fastfail |
| 0x140006778 | FUN_140006778 | FreeThreadLocaleData | ロケール関連解放（推定） |
| 0x140008314 | FUN_140008314 | ConvertWideCharToMultiByte | APIラッパー |
| 0x140001f90 | FUN_140001f90 | DispatchExceptionHandler | 例外ディスパッチ |
| 0x140001b80 | FUN_140001b80 | IsManagedExecutableImage | .NET判定 |
| 0x140001790 | FUN_140001790 | IsAddressInReadOnlySection | セクション属性判定 |

3. **SHA256 未取得**
   - `export_program` の応答に SHA256 が含まれず、`exec_command` はサンドボックスの loopback 制約で実行不可、`run_script_inline` はクライアントに未公開でした。
   - FlareVM 側で以下を実行してください。

```powershell
Test-Path -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_final.gzf' -PathType Leaf
Get-Item -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_final.gzf' |
  Select-Object FullName, Length, LastWriteTime
Get-FileHash -LiteralPath 'C:\Users\analyst\Desktop\share\annotated_final.gzf' -Algorithm SHA256
```

4. **指定ファイル名 `annotated.gzf` は未作成**
   - 既存ファイルが存在したため、上書き禁止の仕様に従い別名出力としました。
5. **`GHIDRA_MCP_FILE_ROOT` は未確認**（MCP から値を取得するツールなし）。
6. **`FUN_140006778` の実体**（`FUN_140006610`）は未確認のため `[未確認]` を付与。
7. 検体は実行しておらず、外部ネットワーク接続も行っていません。ダウンロード・起動の実挙動は未検証です。

---

## 戻し方

- 関数名は変更していないため、改名の戻し作業は不要です。
- 追加したコメント・タグのみを削除すれば元に戻せます。保存済みのため、必要ならプロジェクト複製から復元してください。
- 追加対象アドレス: `0x1400013d8`, `0x140001264`, `0x140001b80`, `0x140001790`, `0x140001160`, `0x1400018cc`, `0x14000dee0`, `0x14000694c`, `0x1400068b4`, `0x14000243c`, `0x140005b0c`, `0x140006778`, `0x140008314`, `0x140001f90`, `0x140002604`, `0x140009484`, `0x140001b3c`, `0x140004f3c`