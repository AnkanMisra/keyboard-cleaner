use kc_core::kc_decide;
use std::hint::black_box;
use std::time::Instant;

fn main() {
    let types = [
        10, 11, 12, 14, 1, 5, 6, 22, 18, 29, 34, 64, 0xFFFF_FFFE, 0xFFFF_FFFF,
    ];
    let rounds: u64 = 5_000_000;
    let start = Instant::now();
    let mut acc = 0i32;
    for _ in 0..rounds {
        for raw in types {
            acc = acc.wrapping_add(kc_decide(black_box(raw), 0));
        }
    }
    let calls = rounds * types.len() as u64;
    let ns = start.elapsed().as_nanos() / u128::from(calls);
    println!("rust-ffi calls={calls} ns_per_call={ns} acc={acc}");
}
