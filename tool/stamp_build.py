"""Stamps a deploy's version onto the URLs of the app's code.

    python tool/stamp_build.py build/web <version>

jahnchoi.com is served through Cloudflare, which caches .js files at its
edge and tells browsers to keep them for 4 hours, and Flutter's file names
never change between builds. So after a deploy, people kept getting the old
main.dart.js. The page itself (index.html) isn't cached, so giving it
`flutter_bootstrap.js?v=<version>`, and that file `main.dart.js?v=<version>`,
makes every deploy load fresh code. (The app adds the same ?v= to the sound
files itself, from --dart-define=BUILD=<version>.)
"""
import pathlib
import sys


def stamp(path, old, new):
    text = path.read_bytes().decode('utf-8')
    if text.count(old) != 1:
        sys.exit(f'{path}: expected {old!r} exactly once, found {text.count(old)}')
    path.write_bytes(text.replace(old, new).encode('utf-8'))


def main():
    web, version = pathlib.Path(sys.argv[1]), sys.argv[2]
    stamp(web / 'index.html', 'src="flutter_bootstrap.js"',
          f'src="flutter_bootstrap.js?v={version}"')
    stamp(web / 'flutter_bootstrap.js', '"mainJsPath":"main.dart.js"',
          f'"mainJsPath":"main.dart.js?v={version}"')
    print(f'stamped {web} with v={version}')


if __name__ == '__main__':
    main()
