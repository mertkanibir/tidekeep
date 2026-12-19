// Independent executable oracle for the full v1 input space.
// Run via check.sh. Standard output is reserved for the Linux comparison.
mod policy;

fn expected(word: u16) -> u16 {
    const COUNT: u16 = 12;
    if word >> COUNT != 0 {
        return COUNT + 1;
    }
    // All low-order ones precede the first zero. The top four bits are clear.
    let present = word.trailing_ones() as u16;
    if present == COUNT {
        0
    } else {
        present + 1
    }
}

fn main() {
    let emit = std::env::args().nth(1).as_deref() == Some("--emit");
    let mut count = [0_usize; 14];
    for word in 0..=u16::MAX {
        let code = expected(word);
        assert_eq!(
            policy::first_blocker(word),
            code,
            "first blocker for {word:#06x}"
        );
        assert_eq!(code == 0, word == 0x0fff);
        count[usize::from(code)] += 1;
        if emit {
            println!("{word} {code} {code} {}", code == 0);
        }
    }
    assert_eq!(
        count,
        [1, 2048, 1024, 512, 256, 128, 64, 32, 16, 8, 4, 2, 1, 61440]
    );
    eprintln!("Rust policy agrees with the independent oracle on all 65,536 words.");
}
