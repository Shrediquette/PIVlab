"""Writes +piv_rust/rust_mex_licenses.txt: licence texts of all packages inside of rust_mex. Run after a change of Cargo.toml:
cargo tree --prefix none -e normal --format "{p}|{l}" > tree.txt
python make_licenses.py tree.txt"""
import glob, os, re, sys

registry = glob.glob(os.path.expanduser('~/.cargo/registry/src/*/'))[0]
packages = set()
for line in open(sys.argv[1], encoding='utf-8'):
    m = re.match(r'(\S+) v(\S+?)( \(proc-macro\))?( \(\*\))?\|(.*)', line)
    if m and not m[3]:  # proc-macro: only used while building
        packages.add((m[1], m[2], m[5].replace(' (*)', '').strip()))
# only needed by packages that are used while building
packages = [p for p in packages if p[0] not in ('syn', 'quote', 'proc-macro2', 'unicode-ident', 'litrs')]

texts = {}
for name, version, licence in sorted(packages):
    files = [f for f in glob.glob(os.path.join(registry, name + '-' + version, '*')) if re.match(r'(?i)(licen[sc]e|copying)', os.path.basename(f)) and os.path.isfile(f)]
    order = ['mit', 'isc', 'zlib', 'apache']
    files.sort(key=lambda f: next((i for i, o in enumerate(order) if o in os.path.basename(f).lower()), 1))
    if not files:
        print('no licence file:', name, version, licence)
        text = 'License: ' + licence + ' (the package contains no licence text)'
    else:
        text = open(files[0], encoding='utf-8', errors='replace').read().replace('\r\n', '\n').strip('\n')
    texts.setdefault(text, []).append(name + '-' + version)

line = '=' * 80
with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '+piv_rust', 'rust_mex_licenses.txt'), 'w', encoding='utf-8', newline='\n') as f:
    f.write('rust_mex contains these open-source Rust packages (licence texts below), and the Rust standard library\n'
            '(MIT or Apache-2.0 license, Copyright (c) The Rust Project Contributors, https://www.rust-lang.org).\n')
    for text, names in sorted(texts.items(), key=lambda t: t[1][0]):
        f.write('\n' + line + '\n' + ', '.join(names) + '\n' + line + '\n' + text + '\n')
print(len(packages), 'packages,', len(texts), 'texts')
