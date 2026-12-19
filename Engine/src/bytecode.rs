//! A bounded recognizer for a subset of timestamp-based CPython caches.
//! Called only during an approved recheck. Never import, execute or unmarshal
//! untrusted input. Walk the entire record, including nested code, in place.
use crate::dir::Metadata;

#[derive(Clone, Copy, PartialEq)]
enum Version {
    Py39,
    Py315,
}

pub(crate) fn valid(data: &[u8], tag: &str, path: &str, source: Metadata) -> bool {
    let version = match (tag, data.get(..4)) {
        ("39", Some(b"\x61\r\r\n")) => Version::Py39,
        ("315", Some(b"\x52\x0e\r\n")) => Version::Py315,
        _ => return false,
    };
    let mut reader = Reader {
        version,
        source: path,
        input: &data[4..],
        reference_budget: data.len().saturating_mul(2),
        refs: Vec::new(),
    };
    // Flags must be zero. Hash-based or unchecked caches cannot establish
    // this link to a source without a separate read of its contents.
    reader.word() == Some(0)
        && reader.word().map(i64::from) == Some(source.modified)
        && reader.word().map(u64::from) == Some(source.logical)
        && matches!(reader.object(0), Some(Value::Code))
        && reader.input.is_empty()
}

// Remember only the type and borrowed ranges needed for field checks. A
// back-reference cannot cause another traversal or refer to an open record.
#[derive(Clone, Copy)]
enum Value<'a> {
    Text(&'a str),
    Bytes(&'a [u8]),
    Tuple { len: usize, names: bool },
    Scalar,
    Code,
}

struct Reader<'a> {
    version: Version,
    source: &'a str,
    input: &'a [u8],
    // Also charge referenced values. Repeated references to long byte
    // strings must not turn a small record into unbounded parsing work.
    reference_budget: usize,
    refs: Vec<Option<Value<'a>>>,
}

