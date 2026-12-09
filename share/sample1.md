# Sample1

## Summary
サーバからダウンロードした`malicious.bat`というバッチファイルを`Software\\Microsoft\\Windows\\CurrentVersion\\Run`に登録し、永続化。ダウンロードに成功した場合はダウンロード先である`C:\Users\analyst\AppData\Roaming\malicious.bat`を実行しにいこうとする。

## 種別
ダウンローダ

## 挙動

### ダウンロード先の指定
ExpandEnvironmentStringsAを用いて`%APPDATA%\\malicious.bat`を展開（任意のユーザ名に対応するため）。

### ダウンロード
URLDownloadToFileAを用いてサーバ（今回はlocalhost）からmalicious.batをダウンロードする。ダウンロード先はExpandEnvironmentStringsAで展開した`C:\Users\analyst\AppData\Roaming`。

### 永続化
RegOpenKeyExA、RegSetValueExAを用いてレジストリにダウンロードしたファイルを登録する。レジストリは`HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Run`なので永続化の処理となる。

### 実行
ダウンロードが成功している場合、ShellExecuteAを用いて実行する。