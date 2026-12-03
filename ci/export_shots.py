'''Export named PNGs from XCTest. Works without an App Store metadata directory.'''
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

LANGUAGES = ('en', 'zh-Hans', 'zh-Hant', 'ja')
SCENES = ('01-home', '02-adjust', '03-digital', '04-print', '05-custom')
EXPECTED = {f'store-{language}-{scene}' for language in LANGUAGES for scene in SCENES}
SAMPLE_IDS = tuple(f'{group}{index}' for group in 'MP' for index in range(1, 7))
COLORS = ('white', 'blue', 'red')
EFFECTS = {f'effect-{sample}-{color}' for sample in SAMPLE_IDS for color in COLORS}
SHOT = re.compile(r'(?:store-[a-zA-Z-]+-\d\d-[a-z0-9-]+|effect-[MP][1-6]-(?:white|blue|red))(?=[_.\s]|$)')
PNG = b'\x89PNG\r\n\x1a\n'


def export_manifest(source: Path, destination: Path, *, effects: bool = False,
                    require_store: bool = False) -> set[str]:
    manifest = json.loads((source / 'manifest.json').read_text(encoding='utf-8'))
    wanted = EFFECTS if effects else EXPECTED
    files = {}
    for test in manifest:
        for attachment in test.get('attachments', []):
            match = SHOT.search(attachment.get('suggestedHumanReadableName', ''))
            if not match or match.group() not in wanted:
                continue
            name = match.group()
            if name in files:
                raise ValueError(f'Duplicate XCTest attachment: {name}')
            filename = attachment['exportedFileName']
            file = source / filename
            if file.resolve().parent != source.resolve():
                raise ValueError(f'Invalid attachment path: {filename}')
            with file.open('rb') as stream:
                if stream.read(8) != PNG:
                    raise ValueError(f'Expected PNG in attachment: {name}')
            files[name] = file
    if (effects or require_store or files) and (missing := wanted - files.keys()):
        raise ValueError('Missing XCTest attachments: ' + ', '.join(sorted(missing)))
    target = destination / 'effect' if effects else destination
    target.mkdir(parents=True, exist_ok=True)
    for name, file in files.items():
        shutil.copy2(file, target / (name + '.png'))
    return set(files)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('xcresult', type=Path)
    parser.add_argument('destination', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--effects', action='store_true')
    mode.add_argument('--require-store', action='store_true')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory)
        subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(args.xcresult),
                        '--output-path', directory], check=True)
        names = export_manifest(source, args.destination, effects=args.effects, require_store=args.require_store)
    print(f'Exported {len(names)} named PNG attachments')


if __name__ == '__main__':
    main()
