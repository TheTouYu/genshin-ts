// @gsts:signals

import { defineSignal } from 'genshin-ts/runtime/core'

export const Signal = {
  tetris_ach: defineSignal('tetris_ach', [
    ['id', 'int'],
    ['delta', 'int'],
    ['seat', 'int']
  ]),
  tetris_ach_toast: defineSignal('tetris_ach_toast', [['id', 'int']]),
  tetris_lobby_action: defineSignal('tetris_lobby_action', [
    ['kind', 'int'],
    ['arg', 'int'],
    ['seat', 'int']
  ]),
  tetris_lobby_push: defineSignal('tetris_lobby_push', [
    ['version', 'int'],
    ['stage', 'int']
  ]),
  tetris_seat: defineSignal('tetris_seat', [['seat', 'int']]),
  tetris_settle: defineSignal('tetris_settle', [['seat', 'int']])
} as const
