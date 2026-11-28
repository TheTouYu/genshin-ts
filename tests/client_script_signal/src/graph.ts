// 专用 fixture：`f.sendSignalToClientScript`（服务器图 → 客户端 Lua 脚本，带目标玩家）
//
// 只读用途：编译出 .gia 并 decode 核对 wire，不注入、不写地图。
// 信号名/参数顺序必须与目标地图（hl 1073741834）的注册表逐字相同，否则 Stage 3 的
// `assertRegisteredSchema` 会抛「signal is not registered in target map」/参数表不一致：
//   tetris_settle = [seat:int]        clientScriptId 1610612737  version 5
//   tetris_ach    = [id,delta,seat]    clientScriptId 1610612738  version 3
import { defineSignal, g } from 'genshin-ts/runtime/core'

const Settle = defineSignal('tetris_settle', [['seat', 'int']])
const Ach = defineSignal('tetris_ach', [
  ['id', 'int'],
  ['delta', 'int'],
  ['seat', 'int']
])

const graph = g
  .server({ id: 1073741868 })
  .on('whenEntityIsCreated', (_evt, f) => {
    const who = f.getSelfEntity()
    // ① 单参数：目标玩家（pin 6）+ seat（pin 7）
    f.sendSignalToClientScript(Settle, who, 2n)
    // ② 三参数（其中一个走连线而不是字面量）：pin 7/8/9
    f.sendSignalToClientScript(Ach, who, f.addition(6n, 1n), -1n, 0n)
    // ③ 字符串信号名形态（与 examples/tetris-settle 里预留的调用形态一致）
    f.sendSignalToClientScript('tetris_settle', who, f.addition(1n, 1n))
    // ④ 对照基线：既有「发送信号」，用来比对两者 flow pin / 参数 pin 的编码差异
    f.sendSignal(Settle, 3n)
  })
