# Director Style Modules

Style overlays used by the main `cinematic-director` skill. Each file is a coherent lens — narrative tendencies, camera grammar, lens kit, lighting, palette, editing rhythm, sound, performance, a machine-readable parameter block, a transferable shot checklist, prompt templates, and a worked example — that overrides defaults in the main workflow when the user asks for an "in the style of X" treatment.

These are **reference modules**, not standalone skills. The host agent never loads them on its own. The main skill pulls exactly one in at Step 4 (Style lens selection) when a style is named.

> Usage rule: these files describe high-level methods only. Do not copy specific shots, lines, characters, plots, or other copyrighted expression from any director's actual films. Use them to inform original work.

## Available styles

| File | Director | Lens in one line |
|---|---|---|
| [01_spielberg.md](01_spielberg.md) | Steven Spielberg 斯皮尔伯格 | Emotional mainstream narrative, family stakes, awe via reaction-before-reveal |
| [02_hitchcock.md](02_hitchcock.md) | Alfred Hitchcock 希区柯克 | Suspense via shared knowledge, voyeurism, mistaken identity, controlled withholding |
| [03_kubrick.md](03_kubrick.md) | Stanley Kubrick 库布里克 | Wide-angle one-point perspective, central symmetry, cold formalism, allegory |
| [04_kurosawa.md](04_kurosawa.md) | Akira Kurosawa 黑泽明 | Epic ensemble, humanism, weather as drama, dynamic action space |
| [05_scorsese.md](05_scorsese.md) | Martin Scorsese 斯科塞斯 | Urban energy, guilt, voice-over, kinetic camera, moral fall |
| [06_fellini.md](06_fellini.md) | Federico Fellini 费里尼 | Dream logic, circus parade, autobiographical fantasy, grotesque tenderness |
| [07_bergman.md](07_bergman.md) | Ingmar Bergman 伯格曼 | Interior psychological drama, face close-ups, existential silence |
| [08_tarkovsky.md](08_tarkovsky.md) | Andrei Tarkovsky 塔可夫斯基 | Poetic time, long takes, water and fire, spiritual search |
| [09_wong_kar_wai.md](09_wong_kar_wai.md) | Wong Kar-wai 王家卫 | Urban loneliness, missed connections, neon, fragmented memory, voice-over |
| [10_nolan.md](10_nolan.md) | Christopher Nolan 诺兰 | High-concept structure, time puzzles, large-format practical spectacle |
| [11_villeneuve.md](11_villeneuve.md) | Denis Villeneuve 维伦纽瓦 | Monumental scale, mist, geometric symmetry, low-rumble silence |
| [12_fincher.md](12_fincher.md) | David Fincher 芬奇 | Surgical control, teal-amber palette, procedural investigation, restrained dread |
| [13_refn.md](13_refn.md) | Nicolas Winding Refn 雷弗恩 | Neon color blocks, symmetric ritual framing, slow gaze, sudden violence |
| [14_bi_gan.md](14_bi_gan.md) | Bi Gan 毕赣 | Misty SW-China small towns, single ultra-long take, dream-memory loops, poetic voice-over |
| [15_zhang_yimou.md](15_zhang_yimou.md) | Zhang Yimou 张艺谋 | Saturated single-color fields, mass choreography as image, folk-ritual iconography |
| [16_hou_hsiao_hsien.md](16_hou_hsiao_hsien.md) | Hou Hsiao-hsien 侯孝贤 | Static distant long take, doorway depth, real-time duration, ellipsis over exposition |
| [17_park_chan_wook.md](17_park_chan_wook.md) | Park Chan-wook 朴赞郁 | Baroque revenge, improbable camera geometry, ironic beauty over cruelty, pattern density |
| [18_malick.md](18_malick.md) | Terrence Malick 泰伦斯·马力克 | Available light, wide wandering handheld at magic hour, whispered voice-over, associative montage |
| [19_michael_mann.md](19_michael_mann.md) | Michael Mann 迈克尔·曼 | Urban night as a cold luminous field, professional competence, loneliness as architecture |
| [20_coen_brothers.md](20_coen_brothers.md) | Coen Brothers 科恩兄弟 | Deadpan geometric dark comedy, wide low-mounted moves, fate as a flat joke |
| [21_chen_kaige.md](21_chen_kaige.md) | Chen Kaige 陈凯歌 | Place the person inside a building with rules, then watch the rules raise or crush him. |
| [22_jia_zhangke.md](22_jia_zhangke.md) | Jia Zhangke 贾樟柯 | The camera stands at eye level on a county-town street and lets the era drive past behind the people. |
| [23_jiang_wen.md](23_jiang_wen.md) | Jiang Wen 姜文 | Push the lens into faces, let them talk over each other, and make the sunlight fiercer as things get more absurd. |
| [24_ang_lee.md](24_ang_lee.md) | Ang Lee 李安 | The camera stands politely in the room, watching someone swallow every word until they cannot. |
| [25_edward_yang.md](25_edward_yang.md) | Edward Yang 杨德昌 | The camera watches like the city itself, calm, as small people miss each other between glass and neon. |
| [26_tsai_ming_liang.md](26_tsai_ming_liang.md) | Tsai Ming-liang 蔡明亮 | The camera does not move at all, watching one body endure time inside an empty space. |
| [27_tsui_hark.md](27_tsui_hark.md) | Tsui Hark 徐克 | The camera hugs the ground and tilts up as bodies and blades fly overhead through wind-blown chaos. |
| [28_johnnie_to.md](28_johnnie_to.md) | Johnnie To 杜琪峰 | Everyone stands fixed in formation, the camera holds still, and fate walks in on its own. |
| [29_lou_ye.md](29_lou_ye.md) | Lou Ye 娄烨 | The camera chases the back of someone's head through a crowd, breathless, like a friend about to lose them. |
| [30_diao_yinan.md](30_diao_yinan.md) | Diao Yinan 刁亦男 | The camera stands still in a winter industrial city and watches small people get swallowed by neon and smokestacks. |
| [31_ning_hao.md](31_ning_hao.md) | Ning Hao 宁浩 | The camera jogs along inches from small-timers' faces while coincidences knock everyone into each other like dominoes. |
| [32_cao_baoping.md](32_cao_baoping.md) | Cao Baoping 曹保平 | The camera breathes against sweating skin while people are cornered by their own guilt under scorching sun and rainstorms. |
| [33_david_lynch.md](33_david_lynch.md) | David Lynch 大卫·林奇 | The camera pushes slowly into the most ordinary surface until the hum underneath it turns wrong. |
| [34_wes_anderson.md](34_wes_anderson.md) | Wes Anderson 韦斯·安德森 | The camera arranges the world as an open picture book, everything in its assigned compartment. |
| [35_paul_thomas_anderson.md](35_paul_thomas_anderson.md) | Paul Thomas Anderson 保罗·托马斯·安德森 | The camera follows an ensemble through rooms and decades until ambition and loneliness collide on one face. |
| [36_quentin_tarantino.md](36_quentin_tarantino.md) | Quentin Tarantino 昆汀·塔伦蒂诺 | Two people talk pop culture across a table; the longer they talk, the louder the gun under it gets. |
| [37_alfonso_cuaron.md](37_alfonso_cuaron.md) | Alfonso Cuarón 阿方索·卡隆 | The camera pushes into the crowd as a witness: foreground flees, background keeps living. |
| [38_bong_joon_ho.md](38_bong_joon_ho.md) | Bong Joon-ho 奉俊昊 | Stairs are class: the camera follows people downward, and comedy flips into dread halfway. |
| [39_hayao_miyazaki.md](39_hayao_miyazaki.md) | Hayao Miyazaki 宫崎骏 | The world exists first and the wind is already blowing; the character merely walks into a living painting. |
| [40_pedro_almodovar.md](40_pedro_almodovar.md) | Pedro Almodóvar 佩德罗·阿莫多瓦 | Paint the emotion on the walls: red speaks first, and only then do people dare tell the truth. |
| [41_michael_haneke.md](41_michael_haneke.md) | Michael Haneke 迈克尔·哈内克 | The camera stays nailed in place and refuses the decisive moment, forcing you to admit you wanted to see it. |
| [42_claire_denis.md](42_claire_denis.md) | Claire Denis 克莱尔·德尼 | The camera stays at skin distance, filming what the body remembers and never what the mouth explains. |
| [43_yorgos_lanthimos.md](43_yorgos_lanthimos.md) | Yorgos Lanthimos 欧格斯·兰斯莫斯 | The camera steps back and watches, deadpan, as an absurd rule set corners ordinary people. |
| [44_ari_aster.md](44_ari_aster.md) | Ari Aster 阿里·艾斯特 | The camera holds still on the brightest room until ordinary details start to feel wrong. |

