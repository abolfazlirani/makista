#!/usr/bin/env python3
"""Makes the sources of the App Store edition, which has one language, English, and looks for anything left of another.

  edition.py copy FOLDER     a copy of the project for the edition; stops with file and line when Persian is left in it
  edition.py scan PATH...    looks through a finished app or archive
  edition.py texts FILE...   looks through the texts for the App Store page

In the copy
  - files that Config/Store.xcconfig leaves out, and every fa.lproj, are not there;
  - #if APPSTORE is already decided, and comments are gone;
  - t("English", "Persian"), pick(a, b) and Words("English", "Persian") keep their first argument only.
Lines stay where they are, so the compiler and this script name the same line as the original file.
Python's own library is all it needs. The tests are in edition_test.py.
"""
import fnmatch
import os
import plistlib
import re
import struct
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KNOWN = {'APPSTORE': True, 'ONE_LANGUAGE': True}
TWO_TEXTS = ('t', 'pick', 'Words')

# ---------------------------------------------------------------- What may not be left

SCRIPT = [(0x0600, 0x06FF), (0x0750, 0x077F), (0x0870, 0x08FF), (0xFB50, 0xFDFF), (0xFE70, 0xFEFC), (0x10EC0, 0x10EFF), (0x1EE00, 0x1EEFF)]
ARABIC = '[' + ''.join(f'{chr(a)}-{chr(b)}' for a, b in SCRIPT) + ']'
RTL_MARKS = '[\u200F\u202B\u202E\u2067]'
# "parsing" is English and holds "parsi".
WORDS = r'persian|farsi|abolfazlirani|shamsi|jalali|parsi(?!ng)'
# Names from Apple's own libraries that hold one of the words and can't be avoided: the exact name and the reason. None is needed so far.
ALLOWED = {}
# The file of names for crash reports (dSYM) lists everything in Apple's C headers, used or not. These come from there: scripts, fonts, calendars and
# text encodings of the Mac Toolbox (Script.h, IntlResources.h, SFNTTypes.h, TextCommon.h).
APPLE_HEADERS = set("""calPersian kCFStringEncodingMacFarsi kFontFarsiLanguage kFontPersianLanguage kMacFarsiStandardVariant kMacFarsiTrueTypeVariant
kTextEncodingMacFarsi langFarsi langPersian""".split())
# The developer's account may be named only in these exact addresses: the pages App Review wants to reach from inside the app.
ADDRESSES = ('https://abolfazlirani.github.io/makista-site/support/', 'https://abolfazlirani.github.io/makista-site/privacy/',
             'https://github.com/abolfazlirani/makista-site/issues')


class Stop(Exception):
    pass


def read(path):
    with open(path, 'rb') as f: return f.read()


def in_script(code):
    return any(a <= code <= b for a, b in SCRIPT)


def leftovers(text):
    """(line, what) for each trace of Persian: letters, marks, escapes and numbers that stand for them, and the words."""
    found = []
    for n, line in enumerate(text.split('\n'), 1):
        for a in ADDRESSES: line = line.replace(a, ' ')
        if m := re.search(ARABIC, line): found.append((n, f'Arabic script: {m.group()}'))
        if m := re.search(RTL_MARKS, line): found.append((n, f'a right-to-left mark: U+{ord(m.group()):04X}'))
        for m in re.finditer(r'\\u\{([0-9A-Fa-f]{1,8})\}|\b0x([0-9A-Fa-f_]+)\b', line):
            code = int((m.group(1) or m.group(2)).replace('_', ''), 16)
            if in_script(code) or m.group(1) and re.match(RTL_MARKS, chr(code) if code < 0x110000 else ' '): found.append((n, f'a code for Arabic script: {m.group()}'))
        if m := re.search(WORDS, line, re.I): found.append((n, f'the word {m.group()}'))
        if 'fa.lproj' in line: found.append((n, 'fa.lproj'))
    return found

# ---------------------------------------------------------------- Swift