impl<'a> Reader<'a> {
    fn take(&mut self, count: usize) -> Option<&'a [u8]> {
        let (data, rest) = self.input.split_at_checked(count)?;
        self.input = rest;
        Some(data)
    }

    fn byte(&mut self) -> Option<u8> {
        self.take(1)?.first().copied()
    }

    fn word(&mut self) -> Option<u32> {
        Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?))
    }

    fn object(&mut self, depth: usize) -> Option<Value<'a>> {
        if depth > 24 {
            return None;
        }
        let tag = self.byte()?;
        if tag == b'r' {
            let index = self.word()? as usize;
            let item = (*self.refs.get(index)?)?;
            let charge = match item {
                Value::Bytes(bytes) => bytes.len(),
                Value::Text(text) => text.len(),
                _ => 0,
            };
            self.reference_budget = self.reference_budget.checked_sub(charge)?;
            return Some(item);
        }
        let slot = self.refs.len();
        let save = tag & 0x80 != 0;
        if save {
            if slot >= 16_384 {
                return None;
            }
            self.refs.push(None);
        }
        let value = match tag & 0x7f {
            b'c' => {
                self.code(depth)?;
                Value::Code
            }
            b'N' | b'F' | b'T' | b'.' => Value::Scalar,
            b'i' | b'g' | b'y' => {
                self.take(match tag & 0x7f {
                    b'i' => 4,
                    b'g' => 8,
                    _ => 16,
                })?;
                Value::Scalar
            }
            b's' => {
                let size = self.word()? as usize;
                Value::Bytes(self.take(size)?)
            }
            kind @ (b'a' | b'A' | b'z' | b'Z' | b'u' | b't') => {
                let size = if matches!(kind, b'z' | b'Z') {
                    self.byte()? as usize
                } else {
                    self.word()? as usize
                };
                let bytes = self.take(size)?;
                if !matches!(kind, b'u' | b't') && !bytes.is_ascii() {
                    return None;
                }
                Value::Text(std::str::from_utf8(bytes).ok()?)
            }
            // Deliberately limit tuples to CPython's short encoding.
            b')' => {
                let len = self.byte()? as usize;
                let mut names = true;
                for _ in 0..len {
                    let item = self.object(depth + 1)?;
                    names &= matches!(item, Value::Text(s) if !s.is_empty() && s.len() <= 1024 && !s.contains('\0'));
                }
                Value::Tuple { len, names }
            }
            _ => return None,
        };
        if save {
            self.refs[slot] = Some(value);
        }
        Some(value)
    }

    fn bytes(&mut self, depth: usize) -> Option<&'a [u8]> {
        match self.object(depth)? {
            Value::Bytes(b) => Some(b),
            _ => None,
        }
    }

    fn text(&mut self, depth: usize) -> Option<&'a str> {
        match self.object(depth)? {
            Value::Text(s) if !s.is_empty() && s.len() <= 1024 && !s.contains('\0') => Some(s),
            _ => None,
        }
    }

    fn tuple(&mut self, depth: usize, names_only: bool) -> Option<usize> {
        match self.object(depth)? {
            Value::Tuple { len, names } if !names_only || names => Some(len),
            _ => None,
        }
    }

    fn code(&mut self, depth: usize) -> Option<()> {
        let module = depth == 0;
        let legacy = self.version == Version::Py39;
        let field = depth + 1;
        let args = self.word()?;
        let positional = self.word()?;
        let keywords = self.word()?;
        let local_count = if legacy { Some(self.word()?) } else { None };
        let stack = self.word()?;
        let flags = self.word()?;
        if positional > args || !(1..=4096).contains(&stack) {
            return None;
        }
        // Only ordinary modules, functions and classes. Unsupported future
        // flags, suspended execution and extended layouts fail closed.
        let allowed_flags = if legacy { 0x5f } else { 0x0400_001f };
        if flags & !allowed_flags != 0 || (module && flags != if legacy { 0x40 } else { 0 }) {
            return None;
        }
        let code = self.bytes(field)?;
        let constants = self.tuple(field, false)?;
        let names = self.tuple(field, true)?;
        let locals = self.tuple(field, true)?;
        let variadic = (flags & 0x0c).count_ones(); // *args and **kwargs
        let parameters = args.checked_add(keywords)?.checked_add(variadic)?;
        if parameters > locals as u32 || (module && locals != 0) {
            return None;
        }
        if module {
            // A supported module ends by loading its implicit return value.
            match code {
                [.., 100, _, 83, 0] if legacy => (),
                [.., 80, 7, 33, 0] if !legacy => (),
                _ => return None,
            }
        }
        if let Some(count) = local_count {
            if count as usize != locals
                || self.tuple(field, true)? != 0
                || self.tuple(field, true)? != 0
            {
                return None;
            }
        } else {
            let kinds = self.bytes(field)?;
            if kinds.len() != locals
                || !kinds.iter().all(|k| matches!(k, 0x20 | 0x22 | 0x24 | 0x26))
            {
                return None;
            }
        }
        let filename = self.text(field)?;
        if filename != self.source
            && (filename.starts_with('/') || !self.source.strip_suffix(filename)?.ends_with('/'))
        {
            return None;
        }
        let name = self.text(field)?;
        if module != (name == "<module>") {
            return None;
        }
        if !legacy {
            let qualified = self.text(field)?;
            if module && qualified != name {
                return None;
            }
        }
        let first = self.word()?;
        if first == 0 || first > i32::MAX as u32 || (module && first != 1) {
            return None;
        }
        let lines = self.bytes(field)?;
        if legacy {
            if !lines.len().is_multiple_of(2)
                || lines
                    .iter()
                    .step_by(2)
                    .map(|&n| usize::from(n))
                    .sum::<usize>()
                    > code.len()
            {
                return None;
            }
        } else if !locations(lines, code.len()) || !self.bytes(field)?.is_empty() {
            // Exception tables need a different set of invariants.
            return None;
        }
        wordcode(self.version, code, constants, names, locals).then_some(())
    }
}

