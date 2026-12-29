import json, os, datetime
repo, run = os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_RUN_NUMBER']
base = f'https://github.com/{repo}/releases'
json.dump({'name': 'Prism', 'identifier': 'com.example.prism.source', 'apps': [{
  'name': 'Prism', 'bundleIdentifier': 'com.example.Prism', 'developerName': repo.split('/')[0],
  'localizedDescription': 'Your songs, your playlists, all behind a bit of glass.',
  'iconURL': f'{base}/latest/download/icon.png',
  'versions': [{'version': f'1.0.{run}', 'buildVersion': run, 'date': datetime.date.today().isoformat(),
    'downloadURL': f'{base}/download/build-{run}/Prism.ipa', 'size': os.path.getsize('Prism.ipa'), 'minOSVersion': '26.0'}],
  'appPermissions': {'entitlements': [], 'privacy': {}}}], 'news': []}, open('source.json', 'w'), indent=2)
