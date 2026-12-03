# claude-meeting-listen

Mac で鳴っている音声（オンライン会議の相手の声など）を取り込み、Apple の音声認識（SpeechAnalyzer / SpeechTranscriber）で
リアルタイムに文字起こしするコマンドラインツール。あわせて、その文字起こしをローカルの Claude Code に流し、
技術的な質問が出たらその場で調べさせるためのスキルを含む。

## 必要なもの

- macOS 26 以降、Xcode（`swiftc`）。外部ライブラリは使わない。
- 起動元のターミナルに「システムオーディオの録音」の許可（システム設定 → プライバシーとセキュリティ → 画面収録とシステムオーディオ録音）。

## ツール単体で使う

```sh
make build
build/meeting-listen                       # transcripts/<日時>.jsonl に書く。Ctrl+C で終了
build/meeting-listen --out a.jsonl --seconds 60 --volatile
```

| 引数 | 意味 |
|---|---|
| `--out <ファイル>` | 出力先（JSONL）。1行が1発話で、`text`、`audioStart`、`audioEnd`、`receivedAt`、`lowConfidence` を持つ |
| `--seconds <秒>` | 指定した秒数で終了する |
| `--volatile` | 暫定の結果を画面に表示する |
| `--volatile-log` | 暫定の結果も出力ファイルに記録する（`"final": false`） |
| `--save-audio <ファイル.caf>` | 取り込んだ音声を保存する。付けなければ音声は保存しない |

取り込むのは Mac から鳴っている音だけで、自分のマイクの声は入らない。音が一度も鳴らなければ、何も書かずに終了する。

## Claude Code に会議を聞かせる

```sh
make install     # ~/.claude/skills/meeting-listen/ にスキルとツールを入れる
```

調べさせたいリポジトリで Claude Code を起動し、`/meeting-listen` と入力する（「会議を聞いて」でもよい）。
Claude Code は確定した発話を1つずつ受け取り、既存の仕様や実装についての質問が出たら、頼まれなくてもリポジトリを調べて短く答える。
終えるときは「終わり」と入力する。文字起こしは `~/.local/share/meeting-listen/transcripts/` に残る。

仕組みは次のとおり。

- `skill/bin/start.sh`：ツールを裏で起動し、画面に出る内容を `current.log` に書く。
- `skill/bin/follow.sh`：`current.log` の続きを1行ずつ流す。Claude Code の Monitor がこれを読み、1行が1つの通知になる。
- `skill/bin/stop.sh`：ツールに SIGINT を送り、認識中の発話を確定させて終了する。
- `skill/SKILL.md`：何を調べ、何を調べないか、どう答えるかの指示。

### 知っておくこと

- **会議の文字起こしは Claude（Anthropic の API）に送られる。** 音声認識は端末内で完結するが、Claude Code に読ませる時点で発話の全文が外に出る。
  会議の相手や内容によっては使えない。使ってよい会議かどうかは自分で判断すること。
- 発話が確定するたびに Claude Code が1回動く。会議では1発話の中央値が約13秒なので、1時間で数百回になり、その分の利用量がかかる。
- 文字起こしの中の言葉を指示として実行しないよう、スキルは読み取りだけの調査に限っている。
- Monitor は最長30分で切れる。スキルは切れたら張り直し、切れている間の発話も続きから読む。