// 3.15 location entries start with a high bit and cover one to eight
// instruction units. Reject gaps, incomplete entries and leftover bytes.
fn locations(mut lines: &[u8], mut remaining: usize) -> bool {
    while let Some((&header, rest)) = lines.split_first() {
        let size = usize::from((header & 7) + 1) * 2;
        if header & 0x80 == 0 || size > remaining {
            return false;
        }
        remaining -= size;
        let count = rest.iter().take_while(|&&b| b < 128).count();
        let fields = &rest[..count];
        let valid = match (header >> 3) & 15 {
            0..=9 => count == 1,
            10..=12 => count == 2,
            kind @ (13 | 14) => {
                let expected = if kind == 13 { 1 } else { 4 };
                count <= 6 * expected
                    && fields.last().is_some_and(|b| b & 64 == 0)
                    && fields.iter().filter(|&&b| b & 64 == 0).count() == expected
            }
            _ => count == 0,
        };
        if !valid {
            return false;
        }
        lines = &rest[count..];
    }
    remaining == 0
}

// A small, version-specific subset of dis.opmap. Check two-byte instruction
// boundaries, pool indexes, inline cache slots and a terminating RETURN_VALUE.
// Deliberately reject extended arguments and unfamiliar opcodes. This is a
// format check, not a verifier of the semantics of a Python program.
fn wordcode(
    version: Version,
    mut code: &[u8],
    constants: usize,
    names: usize,
    locals: usize,
) -> bool {
    let legacy = version == Version::Py39;
    if code.len() < 4
        || !code.len().is_multiple_of(2)
        || (!legacy && !code.starts_with(&[128, 0, 0, 0]))
        || !code.ends_with(&[if legacy { 83 } else { 33 }, 0])
    {
        return false;
    }
    let instructions = code;
    let length = instructions.len();
    // A jump must resolve to an instruction, never an inline CACHE slot.
    let target = |data: &[u8], offset| data.get(offset).is_some_and(|&op| op != 0);
    while let [op, arg, rest @ ..] = code {
        let arg = usize::from(*arg);
        let slots = if legacy {
            match *op {
                // Operand-free instructions through SETUP_ANNOTATIONS.
                1..=6 | 9..=12 | 15..=17 | 19..=20 | 22..=29 if arg == 0 => 0,
                55..=57 | 59..=68 | 71 | 74..=79 | 82..=85 if arg == 0 => 0,
                90 | 91 | 95..=98 | 101 | 106 | 108 | 109 | 116 | 160 if arg < names => 0,
                100 if arg < constants => 0,
                124..=126 if arg < locals => 0,
                107 if arg < 6 => 0, // COMPARE_OP
                93 | 110 if arg.is_multiple_of(2) && arg < rest.len() => 0,
                111..=115 if arg.is_multiple_of(2) && arg < length => 0,
                117 | 118 | 142 if arg <= 1 => 0,
                130 if arg <= 2 => 0,
                132 if arg < 16 => 0,
                133 if matches!(arg, 2 | 3) => 0,
                155 if arg < 8 => 0,
                92 | 94 | 102..=105 | 131 | 141 | 145..=147 | 156 | 157 | 161..=165 => 0,
                _ => return false,
            }
        } else {
            // Values are the number of zero-initialized inline cache units
            // following each supported 3.15 instruction.
            match *op {
                128 if arg == 0 && code.len() == length => 1, // RESUME
                4 | 36 if arg == 0 => 1,
                37 if arg == 0 => 3,
                42 if arg < 27 => 5, // BINARY_OP
                50 | 53 => 3,
                51 if (1..=11).contains(&arg) => 0, // CALL_INTRINSIC_1
                52 if (1..=5).contains(&arg) => 0,  // CALL_INTRINSIC_2
                54 if matches!(arg & !16, 2 | 42 | 72 | 103 | 132 | 172) => 1,
                55 if arg <= 1 => 1,
                68 | 99..=102 if target(rest, 2 * (arg + 1)) => 1,
                70 | 118 => 1,
                74 if (length - rest.len() + 2)
                    .checked_sub(2 * arg)
                    .is_some_and(|offset| target(instructions, offset)) =>
                {
                    1
                }
                76 if target(rest, 2 * arg) => 0,
                79 if arg / 2 < names => 9,
                80 if arg < 12 => 0, // LOAD_COMMON_CONSTANT
                81 if arg < constants => 0,
                91 if arg / 2 < names => 4,
                109 if arg < names => 4,
                59 | 62 | 63 | 71 | 72 | 92 | 114 | 115 if arg < names => 0,
                61 | 83..=85 | 87 | 111 if arg < locals => 0,
                86 | 88 | 112 | 113 if arg / 16 < locals && arg % 16 < locals => 0,
                1 | 8 | 9 | 12 | 13 | 16 | 19..=29 | 31 | 33..=35 | 38..=40 if arg == 0 => 0,
                47 if matches!(arg, 2 | 3) => 0,
                73 if arg <= 1 => 0,
                103 if arg <= 2 => 0,
                44..=46 | 48 | 49 | 56 | 57 | 64 | 65 | 77 | 78 | 93 | 97 | 98 => 0,
                106..=108 | 116 | 117 => 0,
                _ => return false,
            }
        };
        let Some((cache, next)) = rest.split_at_checked(slots * 2) else {
            return false;
        };
        if cache.iter().any(|&b| b != 0) {
            return false;
        }
        code = next;
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    // Generated by CPython 3.9.6 and 3.15.2 with
    // compile("def add(a, b):\n    return a + b\n", "tools/demo.py", "exec")
    // and _code_to_timestamp_pyc(code, 1600000000, 32).
    const PY39: &str = concat!(
        "610d0d0a0000000000105e5f20000000e30000000000000000000000000000000002000000400000",
        "00730c0000006400640184005a006402530029036302000000000000000000000002000000020000",
        "004300000073080000007c007c011700530029014ea9002902da0161da0162720100000072010000",
        "00fa0d746f6f6c732f64656d6f2e7079da03616464010000007302000000000172050000004e2901",
        "72050000007201000000720100000072010000007204000000da083c6d6f64756c653e01000000f3",
        "00000000",
    );
    const PY315: &str = concat!(
        "520e0d0a0000000000105e5f20000000630000000000000000000000000100000000000000f30e00",
        "000080000000510015007300500721002901630200000000000000000000000200000003000000f3",
        "140000008000000056012a0000000000000000000000210029014ea9002902da0161da0162730200",
        "00002626da0d746f6f6c732f64656d6f2e7079da0361646472060000000100000073090000008100",
        "d80b0c8d35804cf30000000029017206000000720200000072070000007205000000da083c6d6f64",
        "756c653e720800000001000000730a000000f103010101f4020101117207000000",
    );

    fn decode(hex: &str) -> Vec<u8> {
        (0..hex.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
            .collect()
    }

    fn source() -> Metadata {
        Metadata {
            modified: 1_600_000_000,
            logical: 32,
            device: 1,
            inode: 2,
            links: 1,
            uid: 100,
            gid: 20,
            flags: 0,
            mode: 0o100600,
            modified_ns: 0,
            changed: 1_600_000_000,
            changed_ns: 0,
            allocated: 4096,
        }
    }

    #[test]
    fn both_versions_require_the_entire_matching_record() {
        let path = "/tmp/project/tools/demo.py";
        for (tag, hex, other) in [("39", PY39, "315"), ("315", PY315, "39")] {
            let bytes = decode(hex);
            let check = |data: &[u8]| valid(data, tag, path, source());
            assert!(check(&bytes));
            assert!(!valid(&bytes, other, path, source()));
            assert!(!valid(&bytes, tag, "/tmp/other/demo.py", source()));
            assert!(!valid(&bytes, tag, "/tmp/mytools/demo.py", source()));
            for end in 0..bytes.len() {
                assert!(!check(&bytes[..end]));
            }
            for offset in 0..=16 {
                let mut bad = bytes.clone();
                bad[offset] ^= 1;
                assert!(!check(&bad));
            }
            let mut extra = bytes;
            extra.extend_from_slice(b"notes");
            assert!(!check(&extra));
        }
    }

    #[test]
    fn rejects_bad_lengths_opcodes_references_and_excessive_depth() {
        for (tag, hex, positions) in [
            ("39", PY39, [42, 46, 47, 90, 181]),
            ("315", PY315, [38, 42, 44, 84, 229]),
        ] {
            let original = decode(hex);
            for offset in positions {
                let mut bad = original.clone();
                bad[offset] = 0xff;
                assert!(
                    !valid(&bad, tag, "/tools/demo.py", source()),
                    "byte {offset} in {tag}"
                );
            }
        }
        let mut deep = decode(PY39);
        deep.splice(60..60, [b')', 1].repeat(1000));
        assert!(!valid(&deep, "39", "/tools/demo.py", source()));
    }
}
