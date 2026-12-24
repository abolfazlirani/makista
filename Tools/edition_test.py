#!/usr/bin/env python3
"""Tests of edition.py. Run: python3 Tools/edition_test.py"""
import contextlib, io, os, plistlib, struct, sys, tempfile, unittest
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import edition
from edition import Stop, decide, is_left_out, leftovers, left_out, look_through, one_text, shape, swift


def tight(text): return '\n'.join(l.rstrip() for l in text.split('\n') if l.strip())


class Swift(unittest.TestCase):
    def same(self, before, after): self.assertEqual(tight(swift(before)), after)

    def test_two_texts(self):
        self.same('Text(t("Light", "روشن"))', 'Text(t("Light"))')
        self.same('t( "a, b" , "پ" )', 't( "a, b" )')
        self.same('let a = [t("a", "ا"), t("b", "ب")]', 'let a = [t("a"), t("b")]')
        self.same('Words("Meters", "متر"), 1)', 'Words("Meters"), 1)')
        self.same('pick(.leading, .trailing)', 'pick(.leading)')
        self.same('t(isOn ? "a" : "b", isOn ? "ا" : "ب")', 't(isOn ? "a" : "b")')
        self.same('t("only one")', 't("only one")')

    def test_other_names_stay(self):
        for line in ['print("a", "b")', 'x.t("a", "b")', 'format("a", "b")', 'myWords("a", "b")', 'func t(_ a: String, _ b: String) -> String { a }', 'let t = (1, 2)']: self.same(line, line)

    def test_inside_strings(self):
        self.same(r'"\(t("one", "یک")) of \(t("two", "دو"))"', r'"\(t("one")) of \(t("two"))"')
        self.same(r't("\(f(a, "x, )")) left", "\(f(a, "، )")) مانده")', r't("\(f(a, "x, )")) left")')
        self.same(r't("say \"hi\", (you", "سلام")', r't("say \"hi\", (you")')
        self.same(r't("to \(t("one", "یک")), two", "به \(t("one", "یک"))، دو")', r't("to \(t("one")), two")')
        self.same('let a = "t(\\"a\\", \\"b\\")"', 'let a = "t(\\"a\\", \\"b\\")"')

    def test_raw_and_long_strings(self):
        self.same(r't(#"a "quoted", \(not) \#(b, "c")"#, "پ")', r't(#"a "quoted", \(not) \#(b, "c")"#)')
        self.same('t("""\n  one, "two"\n  // no comment\n  """, """\n  یک\n  """)', 't("""\n  one, "two"\n  // no comment\n  """\n)')
        self.same('a.replacing(/^https?:\\/\\/(www\\.)?"/, with: t("a", "ب"))', 'a.replacing(/^https?:\\/\\/(www\\.)?"/, with: t("a"))')
        self.same('a.firstMatch(of: #/a//b"/#) + t("a", "ب")', 'a.firstMatch(of: #/a//b"/#) + t("a")')
        self.same('let half = a / 2, b = c / d', 'let half = a / 2, b = c / d')

    def test_comments_go(self):
        self.same('let a = 1 // فارسی, t("a", "b")', 'let a = 1')
        self.same('a /* one /* two "*/ still */ + b', 'a   + b')
        self.same('let u = "https://example.com" // site', 'let u = "https://example.com"')
        self.same('t("a", // first\n  "ا")', 't("a"\n)')
        self.assertEqual(swift('// swift-tools-version: 5.9\nimport A // b\n').strip(), '// swift-tools-version: 5.9\nimport A')

    def test_lines_stay_in_place(self):
        before = '/* a\n b */\n#if !APPSTORE\nx\n#endif\nt("a",\n  "ا",\n)\nlast'.replace('",\n)', '")')
        after = swift(before)
        self.assertEqual(before.count('\n'), after.count('\n'))
        self.assertEqual(after.split('\n')[-1], 'last')

    def test_broken_code_names_its_line(self):
        for text, line in [('\n\nlet a = "open\n', 3), ('\n/* open', 2), ('\nt("a", "b", "c")', 2), ('\n\n#endif', 3), ('x\n#if DEBUG', 0)]:
            with self.assertRaises(Stop) as e: swift(text, 'File.swift')
            self.assertIn(f'File.swift:{line}' if line else 'File.swift', str(e.exception))


