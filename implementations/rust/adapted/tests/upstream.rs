#[path = "numbers/test_floats.rs"]
mod test_floats;
// Native test helpers for selected hegeldev/hegel numeric tests.
#[path = "numbers/test_integers.rs"]
mod test_integers;

mod common {
    pub mod utils {
        use hegel::{Hegel, Settings, generators::Generator};
        fn examples<T>(g: impl Generator<T>, mut inspect: impl FnMut(&T)) {
            Hegel::new(|tc| inspect(&tc.draw(&g)))
                .settings(Settings::new().seed(Some(15702261)).test_cases(1024))
                .run()
        }
        pub fn assert_all_examples<T>(g: impl Generator<T>, predicate: impl Fn(&T) -> bool) {
            examples(g, |v| assert!(predicate(v)));
        }
        pub fn find_any<T>(g: impl Generator<T>, predicate: impl Fn(&T) -> bool) {
            let mut found = false;
            examples(g, |v| found |= predicate(v));
            assert!(found, "no witness in 1024 draws");
        }
    }
}
