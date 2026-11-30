// @status: active (2026-11-29; stable session seats, independent PC follow target)
import { InputDeviceType } from 'genshin-ts/definitions/enum'
import { entity } from 'genshin-ts/runtime/value'
import { KitSignal } from './signals.js'

const CARRIER = 1082130445n

// Session seats are independent of the engine player IDs (for example 1 and 5).
// All three server hosts resolve the same carrier roster. Invalid seats fail closed.
export function inputPlayer(f: any, state: any): any {
  const player = f.localVariable('entity')
  player.set(new entity())
  const carrier = f.queryEntityByGuid(CARRIER)
  f.doubleBranch(f.equal(state, 1n), () => {
    player.set(f.getCustomVariable(carrier, 'fb_player1_e').asType('entity'))
  }, () => {
    f.doubleBranch(f.equal(state, 2n), () => {
      player.set(f.getCustomVariable(carrier, 'fb_player2_e').asType('entity'))
    }, () => {})
  })
  return player.value
}

export function bindPlayers(f: any, carrier: any): void {
  clearDeparted(f, carrier, 'fb_player1_e')
  clearDeparted(f, carrier, 'fb_player2_e')
  f.listIterationLoop(f.getListOfPlayerEntitiesOnTheField(), (p: any) => {
    const first = f.getCustomVariable(carrier, 'fb_player1_e').asType('entity')
    const second = f.getCustomVariable(carrier, 'fb_player2_e').asType('entity')
    f.doubleBranch(f.logicalAndOperation(f.logicalNotOperation(f.equal(p, first)),
      f.logicalNotOperation(f.equal(p, second))), () => {
      f.doubleBranch(f.logicalNotOperation(f.queryIfEntityIsOnTheField(first)), () => {
        f.setCustomVariable(carrier, 'fb_player1_e', p, false)
      }, () => {
        f.doubleBranch(f.logicalNotOperation(f.queryIfEntityIsOnTheField(second)), () => {
          f.setCustomVariable(carrier, 'fb_player2_e', p, false)
        }, () => {})
      })
    }, () => {})
  })
  bindPlayer(f, carrier, 1n, 'fb_player1_e', 'fbc_e')
  bindPlayer(f, carrier, 2n, 'fb_player2_e', 'fb_char2_e')
  const follow = f.localVariable('entity')
  follow.set(f.getCustomVariable(carrier, 'fb_player1_e').asType('entity'))
  const second = f.getCustomVariable(carrier, 'fb_player2_e').asType('entity')
  f.doubleBranch(f.queryIfEntityIsOnTheField(second), () => {
    f.doubleBranch(f.logicalOrOperation(f.logicalNotOperation(f.queryIfEntityIsOnTheField(follow.value)),
      f.enumerationsEqual(f.getPlayerClientInputDeviceType(second), InputDeviceType.KeyboardAndMouse)), () => {
      follow.set(second)
    }, () => {})
  }, () => {})
  f.setCustomVariable(carrier, 'fb_follow_char', new entity(), false)
  f.doubleBranch(f.queryIfEntityIsOnTheField(follow.value), () => {
    const chars = f.getAllCharacterEntitiesOfSpecifiedPlayer(follow.value)
    f.doubleBranch(f.greaterThan(f.getListLength(chars), 0n), () => {
      f.setCustomVariable(carrier, 'fb_follow_char', f.getCorrespondingValueFromList(chars, 0n), false)
    }, () => {})
  }, () => {})
}

function clearDeparted(f: any, carrier: any, name: string): void {
  f.doubleBranch(f.logicalNotOperation(f.queryIfEntityIsOnTheField(
    f.getCustomVariable(carrier, name).asType('entity'))), () => {
    f.setCustomVariable(carrier, name, new entity(), false)
  }, () => {})
}

function bindPlayer(f: any, carrier: any, pid: bigint, playerVar: string, charVar: string): void {
  const player = f.localVariable('entity')
  player.set(f.getCustomVariable(carrier, playerVar).asType('entity'))
  f.setCustomVariable(carrier, charVar, new entity(), false)
  f.doubleBranch(f.queryIfEntityIsOnTheField(player.value), () => {
    f.doubleBranch(f.logicalNotOperation(f.equal(f.getCustomVariable(player.value, 'fb_pid').asType('int'), pid)), () => {
      f.setCustomVariable(player.value, 'fb_pid', pid, false)
      f.setWhetherPlayerSCursorIsPersistent(player.value, true)
    }, () => {})
    const chars = f.getAllCharacterEntitiesOfSpecifiedPlayer(player.value)
    f.doubleBranch(f.greaterThan(f.getListLength(chars), 0n), () => {
      f.setCustomVariable(carrier, charVar, f.getCorrespondingValueFromList(chars, 0n), false)
    }, () => {})
    f.sendSignalToClientScript(KitSignal.fb_input, player.value, -100n, pid)
    f.sendSignalToClientScript(KitSignal.fb_force, player.value, pid,
      f.getCustomVariable(player.value, 'fb_kx').asType('float'),
      f.getCustomVariable(player.value, 'fb_ky').asType('float'),
      f.getCustomVariable(player.value, 'fb_kz').asType('float'),
      f.getCustomVariable(player.value, 'fb_ks').asType('float'),
      f.getCustomVariable(player.value, 'fb_force_req').asType('int'))
  }, () => {})
}
