//! Which events the keyboard lock drops. The tap callback runs on the main
//! thread, so this function allocates nothing and does not read the key code.

const KEY_DOWN: u32 = 10;
const KEY_UP: u32 = 11;
const FLAGS_CHANGED: u32 = 12;
const SYSTEM_DEFINED: u32 = 14;
const TAP_DISABLED_BY_TIMEOUT: u32 = 0xFFFF_FFFE;
const TAP_DISABLED_BY_USER_INPUT: u32 = 0xFFFF_FFFF;

const BLOCKED_MASK: u64 = (1 << KEY_DOWN)
    | (1 << KEY_UP)
    | (1 << FLAGS_CHANGED)
    | (1 << SYSTEM_DEFINED);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum Decision {
    Drop = 0,
    Pass = 1,
    Reenable = 2,
}

#[inline]
pub fn decide(type_raw: u32, subtype: i64) -> Decision {
    if type_raw == TAP_DISABLED_BY_TIMEOUT || type_raw == TAP_DISABLED_BY_USER_INPUT {
        return Decision::Reenable;
    }
    if type_raw == SYSTEM_DEFINED {
        return system_defined(subtype);
    }
    if type_raw < 64 && (BLOCKED_MASK & (1u64 << type_raw)) != 0 {
        return Decision::Drop;
    }
    Decision::Pass
}

/// Power, side mouse buttons, eject, sleep, restart, and shutdown use the
/// media-key type. Those subtypes still go through. Every other subtype is a
/// media key and is dropped.
fn system_defined(subtype: i64) -> Decision {
    match subtype {
        1 | 7 | 10 | 11 | 12 | 13 => Decision::Pass,
        _ => Decision::Drop,
    }
}

#[no_mangle]
#[inline(never)]
pub extern "C" fn kc_decide(type_raw: u32, subtype: i64) -> i32 {
    decide(type_raw, subtype) as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn drops_keys_modifiers_and_media() {
        for raw in [KEY_DOWN, KEY_UP, FLAGS_CHANGED, SYSTEM_DEFINED] {
            assert_eq!(decide(raw, 0), Decision::Drop, "type {raw}");
            assert_eq!(kc_decide(raw, 0), 0);
        }
    }

    #[test]
    fn reenables_when_the_system_turns_the_tap_off() {
        assert_eq!(decide(TAP_DISABLED_BY_TIMEOUT, 0), Decision::Reenable);
        assert_eq!(decide(TAP_DISABLED_BY_USER_INPUT, 0), Decision::Reenable);
        assert_eq!(kc_decide(TAP_DISABLED_BY_TIMEOUT, 0), 2);
        assert_eq!(kc_decide(TAP_DISABLED_BY_USER_INPUT, 0), 2);
    }

    #[test]
    fn passes_every_other_low_event_type() {
        let blocked = [KEY_DOWN, KEY_UP, FLAGS_CHANGED, SYSTEM_DEFINED];
        for raw in 0..64 {
            if blocked.contains(&raw) {
                continue;
            }
            assert_eq!(decide(raw, 0), Decision::Pass, "type {raw} was swallowed");
        }
    }

    #[test]
    fn passes_pointer_and_gesture_events() {
        let pointer = [1, 2, 3, 4, 5, 6, 7, 22, 23, 24, 25, 26, 27];
        let gestures = [18, 19, 20, 29, 30, 31, 32, 34];
        for raw in pointer.into_iter().chain(gestures) {
            assert_eq!(decide(raw, 0), Decision::Pass, "type {raw}");
        }
    }

    #[test]
    fn passes_high_types_that_are_not_a_disabled_tap() {
        for raw in [64, 128, 255, 1_000, u32::MAX - 2] {
            assert_eq!(decide(raw, 0), Decision::Pass, "type {raw}");
        }
    }

    #[test]
    fn passes_power_side_buttons_and_machine_events() {
        for subtype in [1, 7, 10, 11, 12, 13] {
            assert_eq!(decide(SYSTEM_DEFINED, subtype), Decision::Pass, "subtype {subtype}");
            assert_eq!(kc_decide(SYSTEM_DEFINED, subtype), 1);
        }
        assert_eq!(decide(SYSTEM_DEFINED, 8), Decision::Drop);
        assert_eq!(decide(KEY_DOWN, 1), Decision::Drop);
    }

    #[test]
    fn blocked_mask_has_exactly_four_bits() {
        assert_eq!(BLOCKED_MASK.count_ones(), 4);
    }
}
