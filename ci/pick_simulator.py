'''Select an available iPhone, preferring the newest iOS runtime.'''
import json
import sys

want_promax = '--promax' in sys.argv
devices = json.load(sys.stdin)['devices']
best = None
for runtime, items in devices.items():
    if 'iOS-' not in runtime:
        continue
    version = tuple(int(part) for part in runtime.rsplit('iOS-', 1)[-1].split('-') if part.isdigit())
    for item in items:
        if not (item.get('isAvailable') and item['name'].startswith('iPhone')):
            continue
        key = (version, want_promax and 'Pro Max' in item['name'])
        if best is None or key > best[0]:
            best = (key, item['udid'], item['name'])
if best is None:
    sys.exit('No available iPhone simulator')
print(best[1])
print('Selected:', best[2], file=sys.stderr)
