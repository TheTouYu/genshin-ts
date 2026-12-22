# 四人动态壁纸

直接打开[离线画廊](index.html)。按左右键换人，空格暂停，O 切换原画，F 进入或退出全屏。可在文件地址后加 `?scene=ganyu&plain=1`。关闭动画后仍能看原画。所有画面均在本地绘制，播放时无需连接素材站。

## 先完成一幅横向插画

第一张参考图来自本工程，用来锁定人物身份。另附高清插画，分别核对服装、色彩、五官、材质和光线。先让新构图独立成立，保留完整空间和动作。参考图不随项目分发。人物设定还见[角色故事](../companions/README.md)和[四人设计](../../docs/characters-design.md)。

| 原画 | 身份底图 | 高清配图所在页 | 12 秒中的主要动作 |
| --- | --- | --- | --- |
| [哥伦比娅 · 月潮回响](columbina.png) | [项目头像](../quick/avatar-3.png) | [白鸽横版壁纸](https://pbs.twimg.com/media/G-MM_46WIAANipf.jpg?name=orig)和[正面服装近景](https://x.com/columbinaday/status/1990484914232525052) | 月下白鸽振翅，长发向左飘，湖中三朵花各有一圈涟漪。保留紫粉色双瞳，在第 3 秒和第 9 秒附近短暂眨眼。 |
| [甘雨 · 云海初醒](ganyu.png) | [甘雨](../companions/ganyu.png) | [晨光与头发参考](https://www.hoyolab.com/article/47629504) | 云海中的白鹤振翼。她渐渐入睡，冰花靠近后在约 6.9 秒重新睁眼。 |
| [刻晴 · 灯海剑鸣](keqing.png) | [侧身像](../quick/keqing-side.png) | [紫与金的配色参考](https://www.hoyolab.com/article/47503136) | 近处灯笼升空，灯穗摆动，背景摇曳。高光沿剑锋移动，电弧从刃口分叉。 |
| [纳西妲 · 书页生春](nahida.png) | [主页双人图左侧](../quick/actors.png) | [叶影与眼睛参考](https://www.hoyolab.com/article/22576421) | 书中浮起光点，蝴蝶靠近指尖、收翅、转向飞离。树冠下的斜光和瀑布缓缓移动。 |

哥伦比娅需单独检查正面肩颈和领口。旧半身像的服装细节和回头越肩姿势会把圆饰与过高的肩线带进新图。定稿输入依次为项目头像、2560×1440 白鸽壁纸和 2048×2048 正面近景。另用[睁眼立绘](https://www.hoyolab.com/article/43294279)核对瞳色。双肩自然下垂，保留白色交叉带、镂空菱形和两侧酒红发束。胸前无圆形宝石。试装也单画这两组白带，飞鸽远离领口。

源图为 1672×941。图像模型还补画了四张移除特定物体后的背景。仅对白鸽、蝴蝶、冰花、白鹤和天灯原位做局部羽化替换，保留其他区域的原画。场景缓存只在首次使用时构建。[眼部](eyes.js)按每只眼睛的上下缘绘制，[发梢与飘带](breeze.js)按离根部的距离延迟摆动，[蝴蝶、白鸽、白鹤和冰花](motif.js)有独立轨迹和局部关节。[主场景](scene.js)使用同一时钟绘制水波、灯笼、电光和景深层。视频与浏览器调用同一绘图入口。

游戏试装按[复用入口](../../docs/REUSE.md)单独运行。`node tools/wallpaper-stage.mjs --geometry-only` 在临时副本中检查三种画布、六种布局和 12 秒的眼位。正式版本与试装版分别保留自己的眨眼时序。

## 检查与导出

在 `workspace/tetris` 下使用模拟器已有的 `@napi-rs/canvas`，可设置 `QXQY_SIMULATOR` 和 `FFMPEG_PATH`。视频导出使用全新目录，避免覆盖已有文件。

```powershell
node tools/wallpaper-check.mjs .scratch/wallpaper-review
node tools/wallpaper-export.mjs .scratch/wallpaper-movies
node tools/wallpaper-export.mjs .scratch/wallpaper-draft columbina --fps=6 --width=836
```

第一条按原生画幅检查不透明度、第 0 秒与第 12 秒相等、跨边界帧差、不同姿势发生变化。第二条按半开区间 [0,12) 导出四段 1672×940、30 fps、360 帧 H.264 视频。最后一条只导出单人的小样。若改动原图，先校准眼睛、发饰、手指和背景补画范围，再做控件拟合。视频文件不随地图注入。

<details>
<summary>原画提示词</summary>

### 哥伦比娅独立提示词

Make a gorgeous new 16:9 anime desktop wallpaper of the project avatar in image 1, Columbina, WITHOUT any eye mask. Luminous OPEN lilac and pink irises, dewy reflections in both eyes. Use image 2 for her true outfit and moonlight palette, image 3 for exact hair and white neckline. New composition, waist up centered on right third, front facing, calm soft gaze slightly left. Clear graceful neck under the chin, two natural, level, lowered shoulders. Front white crossed straps, open geometric white collar and pale periwinkle feathered silk sleeves. Absolutely NO round ornament, gem, badge, brooch or jewel at her chest. Straight black fringe, plum full flowing long hair and the two short burgundy tresses with X-shaped white bands and hollow clasps, white head wings. Front pose with her arms relaxed down, hands out of frame. Dazzling yet serene face. A small luminous white dove in the air on her left, moonlit lake lined with iridescent blue lilies and ruined marble arcades under an enormous glowing full moon at upper left, distant sparkling stars, pale turquoise wavelets. Intimate wondrous cinematic scene, incredibly rich layered painterly anime detail, hair rimlit, jewel-like stars, dewy cold air, dark ultramarine shadows contrasted with shimmering silver. Full head in frame. No blindfold. No logos, text, borders or signatures.

### 甘雨、刻晴与纳西妲的共同要求

Make a single cinematic 16:9 horizontal edge-to-edge luxury anime desktop wallpaper as an entirely new painted scene. This is an illustration adaptation of the user's project art (first image). Keep that character's recognizable face, silhouette, characteristic clothing and costume motifs. The additional HD art is a visual reference for richness of light, palette, eye details and surface materials only; invent a completely different setting, action and composition, do not reproduce that illustration or any logo. Build a self-contained narrative moment, a collectable key visual, with sweeping diagonals and grand depth. Luminous layered gouache, luminous translucent hair locks with fine tapered flyaways, rich deep colored shadows against directional rimlight, sculpted hands and cloth, brilliant faceted jewel eyes, tight confident line accents at focal points, magical natural atmosphere, delicate hand-painted distant environment and expressive large graphic silhouettes. Controlled value grouping, sharp expressive face including BOTH OPEN eyes and eyelids occupying a substantial part of the frame. Asymmetric composition, medium close cinematic framing, dynamic but serene. Do NOT use the old cutout pose. No letterboxing, no game UI, text, logo, title, watermark, border, signature, collages, decorative panel or other people. Never use chibi proportions. No typographic elements. One illustration.


### ganyu

The subject from image 1 is Ganyu. Story: the wind wakes her amongst the qingxin blossoms high above a sea of clouds at sunrise. Original WIDE landscape, a dreamy and intimate cinematic close-up. Place her on the LEFT with face at 32% of the width, both gradient violet-to-amber eyes open, a slight surprised smile on waking, sky-blue bangs, curving black qilin horns with vermilion bands, brilliant gold bell and red knot worn at the throat and pearl-white and blue cloud-patterned sleeves. Softly resting in grass on her side on a sunlit ridge, she props her cheek up on one dark-gloved hand and looks to the RIGHT at a tiny luminous crystalline blue six-petal snow blossom floating in the breeze, red ribbons of her dress brush through the grasses. Her long powder blue hair streams in layers out across the lower edge. Pale blurred foreground petals, elegant small white flowers, delicate ice-blue frost glinting in warm gold and pink dawn light. On the RIGHT layered distant Liyue mountain spires, one solitary Chinese pavilion on a high rocky outcrop in luminous mist and just two tiny faraway white cranes. A large peach sun filtering through clouds on far right. Iridescent contrast of blue and tangerine, magic hour lens flare, sun striking through hair. No buildings near her, no floating UI, no office scene. Whole image fully painted.

### keqing

Reinvent the confident purple-haired Keqing from image 1 against a vast illuminated festival harbor. Face near the RIGHT third, looking somewhat left, BOTH jewel amethyst eyes open and detailed, vivid flashing confident smile. The instant after a decisive diagonal sword stroke, her body twists naturally away while she looks back at us, one elegantly foreshortened gloved hand firmly gripping the hilt of a single ornate long straight sword across the bottom third toward the left. A line of delicate branching electro arcs curls around the blade and lights the silver edge and the violet silk of her dress. Two swept cat-ear shaped hair BUNS (hair not ears), gold hairpin with flower and diamond pendant, flowing twin tails whipping back in extravagant arcs, dark violet gloves, ivory and purple gold-trimmed ornate dress of user portrait. The blade may be cut off at the left frame edge, but never crosses her face. Sunset into evening, rose-red glow over the busy faraway mountainous Chinese harbor city, golden pinpricks of light, elegant tiered eaves, a few glowing paper sky lanterns lifting into a vast clear violet-blue sky on the LEFT, blurring near foreground roof tiles. Dynamic low-angle film still, warm peach against electric purple, chiaroscuro, wind-blown and wildly alive, full of moving air. No butterfly pose and no extra weapon, no fighting opponent.

### nahida

Adapt ONLY the little white-haired Nahida standing on the left of the user's image 1. The purple person on the right must be completely absent. The subject is the white-haired little forest spirit with long pointed ears, clover-shaped pupils in luminous green eyes, leaf-tipped side ponytail, and a white dress fully covering her body, emerald leaf embroidery and fine golden ornaments. Sweet, innocent, playful, warm smile. She is in a vast ancient forest library, in the upper gallery high among the leafy boughs, in a dappled shaft of early sunlight. Her face near the LEFT third and large, windswept hair. She is leaning over an ancient open storybook with gold-edged parchment, watching a tiny magic mint green butterfly emerge from the paper and take wing towards a group of flying illuminated leaves at center-right. One small hand steadying the book and the other with a finger extended towards the butterfly. Ethereal trails of luminous calligraphic leaf shapes, no actual legible text. Frame the bottom with the book and out of focus white gardenias. A magical jungle city with domed libraries perched among great trees, hanging bridges, delicate waterfalls, an enormous distant arch, and warm sunlit mist in deep cascading depth on the right. Striking interplay of dark petrol-green shadows and glowing lime, pale turquoise, ivory and honey. Grand fantasy vista and intimate moment of discovery. A painterly cinematic scene of wonder; NO extra character, no swing, no chibi proportions.

</details>
