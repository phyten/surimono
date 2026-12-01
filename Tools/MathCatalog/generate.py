#!/usr/bin/env python3
"""Regenerate SwaTexCatalog.generated.swift from the pinned SwaTex checkout.

python3 Tools/MathCatalog/generate.py [--checkout DIR] [--output FILE]

SwaTex keeps its function registry, builtin macros, symbol table and environments
internal. This script copies the pinned sources into a temporary package, adds one
file to that copy that prints those tables as JSON from inside the module, and writes
the result as Swift literals. The app never reads SwaTex's sources at run time, and
the shipped SwaTex is not changed.

Run it after `swift package resolve` in Packages/SurimonoKit (the checkout lives in
.build/checkouts/SwaTex). It refuses a checkout whose revision differs from
Package.resolved. After raising SwaTex, run it, then `make test-formats`:
SwaTexCatalogTests fails until every function macro has an audited behaviour in
SwaTexCatalog.swift and every catalogued command still renders.
"""
import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT / 'Packages/SurimonoKit'
DEFAULT_CHECKOUT = PACKAGE / '.build/checkouts/SwaTex'
DEFAULT_OUTPUT = PACKAGE / 'Sources/SurimonoFormats/SwaTexCatalog.generated.swift'
GENERATOR_VERSION = 1

DUMP = r'''
import Foundation

public enum SurimonoCatalogDump {
    public static func json() -> String {
        var functions: [[String: Any]] = []
        for (name, spec) in Functions.registry {
            functions.append([
                "name": name, "nodeType": spec.nodeType, "arguments": spec.numArgs,
                "optional": spec.numOptionalArgs,
                "kinds": spec.argTypes.map { $0.map { "\($0)" } } ?? NSNull(),
                "math": spec.allowedInMath, "text": spec.allowedInText, "infix": spec.infix,
                "primitive": spec.primitive,
            ])
        }
        var templates: [[String: Any]] = []
        for (name, template) in MacroExpander.builtinTextMacros {
            templates.append(["name": name, "template": template])
        }
        var functionMacros: [String] = []
        for (name, definition) in MacroExpander.builtinMacroTable {
            switch definition {
            case .function: functionMacros.append(name)
            case .text(let template): templates.append(["name": name, "template": template])
            case .tokens: break
            }
        }
        var symbols: [[String: Any]] = []
        for entry in SymbolsData.symbols {
            symbols.append(["name": entry.name, "mode": Int(entry.mode), "group": entry.group])
        }
        var environments: [[String: Any]] = []
        for (name, spec) in Environments.registry {
            environments.append(["name": name, "arguments": spec.numArgs, "optional": spec.numOptionalArgs])
        }
        let object: [String: Any] = [
            "functions": functions, "templates": templates, "functionMacros": functionMacros,
            "symbols": symbols, "environments": environments, "implicit": Array(implicitCommands),
        ]
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
}
'''

PACKAGE_SWIFT = '''// swift-tools-version: 6.1
import PackageDescription
let package = Package(
    name: "CatalogDump",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "SwaTex"),
        .executableTarget(name: "Dump", dependencies: ["SwaTex"]),
    ],
    swiftLanguageModes: [.v6]
)
'''


def pinned_revision():
    resolved = json.loads((PACKAGE / 'Package.resolved').read_text())
    for pin in resolved['pins']:
        if pin['identity'] == 'swatex':
            return pin['state']['version'], pin['state']['revision']
    sys.exit('SwaTex is not pinned in Package.resolved')


def git(checkout, *args):
    return subprocess.run(['git', '-C', str(checkout), *args], check=True, capture_output=True,
                          text=True).stdout.strip()


def source_hash(sources):
    digest = hashlib.sha256()
    for path in sorted(sources.rglob('*.swift')):
        digest.update(str(path.relative_to(sources)).encode())
        digest.update(path.read_bytes())
    return digest.hexdigest()


def function_macro_sources(expander):
    """The closure text of each `m["\\name"] = .function { ... }`, so the catalog records
    a fingerprint of the code that the hand-audited behaviour table describes."""
    text = expander.read_text()
    result = {}
    for match in re.finditer(r'm\["((?:[^"\\]|\\.)*)"\] = \.function \{', text):
        depth = 1
        index = match.end()
        while depth and index < len(text):
            depth += {'{': 1, '}': -1}.get(text[index], 0)
            index += 1
        name = match.group(1).encode().decode('unicode_escape')
        result[name] = text[match.end():index - 1]
    # A loop can register one closure under several names.
    for match in re.finditer(r'for name in \[([^\]]*)\] \{\s*m\[name\] = \.function \{', text):
        depth = 1
        index = match.end()
        while depth and index < len(text):
            depth += {'{': 1, '}': -1}.get(text[index], 0)
            index += 1
        for raw in re.findall(r'"((?:[^"\\]|\\.)*)"', match.group(1)):
            result[raw.encode().decode('unicode_escape')] = text[match.end():index - 1]
    return result


ARGUMENT_READING = {
    'Parser/MacroExpander.swift': ['consumeSpaces', 'consumeArg', 'consumeArgs', 'scanArgument'],
    'Parser/Parser.swift': ['parseGroup', 'parseArguments', 'parseGroupOfType', 'parseArgumentGroup'],
}


def argument_reading_fingerprint(sources):
    """The code that decides how arguments are read. MathArgumentTracker follows it, so a change must be
    audited before the catalog is accepted."""
    digest = hashlib.sha256()
    for file, names in ARGUMENT_READING.items():
        text = (sources / file).read_text()
        for name in names:
            match = re.search(r'func ' + name + r'\(', text)
            if not match:
                sys.exit(f'{file}: func {name} not found')
            start = text.index('{', match.end())
            depth, index = 1, start + 1
            while depth and index < len(text):
                depth += {'{': 1, '}': -1}.get(text[index], 0)
                index += 1
            digest.update(text[match.start():index].encode())
    return digest.hexdigest()[:16]