def shape(text, name=''):
    """The text with comments and the insides of strings blanked out, letter for letter, and where the comments are.
    Code inside \\( ) of a string stays, as it is code."""
    out, comments, i, n = list(text), [], 0, len(text)

    def blank(a, b):
        for k in range(a, b):
            if out[k] != '\n': out[k] = ' '

    def stop(at, why):
        raise Stop(f'{name}:{text.count(chr(10), 0, at) + 1}: {why}')

    def code(i, closing):
        """Reads code from i. With `closing`, up to the bracket that ends an interpolation."""
        depth = 0
        while i < n:
            c = text[i]
            if text.startswith('//', i):
                end = text.find('\n', i); end = n if end < 0 else end
                comments.append((i, end)); blank(i, end); i = end
            elif text.startswith('/*', i):
                start, level, i = i, 1, i + 2
                while level:
                    if i >= n: stop(start, 'a comment without an end')
                    if text.startswith('/*', i): level += 1; i += 2
                    elif text.startswith('*/', i): level -= 1; i += 2
                    else: i += 1
                comments.append((start, i)); blank(start, i)
            elif m := re.compile(r'(#*)("""|")').match(text, i): i = string(i, m.group(1), m.group(2))
            elif m := re.compile(r'(#+)/').match(text, i):
                end = text.find('/' + m.group(1), m.end())
                if end < 0: stop(i, 'a pattern without an end')
                blank(m.end(), end); i = end + 1 + len(m.group(1))
            elif c == '/' and re.search(r'(?:[(,=:\[{&|?!]|\breturn|\bin)[ \t]*$', text[max(0, i - 40):i]) and (m := re.compile(r'/[^\s/*](?:\\.|[^/\\\n])*/').match(text, i)):
                blank(i + 1, m.end() - 1); i = m.end()
            elif c == '`':
                end = text.find('`', i + 1)
                if end < 0: stop(i, 'a name without an end')
                i = end + 1
            else:
                if c in '([{': depth += 1
                if c in ')]}':
                    if closing and depth == 0: return i
                    depth -= 1
                i += 1
        if closing: stop(n - 1, 'an interpolation without an end')
        return i

    def string(start, hashes, quote):
        i, end, escape = start + len(hashes) + len(quote), quote + hashes, '\\' + hashes
        while True:
            if i >= n or quote == '"' and text[i] == '\n': stop(start, 'a string without an end')
            if text.startswith(end, i): return i + len(end)
            if text.startswith(escape + '(', i):
                blank(i, i + len(escape))
                i = code(i + len(escape) + 1, True) + 1
            elif text.startswith(escape, i):
                blank(i, i + len(escape) + 1); i += len(escape) + 1
            else:
                blank(i, i + 1); i += 1

    code(0, False)
    return ''.join(out), comments


def decide(condition, where):
    """True, False, or the condition without the parts that are known."""
    def value(word):
        no = word.startswith('!'); name = word.lstrip('!').strip()
        if name not in KNOWN: return word
        return KNOWN[name] != no
    if not re.search(r'\b(' + '|'.join(KNOWN) + r')\b', condition): return condition
    if '(' in condition or '&&' in condition and '||' in condition: raise Stop(f'{where}: write this condition more simply')
    sign, end = ('||', True) if '||' in condition else ('&&', False)
    parts = [value(p.strip()) for p in condition.split(sign)]
    if end in parts: return end
    rest = [p for p in parts if not isinstance(p, bool)]
    return f' {sign} '.join(rest) if rest else not end


