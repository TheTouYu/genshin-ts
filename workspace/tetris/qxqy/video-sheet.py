#!/usr/bin/env python3
"""视频抽帧 + 拼板（2026-12-10 真机双端录屏复盘工具，lead 交接资产）。

用法（仓库根）：node scripts/py.mjs workspace/tetris/qxqy/video-sheet.py
输入（默认桌面，可用环境变量 PC_VIDEO / MB_VIDEO 覆盖）：
  PC 录屏  = C:/Users/Administrator/Desktop/pc-duo-try.mp4（原文件 pc端-双人试玩 无扩展名，先复制）
  移动录屏 = C:/Users/Administrator/Desktop/手机端试玩录屏.mp4
输出：workspace/tetris/.gsts/video/{pc,mobile}/f_*.jpg（抽帧）、{pc,mobile}-sheets/sheet_*.jpg（2列×4行拼板，左上 t=Ns）
再看细节：ffmpeg -ss <t> -i <video> -frames:v 1 out.jpg 单帧放大看文字。
"""
import os
import subprocess
import glob
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..'))
OUT = os.path.join(ROOT, 'workspace', 'tetris', '.gsts', 'video')
FFMPEG = os.environ.get('FFMPEG', r'C:/Users/Administrator/.dsh/tools/ffmpeg/bin/ffmpeg.exe')
PC = os.environ.get('PC_VIDEO', r'C:/Users/Administrator/Desktop/pc-duo-try.mp4')
MB = os.environ.get('MB_VIDEO', r'C:/Users/Administrator/Desktop/手机端试玩录屏.mp4')


def extract(video, outdir, every):
    os.makedirs(outdir, exist_ok=True)
    for f in glob.glob(os.path.join(outdir, 'f_*.jpg')):
        os.remove(f)
    subprocess.run([FFMPEG, '-i', video, '-vf', 'fps=1/%d,scale=960:-1' % every,
                    '-q:v', '3', os.path.join(outdir, 'f_%03d.jpg'), '-y'],
                   check=True, capture_output=True)


def sheets(src, outdir, tile_w=800, cols=2, rows=4, interval=2):
    files = sorted(glob.glob(os.path.join(src, 'f_*.jpg')))
    os.makedirs(outdir, exist_ok=True)
    for f in glob.glob(os.path.join(outdir, 'sheet_*.jpg')):
        os.remove(f)
    try:
        font = ImageFont.truetype('C:/Windows/Fonts/consola.ttf', 20)
    except Exception:
        font = ImageFont.load_default()
    for si in range(0, len(files), cols * rows):
        ims = []
        for i, f in enumerate(files[si:si + cols * rows]):
            im = Image.open(f).convert('RGB')
            w, h = im.size
            im = im.resize((tile_w, int(h * tile_w / w)), Image.LANCZOS)
            d = ImageDraw.Draw(im)
            d.rectangle([0, 0, 130, 26], fill=(0, 0, 0))
            d.text((4, 2), 't=%ds' % ((si + i + 1) * interval), fill=(255, 255, 0), font=font)
            ims.append(im)
        th = max(i.size[1] for i in ims)
        sheet = Image.new('RGB', (tile_w * cols, (th + 28) * rows), (20, 20, 20))
        for i, im in enumerate(ims):
            sheet.paste(im, ((i % cols) * tile_w, (i // cols) * (th + 28) + 28))
        sheet.save(os.path.join(outdir, 'sheet_%02d.jpg' % (si // (cols * rows) + 1)), quality=86)


def main():
    extract(PC, os.path.join(OUT, 'pc'), 2)
    extract(MB, os.path.join(OUT, 'mobile'), 2)
    sheets(os.path.join(OUT, 'pc'), os.path.join(OUT, 'pc2-sheets'), interval=2)
    sheets(os.path.join(OUT, 'mobile'), os.path.join(OUT, 'mobile2-sheets'), interval=2)
    print('done ->', OUT)


if __name__ == '__main__':
    main()
