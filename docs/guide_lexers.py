"""Highlight guide examples whose fence names are absent or ambiguous in Pygments."""
from pygments.lexer import RegexLexer, inherit, words
from pygments.lexers import get_lexer_by_name
from pygments.lexers.ml import OcamlLexer
from pygments.lexers.rust import RustLexer
from pygments.token import Comment, Keyword, Name, Number, Operator, Punctuation, String, Text


def rules(keywords, types):
    # These languages share C-style comments, quoted strings and call syntax.
    # Keep the vocabulary separate, e.g. V's fn, Odin's proc and Clever's fun.
    return {
        'root': [
            (r'\s+', Text.Whitespace),
            (r'//[^\n]*', Comment.Single),
            (r'/\*', Comment.Multiline, 'comment'),
            (r'"(?:\\.|[^"\\])*"', String.Double),
            (r"'(?:\\.|[^'\\])*'", String.Single),
            (r'`[^`]*`', String.Backtick),
            (r'[@#]\w+|@\(\w+\)', Name.Decorator),
            (words(keywords.split(), suffix=r'\b'), Keyword),
            (words(types.split(), suffix=r'\b'), Keyword.Type),
            (r'(?:true|false|nil|none|null)\b', Keyword.Constant),
            (r'0[xX][\da-fA-F_]+', Number.Hex),
            (r'0[bB][01_]+', Number.Bin),
            (r'\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?(?:[iuf]\d+)?', Number),
            (r'[A-Z]\w*', Name.Class),
            (r'[a-z_]\w*(?=\s*(?:\(|::\s*proc\b))', Name.Function),
            (r'\w+', Name),
            (r'[{}()\[\],.;:]', Punctuation),
            (r'[+*/%<>=!?&|^~\-]+', Operator),
            (r'.', Text),
        ],
        'comment': [
            (r'/\*', Comment.Multiline, '#push'),
            (r'\*/', Comment.Multiline, '#pop'),
            (r'[^*/]+|[*/]', Comment.Multiline),
        ],
    }


class BloodLexer(RegexLexer):
    tokens = rules(
        'namespace import pub fn test assert let mut if else for in while return '
        'break continue match is as struct enum type const defer try catch',
        'bool str i8 i16 i32 i64 u8 u16 u32 u64 f32 f64',
    )


class CleverLexer(RegexLexer):
    tokens = rules(
        'package import as pub fun val var data mut this is if else when for in while return break '
        'continue match struct enum type const unsafe extern requires ensures '
        'invariant decreases assert assume law proof verify test until',
        'Bool Str String Unit I8 I16 I32 I64 U8 U16 U32 U64 F32 F64',
    )


class VLexer(RegexLexer):
    tokens = rules(
        'module import as pub fn mut if else for in return break continue match '
        'is struct enum type interface const defer or assert unsafe select go spawn',
        'bool int string rune byte i8 i16 i32 i64 u8 u16 u32 u64 f32 f64 usize isize',
    )


class OdinLexer(RegexLexer):
    tokens = rules(
        'package import foreign using proc if else when for in do return break '
        'continue defer switch case struct enum union distinct bit_set map dynamic '
        'cast transmute or_return or_else where',
        'bool int uint string cstring rune byte i8 i16 i32 i64 i128 u8 u16 u32 '
        'u64 u128 f16 f32 f64 uintptr rawptr',
    )


class GuideOcamlLexer(OcamlLexer):
    # Pygments 2.19 only recognizes byte escapes in OCaml strings.
    tokens = {'escape-sequence': [(r'\\u\{[0-9a-fA-F]{1,6}\}', String.Escape), inherit]}


class RattleLexer(RustLexer):
    # Plain Rattle embeds mathematical contracts in Rust-like declarations.
    tokens = {'typename': [(r'\bensures\b', Keyword, '#pop'), inherit], 'base': [
        (r'\b(?:ensures|requires|decreases)\b', Keyword),
        (r'\bresult\b', Name.Builtin),
        (r'[≤≥≡→×∀∃∧∨¬<>]ℤ?', Operator),
        inherit,
    ]}


class LiraLexer(RegexLexer):
    tokens = {'root': [
        (r'\s+', Text.Whitespace),
        (r';[^\n]*', Comment.Single),
        (r'\w+:', Name.Label),
        (r'(?:r[0-6]|s[0-4]|ctx)\b', Name.Variable),
        (r'0x[0-9a-fA-F]+|\d+', Number),
        (r'[\w.]+', Keyword),
        (r'.', Punctuation),
    ]}


LOCAL = {'lira': LiraLexer, 'rattle': RattleLexer, 'ocaml': GuideOcamlLexer, 'blood': BloodLexer, 'clever': CleverLexer, 'cleverlang': CleverLexer,
         'clvr': CleverLexer, 'v': VLexer, 'vlang': VLexer, 'odin': OdinLexer}


def guide_lexer(language):
    name = language.lower()
    if name in LOCAL:
        return LOCAL[name]()
    aliases = {'lean': 'lean4', 'sbcl': 'common-lisp'}
    return get_lexer_by_name(aliases.get(name, name))
