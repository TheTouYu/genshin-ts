// @status: active (2026-11-28, per-player input and tuning, canonical shared physics)
// All panel graphs resolve the same numbered player; runtime Entity handles are
// never serialized as scene GUIDs. Lua sends the server-assigned local fb_pid.
export function inputPlayer(f: any, state: any): any {
  const pid = f.localVariable('int')
  pid.set(1n)
  f.doubleBranch(f.equal(state, 2n), () => { pid.set(2n) }, () => {})
  const player = f.localVariable('entity')
  player.set(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(pid.value)))
  return player.value
}

export function bindPlayers(f: any, carrier: any): void {
  bindPlayer(f, carrier, 1n, 'fb_player1_e', 'fbc_e')
  bindPlayer(f, carrier, 2n, 'fb_player2_e', 'fb_char2_e')
}

function bindPlayer(f: any, carrier: any, pid: bigint, playerVar: string, charVar: string): void {
  const player = f.localVariable('entity')
  player.set(f.queryEntityByGuid(f.getPlayerGuidByPlayerId(pid)))
  f.doubleBranch(f.queryIfEntityIsOnTheField(player.value), () => {
    // Refresh the carrier independently of fb_pid: rejoining can replace the
    // runtime handle while preserving the player's custom variable values.
    f.doubleBranch(f.logicalNotOperation(f.equal(f.getCustomVariable(carrier, playerVar).asType('entity'), player.value)), () => {
      f.setCustomVariable(carrier, playerVar, player.value, false)
    }, () => {})
    f.doubleBranch(f.logicalNotOperation(f.equal(f.getCustomVariable(player.value, 'fb_pid').asType('int'), pid)), () => {
      f.setCustomVariable(player.value, 'fb_pid', pid, false)
      f.setWhetherPlayerSCursorIsPersistent(player.value, true)
    }, () => {})
    const cached = f.getCustomVariable(carrier, charVar).asType('entity')
    f.doubleBranch(f.logicalNotOperation(f.queryIfEntityIsOnTheField(cached)), () => {
      const chars = f.getAllCharacterEntitiesOfSpecifiedPlayer(player.value)
      f.doubleBranch(f.greaterThan(f.getListLength(chars), 0n), () => {
        f.setCustomVariable(carrier, charVar, f.getCorrespondingValueFromList(chars, 0n), false)
      }, () => {})
    }, () => {})
  }, () => {})
}
