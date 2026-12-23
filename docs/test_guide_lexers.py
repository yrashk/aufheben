from html import unescape
import re
import unittest

from build import colored
from guide_lexers import guide_lexer


class GuideLexers(unittest.TestCase):
    def test_language_specific_tokens(self):
        for language, keyword, typ, sample in [
            ('blood', 'test', 'i64', 'test "square" { let x: i64 = 42 }'),
            ('v', 'fn', 'i64', "fn square(x i64) { println('β🚀') }"),
            ('odin', 'proc', 'int', 'square :: proc(x: int) -> int { return x*x }'),
            ('clever', 'fun', 'I64', 'fun square(x: I64): I64 { x*x }'),
        ]:
            with self.subTest(language=language):
                source = sample + ' // <tag> & text\n'
                rendered = colored(source, language, '')
                self.assertIn(f'<span class="k">{keyword}</span>', rendered)
                self.assertIn(f'<span class="kt">{typ}</span>', rendered)
                self.assertIn('<span class="c1">// &lt;tag&gt; &amp; text</span>', rendered)
                self.assertNotIn('class="err"', rendered)
                self.assertEqual(unescape(re.sub('<[^>]*>', '', rendered)), source)

    def test_aliases(self):
        for alias, language in [('clvr', 'clever'), ('cleverlang', 'clever'),
                                ('vlang', 'v'), ('lean', 'lean4')]:
            self.assertIs(type(guide_lexer(alias)), type(guide_lexer(language)))

    def test_unknown_language_cannot_silently_publish(self):
        with self.assertRaisesRegex(ValueError, 'Unknown code fence'):
            colored('let x = 1', 'unknown-frontend', '')
        self.assertEqual(colored('<code>', '', ''), '&lt;code&gt;')