def without_conditions(text, shaped, name):
    """Leaves out the branches that other editions have, and the #if lines that are decided. Lines keep their numbers."""
    lines, marks, stack = text.split('\n'), shaped.split('\n'), []
    # One entry for each #if: is this branch in, was an earlier one surely in, does the #if stay in the text.
    for n, mark in enumerate(marks):
        m = re.match(r'\s*#(if|elseif|else|endif)\b(.*)', mark)
        outside = all(e['on'] for e in (stack if not m or m.group(1) == 'if' else stack[:-1]))
        if not m:
            if not outside: lines[n] = ''
            continue
        word, where = m.group(1), f'{name}:{n + 1}'
        if word != 'if' and not stack: raise Stop(f'{where}: #{word} without #if')
        if word == 'if':
            answer = decide(m.group(2).strip(), where) if outside else False
            stack.append({'on': answer is not False, 'over': answer is True, 'stays': isinstance(answer, str)})
            lines[n] = re.sub(r'#if.*', lambda _: f'#if {answer}', lines[n]) if stack[-1]['stays'] and outside else ''
        elif word == 'elseif':
            e, answer = stack[-1], decide(m.group(2).strip(), where)
            if e['over'] or not outside: e['on'], lines[n] = False, ''
            elif e['stays'] and answer is False: e['on'], lines[n] = False, ''
            elif e['stays']: e['on'], e['over'], lines[n] = True, answer is True, '#else' if answer is True else f'#elseif {answer}'
            else: e.update(on=answer is not False, over=answer is True, stays=isinstance(answer, str)); lines[n] = f'#if {answer}' if e['stays'] else ''
        elif word == 'else':
            e = stack[-1]
            e['on'] = not e['over']
            if not (e['stays'] and e['on'] and outside): lines[n] = ''
        else:
            if not (stack.pop()['stays'] and outside): lines[n] = ''
    if stack: raise Stop(f'{name}: #if without #endif')
    return '\n'.join(lines)


def arguments(shaped, i, where):
    """The commas of the call whose bracket opens at i, and where it closes."""
    depth, commas, k = 0, [], i
    while k < len(shaped):
        c = shaped[k]
        if c in '([{': depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0: return commas, k
        elif c == ',' and depth == 1: commas.append(k)
        k += 1
    raise Stop(f'{where}: a call without an end')


def one_text(text, shaped, name):
    """Drops the second argument of every t( ), pick( ) and Words( ), whatever is in it."""
    cuts = []
    for m in re.finditer(r'(?<![\w.`])(?:' + '|'.join(TWO_TEXTS) + r')\(', shaped):
        if re.search(r'\bfunc\s+$', shaped[max(0, m.start() - 12):m.start()]): continue
        where = f'{name}:{shaped.count(chr(10), 0, m.start()) + 1}'
        commas, end = arguments(shaped, m.end() - 1, where)
        if len(commas) > 1: raise Stop(f'{where}: {m.group()} has more than two texts')
        if commas: cuts.append((commas[0], end))
    out, at = [], 0
    for a, b in sorted(cuts):
        if b <= at: continue  # inside a text that is already gone
        out += [text[at:a], '\n' * text.count('\n', a, b)]; at = b
    return ''.join(out) + text[at:]


def swift(text, name=''):
    """A Swift file as the edition has it."""
    shaped, comments = shape(text, name)
    pieces, at = [], 0
    for a, b in comments:
        if text.startswith('// swift-tools-version', a): continue  # an instruction, in Package.swift
        pieces += [text[at:a], ' ' + '\n' * text.count('\n', a, b)]; at = b
    text = ''.join(pieces) + text[at:]
    text = without_conditions(text, shape(text, name)[0], name)
    text = one_text(text, shape(text, name)[0], name)
    # Spaces that a comment left behind. The insides of strings keep theirs.
    kept = shape(text, name)[0].split('\n')
    return '\n'.join('' if not k.strip() and not l.strip() else l for l, k in zip(text.split('\n'), kept))

# ---------------------------------------------------------------- The copy


def left_out(config):
    """The patterns of EXCLUDED_SOURCE_FILE_NAMES in an xcconfig file, with its variables put in."""
    values = dict(re.findall(r'^(\w+)\s*=\s*(.*)$', re.sub(r'(?m)^//.*$', '', config), re.M))
    text = values.get('EXCLUDED_SOURCE_FILE_NAMES', '')
    while m := re.search(r'\$\((\w+)\)', text): text = text.replace(m.group(), values.get(m.group(1), ''))
    return text.split()


