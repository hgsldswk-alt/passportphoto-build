'''Build single-app export options from CI settings.'''
import os
from pathlib import Path
import plistlib
import sys

data = plistlib.loads(Path(__file__).with_name('ExportOptions.plist').read_bytes())
data['teamID'] = os.environ['TEAM_ID']
bundle = os.environ.get('APP_ID', 'com.hgsldswk.passportphoto')
profile = os.environ.get('APP_PROFILE', 'PassportPhoto AppStore')
data['provisioningProfiles'] = {bundle: profile}
sys.stdout.buffer.write(plistlib.dumps(data))