class Conditions(unittest.TestCase):
    def same(self, before, after): self.assertEqual(tight(swift(before)), after)

    def test_decided(self):
        self.assertIs(decide('APPSTORE', ''), True); self.assertIs(decide('!APPSTORE', ''), False)
        self.assertEqual(decide('DEBUG && APPSTORE', ''), 'DEBUG'); self.assertIs(decide('DEBUG && !APPSTORE', ''), False)
        self.assertIs(decide('DEBUG || APPSTORE', ''), True); self.assertEqual(decide('DEBUG || !APPSTORE', ''), 'DEBUG')
        self.assertEqual(decide('DEBUG && os(macOS)', ''), 'DEBUG && os(macOS)')
        with self.assertRaises(Stop): decide('(APPSTORE || A) && B', '')

    def test_branches(self):
        self.same('#if APPSTORE\na\n#else\nb\n#endif\nc', 'a\nc')
        self.same('#if !APPSTORE\na\n#else\nb\n#endif\nc', 'b\nc')
        self.same('#if !APPSTORE\na\n#endif\nc', 'c')
        self.same('#if DEBUG\na\n#else\nb\n#endif', '#if DEBUG\na\n#else\nb\n#endif')
        self.same('#if DEBUG && APPSTORE\na\n#endif', '#if DEBUG\na\n#endif')
        self.same('#if !APPSTORE\na\n#elseif DEBUG\nb\n#else\nc\n#endif', '#if DEBUG\nb\n#else\nc\n#endif')
        self.same('#if DEBUG\na\n#elseif APPSTORE\nb\n#else\nc\n#endif', '#if DEBUG\na\n#else\nb\n#endif')
        self.same('#if APPSTORE\na\n#elseif DEBUG\nb\n#else\nc\n#endif', 'a')

    def test_nested(self):
        self.same('#if !APPSTORE\n#if DEBUG\na\n#else\nb\n#endif\n#else\n#if DEBUG\nc\n#endif\n#endif', '#if DEBUG\nc\n#endif')
        self.same('#if DEBUG\n#if !APPSTORE\na\n#else\nb\n#endif\n#endif', '#if DEBUG\nb\n#endif')

    def test_not_in_strings(self): self.same('let a = """\n#if !APPSTORE\nb\n#endif\n"""', 'let a = """\n#if !APPSTORE\nb\n#endif\n"""')


class Traces(unittest.TestCase):
    def test_found(self):
        for text in ['سلام', '۱۲', '٬', r'"\u{06F0}"', r'"\u{200F}"', '\u200F', '0x06F0', 'case persian', 'isPersian', 'Farsi', 'x.FARSI', 'Shamsi', 'jalali', 'Parsi', 'fa.lproj']:
            self.assertEqual([n for n, _ in leftovers('ok\n' + text)][:1], [2], text)

    def test_fine(self):
        for text in ['comparison', 'parsing', 'Parsing the text', 'naïve café – “quotes” 😀👨‍💻', r'"\u{200E}\u{2068}"', '0x1F600', 'hijri', 'à la carte', '0x30']: self.assertEqual(leftovers(text), [], text)

    def test_left_out(self):
        patterns = left_out('// A = x\nA = */Makista/Pad/* One.swift\nEXCLUDED_SOURCE_FILE_NAMES = $(A) */Resources/P.xcprivacy\n')
        self.assertEqual([is_left_out(p, patterns) for p in ['Makista/Pad/A.swift', 'Makista/Dock/One.swift', 'Makista/Resources/P.xcprivacy', 'Makista/Store/P.xcprivacy', 'Makista/Dock/NotOne.swift']], [True, True, True, False, False])


