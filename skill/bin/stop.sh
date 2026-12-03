#!/bin/sh
# 文字起こしを止める。SIGINT を送ると、認識中の発話を確定させてから終了する。
if pkill -INT -x meeting-listen; then
    echo "文字起こしを止めました"
else
    echo "文字起こしは動いていません"
fi
