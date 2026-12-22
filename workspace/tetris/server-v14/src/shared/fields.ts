import { str } from 'genshin-ts/runtime/value'

// A 与 tick 挂在同一关卡实体。这里的每项是一个预注册的 int，不在两图之间复制快照。
export const fields = [
  'matchId', 'round', 'stage', 'mode', 'host', 'left', 'timeout',
  'onlineMask', 'leaveMask', 'pendingBack', 'partMask', 'specMask', 'soloMask', 'lastTeamMask',
  'ordLo', 'ordHi', 'nPlayers', 'readyMask', 'restartMask', 'backMask',
  'nextRoundMask', 'pendingJoinMask', 'coopVotes', 'pvpVotes', 'modeLo', 'modeHi',
  'oRMask', 'oRA', 'oRB', 'oRC',
  'oIMask', 'oIWho', 'oIId', 'oIKind', 'oIMid', 'oIScope', 'oIG',
  'oEMask', 'oEId', 'oEStatus', 'oEBy', 'oEG'
] as const

type Field = typeof fields[number]
export const prefix = 'tr14_'

// 只缓存实体句柄；每个 get 都生成实时读取，set 不派发额外变量变化事件。
export function stateForEvent(f: any) {
  const self = f.getSelfEntity()
  return {
    get: (key: Field) => f.getCustomVariable(self, new str(prefix + key)).asType('int'),
    set: (key: Field, value: any) => f.setCustomVariable(self, new str(prefix + key), value, false)
  }
}

export type RoomState = ReturnType<typeof stateForEvent>
