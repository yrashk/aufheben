use proc_macro::TokenStream;
use quote::quote;
use syn::{ItemFn, parse_macro_input};

#[proc_macro_attribute]
pub fn test(args: TokenStream, item: TokenStream) -> TokenStream {
    let test = parse_macro_input!(item as ItemFn);
    if !args.is_empty() || test.sig.inputs.len() != 1 {
        return syn::Error::new_spanned(
            test.sig,
            "expected #[hegel::test] on a function taking one TestCase",
        )
        .into_compile_error()
        .into();
    }
    let name = &test.sig.ident;
    let attrs = &test.attrs;
    let args = &test.sig.inputs;
    let body = &test.block;
    quote! {#(#attrs)* #[test] fn #name(){::hegel::Hegel::new(|#args|#body).run();}}.into()
}
