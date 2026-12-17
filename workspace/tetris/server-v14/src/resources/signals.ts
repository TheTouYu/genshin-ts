// @gsts:signals

import { defineSignal } from 'genshin-ts/runtime/core'

export const Signal = {
  tetris_lobby_name: defineSignal('tetris_lobby_name', [
    ['pid', 'int'],
    ['nickname', 'str']
  ]),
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
  tetris_mp_msg: defineSignal('tetris_mp_msg', [
    ['from', 'int'],
    ['seq', 'int'],
    ['kind', 'int'],
    ['a', 'int'],
    ['b', 'int'],
    ['c', 'int'],
    ['d', 'int'],
    ['e', 'int'],
    ['f', 'int'],
    ['g', 'int']
  ]),
  tetris_seat: defineSignal('tetris_seat', [['seat', 'int']]),
  tetris_settle: defineSignal('tetris_settle', [['seat', 'int']])
} as const