def is_left_out(path, patterns):
    return any(fnmatch.fnmatchcase('/' + path if '/' in p else os.path.basename(path), p) for p in patterns)


def project_files():
    patterns = left_out(read(f'{ROOT}/Config/Store.xcconfig').decode())
    for top in ('Makista', 'MakistaKit', 'Config', 'Makista.xcodeproj'):
        for folder, folders, files in os.walk(f'{ROOT}/{top}'):
            folders[:] = sorted(f for f in folders if f not in ('fa.lproj', '.build', 'xcuserdata', 'xcshareddata'))
            for f in sorted(files):
                path = os.path.relpath(f'{folder}/{f}', ROOT)
                if f != '.DS_Store' and f not in ('Info.plist', 'Makista.entitlements') and not (top == 'Makista' and is_left_out(path, patterns)): yield path
    yield 'Makista.xcodeproj/xcshareddata/xcschemes/Makista App Store.xcscheme'


def converted(path, data):
    """The bytes a file has in the edition. Nil bytes and pictures go through as they are."""
    if path.endswith('.swift'): return swift(data.decode('utf8'), path).encode()
    if path.endswith('.pbxproj'): return data.replace(b'knownRegions = (en, fa, Base)', b'knownRegions = (en, Base)')
    if path.endswith('.xcconfig'): return re.sub(rb'(?m)^//.*$', b'', data)
    return data


def problems_in(path, data):
    found = [(0, what) for _, what in leftovers(path)]
    if path.endswith(('.png', '.icns', '.pdf', '.jpg')): return found
    try: return found + leftovers(data.decode('utf8'))
    except UnicodeDecodeError: return found + leftovers(data.decode('utf16'))


def copy(target):
    if os.path.commonpath([os.path.abspath(target), ROOT]) == ROOT: raise Stop('The copy needs a folder outside the sources')
    known, bad = set(), []
    for path in project_files():
        data = converted(path, read(f'{ROOT}/{path}'))
        bad += [f'{path}:{n}: {what}' for n, what in problems_in(path, data)]
        place = f'{target}/{path}'; known.add(path)
        # Files that are the same keep their date, so the next build is quick.
        if not (os.path.isfile(place) and read(place) == data):
            os.makedirs(os.path.dirname(place), exist_ok=True)
            with open(place, 'wb') as f: f.write(data)
    for top in ('Makista', 'MakistaKit', 'Config', 'Makista.xcodeproj'):
        for folder, _, files in os.walk(f'{target}/{top}'):
            for f in files:
                path = os.path.relpath(f'{folder}/{f}', target)
                if path not in known and '/.build/' not in path and 'xcuserdata' not in path and 'xcworkspace' not in path: os.remove(f'{target}/{path}')
    if bad: raise Stop('\n'.join(bad))
    print(f'EDITION: {sum(p.endswith(".swift") for p in known)} Swift files in English at {target}')

# ---------------------------------------------------------------- The finished app
#
# Swift keeps a string of up to 15 bytes inside the instructions that use it, so no search of a finished binary can promise to see it.
# The check of the sources in `copy` is what rules those out; this one finds longer strings, names, and whatever came in on another way.

def runs(data, least):
    """Arabic script in bytes of any kind: `least` letters in a row, as UTF-8 or UTF-16. Two at least differ, as pictures repeat bytes."""
    utf8 = rb'(?:[\xd8-\xdb][\x80-\xbf]|\xef(?:\xad[\x90-\xbf]|[\xae-\xb6\xb9\xba][\x80-\xbf]|\xb7[\x80-\xbf]|\xbb[\x80-\xbc])|\xe2\x80\x8c){%d,}' % least
    for pattern, code in ((utf8, 'utf-8'), (rb'(?:[\x00-\xff]\x06){%d,}' % least, 'utf-16-le'), (rb'(?:\x06[\x00-\xff]){%d,}' % least, 'utf-16-be')):
        for m in re.finditer(pattern, data, re.S):
            text = m.group().decode(code, 'ignore')
            if len(set(text)) > 1 and all(c.isalnum() or c == '\u200c' for c in text): yield text[:40]


