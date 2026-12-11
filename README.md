# 日英翻訳アプリ（試作）

iPhone 16向けの端末内日英翻訳・音声通訳アプリです。2026-11-15に実機へインストールし、モデルを取り込んで日英両方向の短文翻訳を各1例確認しました。音声、通信、性能、翻訳品質の十分な検証は残っており、実用・配布の準備はできていません。要件と受け入れ基準は[HANDOFF.md](HANDOFF.md)を参照してください。

## 現在の機能

- SwiftUIによる入力、日英方向切替、翻訳、コピー、読み上げ、メモリ内会話履歴と消去。
- Apple Speechの端末内認識を必須にした録音と、認識文の編集。録音は開始／停止式です。
- FilesからGGUFを取り込み、ローカルに記録したSHA-256と照合してApplication Supportに保存。バックアップから除外します。
- llama.cppを使う端末内推論。各翻訳でモデルをロードし、コンテキスト1024、出力上限256、greedy samplingを使用します。長すぎる入力と出力上限到達はエラーにします。特殊トークン風の入力は拒否します。

自作Swiftコードに明示的なネットワーク送信処理はありません。音声認識は `supportsOnDeviceRecognition` を確認し、`requiresOnDeviceRecognition = true` を指定します。依存物やOS機能を含む通信の計測は未実施です。

## ビルドとインストール

Xcode 27.2 (27B52)、iOS deployment target 17.0（暫定）。署名なしの汎用iOS Debugビルドは成功しています。

```sh
xcodebuild -project PLaMoTranslate.xcodeproj -scheme PLaMoTranslate -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath /tmp/plamo-build CODE_SIGNING_ALLOWED=NO build
```

`vendor/llama.cpp/build-apple/llama.xcframework` が必要です。未取得の場合は、ネットワークに接続できるターミナルで `./scripts/build-llama.sh` を実行してください。モデルの取得には `python3 scripts/download-model.py` を使えます。どちらも大容量ファイルやビルド生成物をGitに含めません。

実機ではXcodeでプロジェクトを開き、Signing & CapabilitiesでTeamと適切なBundle Identifierを設定し、iPhoneを実行先に選びます。初回はiPhoneのデベロッパモードと開発用証明書の信頼が必要です。GGUFをiPhoneの「ファイル」へ転送し、アプリの「モデルを取り込む」で選択します。2026-11-15に署名済みインストールとXcodeからの起動を確認しました。CoreSimulatorサービスの接続・バージョンエラーによりシミュレータテストは未実施です。自動テストはまだありません。

## 固定したファイル

- モデル: `models/plamo-3-translate-0.8b-Q4_K_M.gguf`、573,126,848バイト。ローカルSHA-256は `70891ec70dc7ab4205745a38307867c2881b99239f20327927633abfe4bc9ec6`。モデルリポジトリのrevisionと公式APIの期待ハッシュとの独立照合は未記録です。アプリの取込検証はこのローカル値を使用します。
- llama.cpp: b12249、コミット `6122b566b0a93aac37d1c25f107333c39dd96b8a`。XCFrameworkはiOS arm64とiOS Simulator arm64/x86_64を含みます。ローカルでビルドした実機用バイナリのSHA-256は `b3a7471da68496a30e6989dbfc95748e0fd3db3175a60cc82cd53b2c4e765420`、シミュレータ用は `5894cae6dc4b567fac569fa1867c0a34a4540bf585d1e095de8a4990bb74ed4e` です。公式配布バイナリとの照合ではありません。

## 検証結果（2026-11-15）

| 環境 | 入力 | 結果 |
|---|---|---|
| iPhone 16、アプリ | 会議は来週の月曜日に変更されました。 | The meeting has been rescheduled for next Monday. |
| iPhone 16、アプリ | The meeting has been rescheduled for next Monday. | 会議は来週の月曜日に延期されました。 |

結果は利用者の報告によります。2例目は機内モードでの実施を依頼しましたが、機内モードが有効だったこと自体は明示的に確認できていません。通信の計測もしていないため、オフライン動作の合格判定は保留です。各方向1例は動作確認であり品質評価ではありません。「延期」は原文にない方向性を加える可能性があります。

macOSでは同じモデルと固定版llama.cppのRelease `llama-completion` をCPUで実行し、両方向に各1例生成しました。temperature 0、コンテキスト1024、出力上限64、4スレッドでの単発生成処理時間は約106 msと97 msでした。iPhoneの性能値ではありません。macOS環境ではMetalコマンドキューの作成に失敗しました。iPhoneでMetalが実際に使われたかは未確認です。

## テンプレートとライセンス

[公式モデルカード](https://huggingface.co/pfnet/plamo-3-translate-0.8b-GGUF)のPFML3単一対訳形式を手組みしています。公式テンプレートとの網羅的なバイト／トークン比較は未実施です。macOSで組込みJinjaテンプレートを `llama-completion --jinja --single-turn` から試した際、自動パーサ生成がメッセージ構成を理由に例外終了し、原因は未特定です。モデルロード時にはEOS/EOGに関する警告も出ました。公式仕様では2026-11-08に既定の言語切替の説明が変更されています。

モデルカードによれば個人・非商用利用は無料で事前登録不要、商用利用は売上等に応じて登録または契約が必要です。[PLaMo Community License](https://plamo.preferredai.jp/)全文、同梱・再配布・表示条件、llama.cpp等の依存物のライセンスは未確認です。公開・商用配布の可否は判断していません。

## 再開時の優先事項

1. iPhoneの機内モードを明示的に確認し、日英両方向の文章翻訳、音声認識、読み上げ、連続会話を試す。通信経路も計測する。
2. モデルrevisionと公式期待SHA-256、固定版テンプレートとGGUFメタデータを確認し、テンプレート比較・停止条件・特殊文字・長文・キャンセルを検証する。Jinja例外とEOS/EOG警告を調査する。
3. 実機のMetal使用、メモリ、速度、発熱、継続利用を測定し、両方向各20件以上の品質評価を行う。実機の性能実測値はまだありません。
4. 録音中断・経路変更・タイムアウト・権限変更・読み上げ状態、自動翻訳設定、モデル削除等を実装・検証する。
5. ライセンスと配布条件を確認し、残る受け入れ基準を検証する。

## ライセンス

このリポジトリのソースコードとドキュメントは [Apache License 2.0](LICENSE) で公開します。別途取得する PLaMo モデルと llama.cpp には、それぞれのライセンスが適用されます。
