# 播放验收样片

`playback.mp4` 是本仓库生成的 6 秒测试信号，前 3 秒纯红，后 3 秒纯蓝，单声道 440 Hz 正弦波。仅在 CI 的独立临时目录使用，不加入应用资源和 Release。

复现命令：

```sh
ffmpeg -f lavfi -i 'color=c=red:s=160x90:r=10:d=3' \
  -f lavfi -i 'color=c=blue:s=160x90:r=10:d=3' \
  -f lavfi -i 'sine=frequency=440:sample_rate=48000:duration=6' \
  -filter_complex '[0:v][1:v]concat=n=2:v=1:a=0[v]' -map '[v]' -map 2:a \
  -c:v libx264 -g 10 -pix_fmt yuv420p -c:a aac -b:a 48k \
  -map_metadata -1 -movflags +faststart playback.mp4
```
