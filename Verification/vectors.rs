// Compile this harness with Rattle on Linux or rustc for the host projection.
// Columns: word, production decision, model decision, independent readiness.
mod policy;

fn main() {
    for word in 0u16..=65535u16 {
        let native = policy::first_blocker(word);
        let model = review::priority(word);
        let ready = review::ready(word);
        println!("{} {} {} {}", word, native, model, ready);
    }
}