## Module structure

Every module follows the same section order, so switching lenses is a diff and adding one is a template fill:

```markdown
## 一句话镜头 / Lens in one line              # bilingual, 20 words or fewer each
## 适用场景                                   # when to reach for it
## 反例：这不是什么 / What this lens is NOT     # the adjacent styles it gets confused with
## 核心风格关键词
## 叙事方法
## 镜头语言
## 灯光与色彩
## 剪辑节奏
## 声音与音乐
## 人物与表演
## 风格参数 / Style parameters                # machine-readable YAML override block
## 可迁移拍摄清单                              # 6-8 checkable imperatives
## 提示词模板 / Prompt templates               # 中文 brief (Steps 5/7) + EN i2v (Step 10) + EN keyframe (Step 8)
## 落地示例 / Worked example                   # the shared control scene, this lens
```

Two sections carry most of the practical weight:

- **反例 / What this lens is NOT** names the adjacent style each director gets confused with and states the mechanical difference. Kubrick and Fincher are both cold and controlled — one presses people into architecture with a wide lens and one-point perspective, the other isolates them as specimens with long-lens compression. That distinction is what makes an overlay produce a different film rather than a different adjective.
- **风格参数 / Style parameters** is a YAML block the main skill reads directly: lens kit in mm, preferred and forbidden camera moves, motion budget, shot-size bias, composition patterns, key quality and ratio, palette, average shot length, transition bias, sound policy, performance register, aspect bias, AI clip duration and prompt bias, and the negative-prompt additions that style requires.