def words_in(data):
    """The names that hold one of the words, as plain text or with two bytes a letter."""
    for a in ADDRESSES: data = data.replace(a.encode(), b' ' * len(a))
    names, pattern = set(), re.compile(rb'(?:' + WORDS.encode() + rb'|fa\.lproj)')
    for text in (data, data[::2], data[1::2]) if b'\0' in data else (data,):
        small = text.lower()
        for m in pattern.finditer(small):
            a, b = m.span()
            while a > 0 and 0x20 < text[a - 1] < 0x7F and b - a < 200: a -= 1
            while b < len(text) and 0x20 < text[b] < 0x7F and b - a < 200: b += 1
            names.add(text[a:b].decode('latin1'))
    return sorted(names - set(ALLOWED))


def slices(data):
    """(name, start, size) of each kind of processor in a Mach-O file; nothing for other files."""
    kinds = {0x01000007: 'x86_64', 0x0100000C: 'arm64'}
    if data[:4] == b'\xca\xfe\xba\xbe':
        for i in range(struct.unpack('>I', data[4:8])[0]):
            kind, _, start, size, _ = struct.unpack('>5I', data[8 + i * 20:28 + i * 20]); yield kinds.get(kind, hex(kind)), start, size
    elif data[:4] == b'\xcf\xfa\xed\xfe': yield kinds.get(struct.unpack('<I', data[4:8])[0], '?'), 0, len(data)


def sections(data):
    """(segment, section, bytes) of one 64-bit Mach-O, and the names of its symbols."""
    at, count = 32, struct.unpack('<I', data[16:20])[0]
    for _ in range(count):
        command, size = struct.unpack('<2I', data[at:at + 8])
        if command == 0x19:
            for i in range(struct.unpack('<I', data[at + 64:at + 68])[0]):
                s = at + 72 + i * 80
                name, segment = (data[s + k:s + k + 16].rstrip(b'\0').decode() for k in (0, 16))
                length, offset = struct.unpack('<QI', data[s + 40:s + 52])
                kind = struct.unpack('<I', data[s + 64:s + 68])[0] & 0xFF
                if offset and kind not in (1, 12): yield segment, name, data[offset:offset + length]
        if command == 0x02:
            offset, length = struct.unpack('<2I', data[at + 16:at + 24]); yield 'symbols', 'names', data[offset:offset + length]
        at += size


def look_through_binary(data):
    for processor, start, size in slices(data):
        part = data[start:start + size]
        for name in words_in(part): yield f'{processor}: {name}'
        for segment, name, content in sections(part):
            # Instructions are not text; two letters in a row turn up in them by chance.
            if name in ('__text', '__stubs', '__unwind_info', '__eh_frame', '__objc_stubs'): continue
            if name in ('__cstring', '__swift5_reflstr', '__oslogstring', '__objc_methname', '__objc_classname') or segment == 'symbols':
                hits = [t.decode('utf8', 'ignore') for t in content.split(b'\0') if re.search(ARABIC, t.decode('utf8', 'ignore'))]
            elif name == '__ustring': hits = [t for t in content.decode('utf-16-le', 'ignore').split('\0') if re.search(ARABIC, t)]
            else: hits = list(runs(content, 3))
            for text in hits[:5]: yield f'{processor}, {name}: {text[:60]}'
            if len(hits) > 5: yield f'{processor}, {name}: and {len(hits) - 5} more'


