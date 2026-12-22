# 四人动态壁纸

直接打开[离线画廊](index.html)。按左右键换人，空格暂停，O 切换原画，F 进入或退出全屏。可在文件地址后加 `?scene=ganyu&plain=1`。关闭动画后仍能看原画。所有画面均在本地绘制，播放时无需连接素材站。

## 先完成一幅横向插画

每张的第一张参考图来自本工程，用来锁定人物身份和造型。第二张使用高清插画，参考色彩、五官、材质和光线。新构图独立成立，先保留完整空间和动作。参考图不随项目分发。人物设定还见[角色故事](../companions/README.md)和[四人设计](../../docs/characters-design.md)。

| 原画 | 身份底图 | 高清配图所在页 | 12 秒中的主要动作 |
| --- | --- | --- | --- |
| [哥伦比娅 · 月潮回响](columbina.png) | [睁眼版](../companions/columbina.png) | [月色与睁眼参考](https://www.hoyolab.com/article/43294279) | 指尖附近两组水纹交叠。流星先后掠过月侧。保留紫粉色双瞳，三秒和九秒附近短暂眨眼。 |
| [甘雨 · 云海初醒](ganyu.png) | [甘雨](../companions/ganyu.png) | [晨光与头发参考](https://www.hoyolab.com/article/47629504) | 云海中的白鹤振翼。她渐渐入睡，冰花靠近后在约 6.9 秒重新睁眼。 |
| [刻晴 · 灯海剑鸣](keqing.png) | [侧身像](../quick/keqing-side.png) | [紫与金的配色参考](https://www.hoyolab.com/article/47503136) | 近处灯笼升空，灯穗摆动，背景摇曳。高光沿剑锋移动，电弧从刃口分叉。 |
| [纳西妲 · 书页生春](nahida.png) | [主页双人图左侧](../quick/actors.png) | [叶影与眼睛参考](https://www.hoyolab.com/article/22576421) | 书中浮起光点，蝴蝶靠近指尖、收翅、转向飞离。树冠下的斜光和瀑布缓缓移动。 |

源图为 1672×941。图像模型还补画了三张移除特定物体后的背景。仅对蝴蝶、冰花、白鹤和天灯原位做局部羽化替换，保留其他区域的原画。场景缓存只在首次使用时构建。[眼部](eyes.js)按每只眼睛的上下缘绘制，[发梢与飘带](breeze.js)按离根部的距离延迟摆动，[蝴蝶、白鹤和冰花](motif.js)有独立轨迹和局部关节。[主场景](scene.js)使用同一时钟绘制水波、灯笼、电光和景深层。视频与浏览器调用同一绘图入口。

## 检查与导出

在 `workspace/tetris` 下使用模拟器已有的 `@napi-rs/canvas`，可设置 `QXQY_SIMULATOR` 和 `FFMPEG_PATH`。视频导出使用全新目录，避免覆盖已有文件。

```powershell
node tools/wallpaper-check.mjs .scratch/wallpaper-review
node tools/wallpaper-export.mjs .scratch/wallpaper-movies
node tools/wallpaper-export.mjs .scratch/wallpaper-draft columbina --fps=6 --width=836
```

第一条按原生画幅检查不透明度、第 0 秒与第 12 秒相等、跨边界帧差、不同姿势发生变化。第二条按半开区间 [0,12) 导出四段 1672×940、30 fps、360 帧 H.264 视频。最后一条只导出单人的小样。若改动原图，先校准眼睛、发饰、手指和背景补画范围，再做控件拟合。视频文件不随地图注入。

<details>
<summary>生成原画使用的共同要求与各角色补充</summary>

Make a single cinematic 16:9 horizontal edge-to-edge luxury anime desktop wallpaper as an entirely new painted scene. This is an illustration adaptation of the user's project art (first image). Keep that character's recognizable face, silhouette, characteristic clothing and costume motifs. The additional HD art is a visual reference for richness of light, palette, eye details and surface materials only; invent a completely different setting, action and composition, do not reproduce that illustration or any logo. Build a self-contained narrative moment, a collectable key visual, with sweeping diagonals and grand depth. Luminous layered gouache, luminous translucent hair locks with fine tapered flyaways, rich deep colored shadows against directional rimlight, sculpted hands and cloth, brilliant faceted jewel eyes, tight confident line accents at focal points, magical natural atmosphere, delicate hand-painted distant environment and expressive large graphic silhouettes. Controlled value grouping, sharp expressive face including BOTH OPEN eyes and eyelids occupying a substantial part of the frame. Asymmetric composition, medium close cinematic framing, dynamic but serene. Do NOT use the old cutout pose. No letterboxing, no game UI, text, logo, title, watermark, border, signature, collages, decorative panel or other people. Never use chibi proportions. No typographic elements. One illustration.

### columbina

Reimagine the user's open-eyed dark-haired, white-winged Columbina on the RIGHT third, looking tenderly out across a bay. Title mood 'when the rising moon remembers a song'. DO NOT USE A BLINDFOLD. Both exquisite lilac ice-pink glowing eyes open with a soft intelligent look into the viewer, violet to pink irises, silver white lunar reflections inside. Long black plum bangs, fine trailing rose streaks, radiant white feather hair ornaments sweeping back and out to the right. Slightly turning back over her shoulder in the cool night breeze, one delicate hand hangs down so its fingertip skims the reflective surface of a glasslike midnight tide near the horizontal center and makes precise elliptical luminous ripples. White pearl moon ceremonial dress, blue ribbons and gossamer veils drifting like waves. Camera at the surface of the water. LEFT third an enormous luminous detailed waning moon, open water, broken colonnades and submerged pale blue flowers fading into starlight, bright reflected moon-path. Hair trails into the wind behind her to frame the right edge. Ink blue, deep ultramarine, luminous turquoise and ice-white, sparse accents of dusky rose. Visual silence amidst the details. Her face is primary, not the moon. No giant wings on her body.

### ganyu

The subject from image 1 is Ganyu. Story: the wind wakes her amongst the qingxin blossoms high above a sea of clouds at sunrise. Original WIDE landscape, a dreamy and intimate cinematic close-up. Place her on the LEFT with face at 32% of the width, both gradient violet-to-amber eyes open, a slight surprised smile on waking, sky-blue bangs, curving black qilin horns with vermilion bands, brilliant gold bell and red knot worn at the throat and pearl-white and blue cloud-patterned sleeves. Softly resting in grass on her side on a sunlit ridge, she props her cheek up on one dark-gloved hand and looks to the RIGHT at a tiny luminous crystalline blue six-petal snow blossom floating in the breeze, red ribbons of her dress brush through the grasses. Her long powder blue hair streams in layers out across the lower edge. Pale blurred foreground petals, elegant small white flowers, delicate ice-blue frost glinting in warm gold and pink dawn light. On the RIGHT layered distant Liyue mountain spires, one solitary Chinese pavilion on a high rocky outcrop in luminous mist and just two tiny faraway white cranes. A large peach sun filtering through clouds on far right. Iridescent contrast of blue and tangerine, magic hour lens flare, sun striking through hair. No buildings near her, no floating UI, no office scene. Whole image fully painted.

### keqing

Reinvent the confident purple-haired Keqing from image 1 against a vast illuminated festival harbor. Face near the RIGHT third, looking somewhat left, BOTH jewel amethyst eyes open and detailed, vivid flashing confident smile. The instant after a decisive diagonal sword stroke, her body twists naturally away while she looks back at us, one elegantly foreshortened gloved hand firmly gripping the hilt of a single ornate long straight sword across the bottom third toward the left. A line of delicate branching electro arcs curls around the blade and lights the silver edge and the violet silk of her dress. Two swept cat-ear shaped hair BUNS (hair not ears), gold hairpin with flower and diamond pendant, flowing twin tails whipping back in extravagant arcs, dark violet gloves, ivory and purple gold-trimmed ornate dress of user portrait. The blade may be cut off at the left frame edge, but never crosses her face. Sunset into evening, rose-red glow over the busy faraway mountainous Chinese harbor city, golden pinpricks of light, elegant tiered eaves, a few glowing paper sky lanterns lifting into a vast clear violet-blue sky on the LEFT, blurring near foreground roof tiles. Dynamic low-angle film still, warm peach against electric purple, chiaroscuro, wind-blown and wildly alive, full of moving air. No butterfly pose and no extra weapon, no fighting opponent.

### nahida

Adapt ONLY the little white-haired Nahida standing on the left of the user's image 1. The purple person on the right must be completely absent. The subject is the white-haired little forest spirit with long pointed ears, clover-shaped pupils in luminous green eyes, leaf-tipped side ponytail, and a white dress fully covering her body, emerald leaf embroidery and fine golden ornaments. Sweet, innocent, playful, warm smile. She is in a vast ancient forest library, in the upper gallery high among the leafy boughs, in a dappled shaft of early sunlight. Her face near the LEFT third and large, windswept hair. She is leaning over an ancient open storybook with gold-edged parchment, watching a tiny magic mint green butterfly emerge from the paper and take wing towards a group of flying illuminated leaves at center-right. One small hand steadying the book and the other with a finger extended towards the butterfly. Ethereal trails of luminous calligraphic leaf shapes, no actual legible text. Frame the bottom with the book and out of focus white gardenias. A magical jungle city with domed libraries perched among great trees, hanging bridges, delicate waterfalls, an enormous distant arch, and warm sunlit mist in deep cascading depth on the right. Striking interplay of dark petrol-green shadows and glowing lime, pale turquoise, ivory and honey. Grand fantasy vista and intimate moment of discovery. A painterly cinematic scene of wonder; NO extra character, no swing, no chibi proportions.

</details>