Every module ends by directing the **same** control scene — a person stands at a closed apartment door holding something they intend to give away, hesitates, and leaves without knocking — so the forty-four files can be read side by side as forty-four answers to one question.

## See it in action

[example_comparisons.md](example_comparisons.md) takes a single scene and treats it under eight lenses back to back, with a matrix of what each one changes and a "choosing a lens" table. Load it at Step 4 whenever a lens has to be chosen — the user named two directors, or named none and wants to see what an overlay concretely buys. Every figure in it is quoted from a module; where they disagree, the module wins.

## How the main skill uses these

1. The user names a director or asks for "in the style of X" — or supplies one via `project.director_style` in the intake schema.
2. The main skill loads exactly one file and applies its `风格参数` block as the override set for:
   - Step 5 (Director's book): lens policy, camera grammar, lighting, palette, editing rhythm, sound, performance
   - Step 7 (Shot list): preferred shot families, camera moves, average shot length, aspect bias
   - Step 8 (Keyframe strategy): palette, key ratio, composition patterns, negative-prompt additions — every module ships a `Keyframe / still prompt` template, and the still is where the lens is actually fixed
   - Step 10 (AI video prompt construction): prompt bias, clip duration, negative-prompt additions
3. Precedence is **director lens > genre playbook > project tone > skill defaults**.
4. If no director is named, the main skill uses [../genre-playbooks.md](../genre-playbooks.md) and the project's own tone.

Only one style is active at a time. If a user names two, pick the one that better serves the scene's dramatic core, say so in one line, and note what the other would have changed — [example_comparisons.md](example_comparisons.md) exists to make that comparison in one read.

## Adding a new style

Create `NN_<slug>.md` in this directory using the section structure above, with a complete `风格参数` YAML block and the shared worked-example scene. Then add one row to `DIRECTORS` in `../../scripts/build_registry.py`, re-run it to regenerate `../director-registry.yaml`, add the row to the table above and the top-level `README.md` tables, and run `python3 scripts/validate_skill.py`. `SKILL.md` needs no edit — it routes through the registry, which is what keeps its description inside the spec cap as the roster grows. Add an eval case that proves the overlay changes camera, palette, pacing, or sound versus the unstyled baseline, plus a copyright-safety assertion. Full instructions: [../../CONTRIBUTING.md](../../CONTRIBUTING.md).

The numbered prefix controls sort order; pick the next available number.

Three conventions the existing modules already follow, so a new one does not have to be special-cased:

- **`S` is reserved.** `S1`–`S4` mean the four prompt shapes in [../ai-video-tool-adapters.md](../ai-video-tool-adapters.md) and nothing else. Number the shots in a worked example `SH1`, `SH2`, … and any generation chain `CH1`, `CH2`, …
- **Keep the three prompt-template labels verbatim** — `镜头设计简报（中文，用于 Step 5 导演本与 Step 7 分镜）：`, `Image-to-video motion prompt（英文，用于 Step 10，接关键帧）：`, `Keyframe / still prompt（英文，用于 Step 8，接图像模型）：` — so a reader can tell at a glance which pipeline step each block feeds.
- **Restate the composition rule for 9:16 where the signature depends on a wide frame.** If the lens leans on lateral ranks, extreme lateral symmetry, or a figure sized as a percentage of frame height at distance, add one bullet at the end of `镜头语言` beginning `竖幅（9:16）改写：` saying what the rule becomes vertically — never that it is abandoned — and point the `aspect_bias` line at it with a comment. Modules 04, 06, 11, 15, 16 and 19 carry one; the rest do not need it. The general vertical grammar is owned by [../cinematic-language.md](../cinematic-language.md).