def look_through_names(data):
    """The names for crash reports. Compressed names of Swift mix upper and lower case at random, so a word counts only in a usual spelling."""
    usual = re.compile('|'.join(f'{w}|{w.capitalize()}|{w.upper()}' for w in ('persian', 'farsi', 'abolfazlirani', 'shamsi', 'jalali')) + '|[Pp]arsi(?!ng)|fa[.]lproj')
    for processor, start, size in slices(data):
        for segment, name, content in sections(data[start:start + size]):
            if name != '__debug_str' and segment != 'symbols': continue
            for text in content.decode('utf8', 'ignore').split('\0'):
                if (usual.search(text) or re.search(ARABIC, text)) and text not in APPLE_HEADERS: yield f'{processor}, {name}: {text[:120]}'


def flat(value):
    if isinstance(value, dict): return ' '.join(f'{flat(k)} {flat(v)}' for k, v in value.items())
    if isinstance(value, (list, tuple)): return ' '.join(map(flat, value))
    return value.decode('utf8', 'ignore') if isinstance(value, bytes) else str(value)


def look_through(path):
    """What is wrong with one finished file."""
    data = read(path)
    if any(slices(data)) and '.dSYM/' in path: yield from look_through_names(data); return
    if any(slices(data)): yield from look_through_binary(data); return
    yield from words_in(data)
    if data[:8] == b'bplist00' or path.endswith(('.plist', '.strings', '.xcprivacy', '.stringsdict')):
        try: text = flat(plistlib.loads(data))
        except Exception: text = data.decode('utf-16' if data[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf8', 'ignore')
        for _, what in leftovers(text): yield what
    elif path.endswith('.car'):
        # The catalogue is packed; Apple's tool lists the names in it.
        for _, what in leftovers(subprocess.run(['xcrun', 'assetutil', '--info', path], capture_output=True, text=True).stdout): yield what
        yield from runs(data, 5)
    else:
        try:
            if m := re.search(ARABIC, data.decode('utf8')): yield f'Arabic script: {m.group()}'
        except UnicodeDecodeError: yield from runs(data, 5)


def scan(paths):
    bad, count = [], 0
    for top in paths:
        if not os.path.exists(top): raise Stop(f'Nothing at {top}')
        files = [top] if os.path.isfile(top) else [f'{folder}/{f}' for folder, folders, names in os.walk(top) for f in names + [d for d in folders if d.endswith('.lproj')]]
        for path in sorted(files):
            short = os.path.relpath(path, os.path.dirname(os.path.abspath(top)))
            inside = os.path.relpath(path, top)
            for _, what in leftovers(inside): bad.append(f'{short}: in its name, {what}')
            if os.path.isdir(path) or os.path.islink(path): continue
            count += 1
            bad += [f'{short}: {what}' for what in dict.fromkeys(look_through(path))]
            if path.endswith('.app/Contents/Info.plist'):
                info = plistlib.loads(read(path))
                if info.get('CFBundleLocalizations') != ['en'] or info.get('CFBundleDevelopmentRegion') != 'en': bad.append(f'{short}: other languages than English')
        for folder, folders, _ in os.walk(top):
            bad += [f'{os.path.relpath(folder, top)}/{d}: another language' for d in folders if d.endswith('.lproj') and d not in ('en.lproj', 'Base.lproj')]
    for line in bad[:60]: print(f'FOUND  {line}')
    if len(bad) > 60: print(f'FOUND  and {len(bad) - 60} more')
    if bad: raise Stop('LANGUAGE: not only English')
    print(f'LANGUAGE: only English, {count} files')


def texts(paths):
    bad = []
    for path in paths:
        text = read(path).decode()
        for a in ADDRESSES: text = text.replace(a, '')
        bad += [f'{path}:{n}: {what}' for n, what in leftovers(os.path.basename(path)) + leftovers(text)]
    if bad: raise Stop('\n'.join(bad))
    print(f'LANGUAGE: only English, {len(paths)} texts')


if __name__ == '__main__':
    try:
        what, *rest = sys.argv[1:] or ['']
        if what == 'copy' and len(rest) == 1: copy(rest[0])
        elif what == 'scan' and rest: scan(rest)
        elif what == 'texts' and rest: texts(rest)
        else: raise Stop(__doc__)
    except Stop as problem: sys.exit(str(problem))