def swift_string(value):
    # A raw string whose delimiter cannot occur in the value: `\#` would begin an escape in #"..."#.
    hashes = 1
    while ('"' + '#' * hashes) in value or ('\\' + '#' * hashes) in value:
        hashes += 1
    return '#' * hashes + '"' + value + '"' + '#' * hashes


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--checkout', type=Path, default=DEFAULT_CHECKOUT)
    parser.add_argument('--output', type=Path, default=DEFAULT_OUTPUT)
    options = parser.parse_args()

    version, revision = pinned_revision()
    actual = git(options.checkout, 'rev-parse', 'HEAD')
    if actual != revision:
        sys.exit(f'{options.checkout} is at {actual}, Package.resolved pins {revision}')
    if git(options.checkout, 'status', '--porcelain', '--untracked-files=no'):
        sys.exit(f'{options.checkout} has local changes; the catalog describes the pinned commit only')

    with tempfile.TemporaryDirectory() as work:
        work = Path(work)
        # The pinned commit's tree, not the working copy, so a local edit cannot enter the catalog.
        archive = subprocess.run(['git', '-C', str(options.checkout), 'archive', revision, 'Sources/SwaTex'],
                                 check=True, capture_output=True).stdout
        subprocess.run(['tar', '-x', '-C', str(work)], input=archive, check=True)
        sources = work / 'Sources/SwaTex'
        fingerprint = source_hash(sources)
        reading = argument_reading_fingerprint(sources)
        closures = function_macro_sources(sources / 'Parser/MacroExpander.swift')
        closures.update(function_macro_sources(sources / 'Parser/MhChem.swift'))
        (work / 'Sources/SwaTex/SurimonoCatalogDump.swift').write_text(DUMP)
        (work / 'Sources/Dump').mkdir(parents=True)
        (work / 'Sources/Dump/main.swift').write_text('import SwaTex\nprint(SurimonoCatalogDump.json())\n')
        (work / 'Package.swift').write_text(PACKAGE_SWIFT)
        output = subprocess.run(['swift', 'run', '-c', 'release', '--package-path', str(work), 'Dump'],
                                check=True, capture_output=True, text=True).stdout
    data = json.loads(output.strip().splitlines()[-1])

    lines = [
        '// swift-format-ignore-file',
        '// Generated by Tools/MathCatalog/generate.py. Do not edit.',
        f'// SwaTex {version} ({revision}), sources {fingerprint}, generator {GENERATOR_VERSION}.',
        '',
        'extension SwaTexCatalog {',
        f'    static let version = "{version}"',
        f'    static let revision = "{revision}"',
        f'    static let sourceHash = "{fingerprint}"',
        '    /// The code that reads arguments, which `MathArgumentTracker` follows.',
        f'    static let argumentReading = "{reading}"',
        '',
        '    /// The parser\'s function registry.',
        '    static let functions: [String: Function] = [',
    ]
    for item in sorted(data['functions'], key=lambda f: f['name']):
        kinds = 'nil' if item['kinds'] is None else '[' + ', '.join('.' + k for k in item['kinds']) + ']'
        lines.append(
            f'        {swift_string(item["name"])}: Function(node: "{item["nodeType"]}", arguments: {item["arguments"]}, '
            f'optional: {item["optional"]}, kinds: {kinds}, math: {str(item["math"]).lower()}, '
            f'text: {str(item["text"]).lower()}, infix: {str(item["infix"]).lower()}, '
            f'primitive: {str(item["primitive"]).lower()}),')
    lines += ['    ]', '', '    /// Builtin macros whose meaning is a token template.', '    static let templates: [String: String] = [']
    seen = set()
    for item in sorted(data['templates'], key=lambda t: t['name']):
        if item['name'] in seen:
            continue
        seen.add(item['name'])
        lines.append(f'        {swift_string(item["name"])}: {swift_string(item["template"])},')
    lines += ['    ]', '',
              '    /// Builtin macros implemented as code, with a fingerprint of that code. `functionMacroBehaviour`',
              '    /// in SwaTexCatalog.swift must describe each one.',
              '    static let functionMacros: [String: String] = [']
    for name in sorted(data['functionMacros']):
        body = closures.get(name)
        digest = hashlib.sha256(body.encode()).hexdigest()[:16] if body is not None else 'unknown'
        lines.append(f'        {swift_string(name)}: "{digest}",')
    lines += ['    ]', '']
    for mode, label in [(0, 'mathSymbols'), (1, 'textSymbols')]:
        names = sorted({s['name'] for s in data['symbols'] if s['mode'] == mode and s['name'].startswith('\\')})
        lines.append(f'    static let {label}: Set<String> = [')
        for name in names:
            lines.append(f'        {swift_string(name)},')
        lines += ['    ]', '']
    lines.append('    static let environments: [String: (arguments: Int, optional: Int)] = [')
    for item in sorted(data['environments'], key=lambda e: e['name']):
        lines.append(f'        {swift_string(item["name"])}: ({item["arguments"]}, {item["optional"]}),')
    lines += ['    ]', '']
    lines.append('    static let implicitCommands: Set<String> = [' +
                 ', '.join(swift_string(n) for n in sorted(data['implicit'])) + ']')
    lines.append('}')
    options.output.write_text('\n'.join(lines) + '\n')
    print(f'{options.output}: {len(data["functions"])} functions, {len(seen)} templates, '
          f'{len(data["functionMacros"])} function macros, {len(data["symbols"])} symbols, '
          f'{len(data["environments"])} environments')


if __name__ == '__main__':
    main()
