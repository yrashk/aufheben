from html import unescape
from pathlib import Path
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

    def test_published_language_examples_preserve_source(self):
        implementations = Path(__file__).resolve().parents[1] / 'implementations'
        for port in ('blood', 'clever', 'odin', 'rattle', 'sbcl', 'v', 'zig'):
            language = 'lisp' if port == 'sbcl' else port
            guide = (implementations / port / 'README.md').read_text()
            guide += (implementations / port / 'examples/README.md').read_text()
            examples = re.findall(r'^```' + language + r'\n(.*?)^```', guide, re.M | re.S)
            self.assertTrue(examples, port)
            for index, source in enumerate(examples):
                with self.subTest(port=port, example=index):
                    rendered = colored(source, language, '')
                    self.assertIn('<span class=', rendered)
                    self.assertNotIn('class="err"', rendered)
                    self.assertEqual(unescape(re.sub('<[^>]*>', '', rendered)), source)

    def test_opening_examples_match_source(self):
        root = Path(__file__).resolve().parents[1] / 'implementations'
        for name in ('ada/example.adb', 'dart/example.dart', 'cobol/example.cob',
                     'pascal/balance.pas', 'fortran/duration.f90', 'lira/test.fi',
                     'ruby/hiasinho/dice.rb', 'ruby/meganemura/dice.rb',
                     'ruby/meganemura-adapted/dice.rb', 'blood/example.blood',
                     'clever/worker.clvr'):
            with self.subTest(example=name):
                api = (root / name).parent
                guide = (api / 'README.md').read_text().split('## Write a property')[1]
                source = (api if name == 'clever/worker.clvr' else api / 'examples') / Path(name).name
                snippet = re.search(r'^```\w+\n(.*?)\n```', guide, re.S | re.M)
                self.assertIsNotNone(snippet)
                self.assertIn(snippet[1], source.read_text())

    def test_rattle_contract(self):
        port = Path(__file__).resolve().parents[1] / 'implementations/rattle'
        source = (port / 'examples/README.md').read_text().split('```rattle\n')[1].split('```')[0]
        self.assertIn(source, (port / 'src/lib.rt').read_text())
        rendered = colored(source, 'rattle', '')
        self.assertIn('<span class="k">ensures</span>', rendered)
        self.assertIn('<span class="o">≤</span>', rendered)

    def test_aliases(self):
        for alias, language in [('clvr', 'clever'), ('cleverlang', 'clever'),
                                ('vlang', 'v'), ('lean', 'lean4'), ('sbcl', 'lisp')]:
            self.assertIs(type(guide_lexer(alias)), type(guide_lexer(language)))

    def test_unknown_language_cannot_silently_publish(self):
        with self.assertRaisesRegex(ValueError, 'Unknown code fence'):
            colored('let x = 1', 'unknown-frontend', '')
        self.assertEqual(colored('<code>', '', ''), '&lt;code&gt;')
