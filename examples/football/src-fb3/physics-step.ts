// @status: active (2026-11-26, physics kernel and force panel share the same integration contract)
// Keep the force panel's unit conversion tied to the kernel's accepted step and pulse length.
export const DT_DEFAULT = 0.06666666666666667
export const DT_MIN = 0.02
export const DT_MAX = 0.2
export const G_DEFAULT = 9.8
export const G_MIN = 0.1
export const FORCE_PULSE_TICKS = 3n