class Finished(unittest.TestCase):
    def look(self, name, data):
        with tempfile.TemporaryDirectory() as folder:
            path = f'{folder}/{name}'
            with open(path, 'wb') as f: f.write(data)
            return list(look_through(path))

    def test_resources(self):
        self.assertTrue(self.look('A.strings', 'a = "سلام";'.encode('utf-16')))
        self.assertTrue(self.look('A.strings', plistlib.dumps({'a': 'سلام'}, fmt=plistlib.FMT_BINARY)))
        self.assertTrue(self.look('Info.plist', plistlib.dumps({'a': ['Farsi']}, fmt=plistlib.FMT_BINARY)))
        self.assertTrue(self.look('some.data', b'\xff\xfe\x00' + 'واژه‌نامه'.encode() + b'\xff'))
        self.assertTrue(self.look('some.data', b'\xff\xff\xff' + 'سلام دوست'.replace(' ', '').encode('utf-16-le')))
        self.assertEqual(self.look('A.strings', 'a = "Hello – “you”";'.encode('utf-16')), [])
        self.assertEqual(self.look('some.data', bytes(range(256)) * 40), [])

    def binary(self, section, content):
        head = struct.pack('<8I', 0xFEEDFACF, 0x0100000C, 0, 2, 1, 152, 0, 0)
        segment = struct.pack('<2I16s4Q4I', 0x19, 152, b'__TEXT', 0, 0, 0, 0, 0, 0, 1, 0)
        return head + segment + struct.pack('<16s16s2Q8I', section, b'__TEXT', 0, len(content), 184, 0, 0, 0, 0, 0, 0, 0) + content

    def test_binary(self):
        self.assertEqual(self.look('Tool', self.binary(b'__cstring', 'Hello\0Parsing\0'.encode())), [])
        self.assertEqual(len(self.look('Tool', self.binary(b'__cstring', 'Hello\0ی\0'.encode()))), 1)
        self.assertEqual(len(self.look('Tool', self.binary(b'__ustring', 'سلام\0'.encode('utf-16-le')))), 1)
        self.assertEqual(len(self.look('Tool', self.binary(b'__const', b'\0\0' + 'متر'.encode() + b'\0\0'))), 1)
        self.assertTrue(self.look('Tool', self.binary(b'__swift5_reflstr', b'isPersian\0')))
        self.assertEqual(self.look('Tool', self.binary(b'__text', b'\xd8\x80\xd9\x81' * 2)), [])

    def test_names_for_crash_reports(self):
        def names(*words):
            with tempfile.TemporaryDirectory() as folder:
                os.makedirs(f'{folder}/A.dSYM')
                with open(f'{folder}/A.dSYM/A', 'wb') as f: f.write(self.binary(b'__debug_str', '\0'.join(words).encode()))
                return len(list(look_through(f'{folder}/A.dSYM/A')))
        self.assertEqual(names('langPersian', 'langFarsi', 'ASlteeFnSeiiraNmDt'), 0)
        self.assertEqual(names('isPersian', 'langPersian', 'سلام'), 2)

    def test_only_the_exact_addresses(self):
        for address in edition.ADDRESSES:
            self.assertEqual(leftovers(f'let a = "{address}"'), [])
            self.assertEqual(self.look('Tool', self.binary(b'__cstring', address.encode() + b'\0')), [])
        for other in ['https://abolfazlirani.github.io/makista-site/fa/', 'https://abolfazlirani.github.io/', 'abolfazlirani']:
            self.assertTrue(leftovers(f'let a = "{other}"'))
            self.assertTrue(self.look('Tool', self.binary(b'__cstring', other.encode() + b'\0')))

    def test_scan_of_an_app(self):
        def app(languages, extra=None):
            folder = tempfile.mkdtemp(); inside = f'{folder}/A.app/Contents'; os.makedirs(f'{inside}/Resources/en.lproj')
            with open(f'{inside}/Info.plist', 'wb') as f: plistlib.dump({'CFBundleLocalizations': languages, 'CFBundleDevelopmentRegion': 'en'}, f)
            if extra: os.makedirs(f'{inside}/Resources/{extra}')
            with contextlib.redirect_stdout(io.StringIO()): edition.scan([f'{folder}/A.app'])
        app(['en'])
        for bad in [(['en', 'fa'], None), (['en'], 'fa.lproj'), (['en'], 'de.lproj')]:
            with self.assertRaises(Stop): app(*bad)


if __name__ == '__main__': unittest.main()
