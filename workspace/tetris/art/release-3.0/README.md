# 方块大战 3.0 宣传片

听喜欢的歌，和喜欢的她，一起打方块。

| 需要核对的内容 | 查看位置 | 这次的结果 |
| --- | --- | --- |
| 真机画面 | [原截图封面记录](../cover-screenshot/README.md)、[成片封面](方块大战3.0-封面.jpg) | 开场 0–2 秒沿用用户提供的真机截图横版，加 3.0 缎带。封面来自成片 1.05 秒 |
| 角色和对战 | `v10.23`，提交 `a4eabb89`，Lua 指纹 `917fab84` | 模拟器实按，15 帧/秒取样。剪辑使用局部放大、分层和对白，未拍摄真机联机 |
| 成片 | 本目录本机输出 `方块大战3.0-宣传片-1080p.mp4` 与 `方块大战3.0-分享版-720p.mp4` | 36 秒，30 帧/秒，H.264、AAC 双声道。视频和制作中间件留在本机，仓库保存封面与记录 |

## 复剪位置

本轮素材在项目的 `.scratch/promo30-90eb/`。复剪保留整个目录，尤其是帧、场景 JSON、配乐和音效原件。剪辑由 `make.mjs` 控制，混音用 `mix.mjs`。原声为宣传片单独制作，无人声。歌单窗口显示游戏曲目，成片没有播放这些曲目。

| 秒 | 取材和剪辑 |
| --- | --- |
| 2–6 / 26.5–32 | `gap` 取首块教学，按旋转、直落、右移、直落。第 31 帧错位只出现片刻，剪辑定格作包袱，第 59 帧四消。失误时长条会弹回 |
| 6–12.5 | `playlist` 和 `heart` 取选歌及消费心动值前后。通过模拟器存档回包提供满点样本 |
| 12.5–16 | `plate-*` 四组各 65 帧。复用 [companion-reel](../../qxqy/companion-reel.mjs) 的回放，单独绘制客户端已有的 panorama 和 sceneInk 图层 |
| 16–18 / 32–36 | `duo` 沿用首页双盘演示，隐藏前景菜单。导出后检查锁图标及提示文字是否残留 |
| 18–26.5 | [对战回放](../../qxqy/element-duel.mjs) 的操作序列。空中结晶 `air/021`，冻结 `ice/012`，感电接火 `chain/010、034`，绽放和烈绽放 `boom/023、042`。画面由两个客户端产生，房间与转发由回放提供 |

## 复核

从项目目录运行。原片与分享版均完整解码至 1080 帧，未检测到连续 0.2 秒黑屏或 1 秒静帧。另逐秒抽帧检查标题、裁切和对白，试听整段混音。抽帧正好落在转场时需看前后几帧。

```powershell
$encoder = Join-Path $HOME '.dsh/tools/ffmpeg/bin/ffmpeg.exe'
Get-ChildItem -Path art/release-3.0 -Filter '*.mp4' | ForEach-Object {
  & $encoder -hide_banner -nostats -xerror -i $_.FullName -vf 'blackdetect=d=0.2:pix_th=0.02,freezedetect=n=-60dB:d=1.0' -af 'ebur128=peak=true' -f null -
  if ($LASTEXITCODE) { throw $_.Name }
}
```
