import base64
import os
from email.utils import parsedate_to_datetime
from pathlib import Path
import re
import subprocess
import sys
from xml.etree import ElementTree as ET

SPARKLE = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
path, old, tag, build, minimum, channel, archive, signature = sys.argv[1:]
feed = ET.parse(path)
entries = feed.findall('./channel/item')
previous = ET.parse(old).findall('./channel/item') if Path(old).exists() else []


def value(item, field):
    return item.findtext(SPARKLE + field)


def enclosure(item):
    result = item.find('enclosure')
    if result is None:
        raise ValueError('Appcast item has no enclosure.')
    return result.attrib


def record(item):
    return (value(item, 'version'), value(item, 'shortVersionString'), value(item, 'channel'),
            value(item, 'minimumSystemVersion'), item.findtext('pubDate'), enclosure(item),
            item.findtext('description'))


version = tag[1:]
matches = [item for item in entries if value(item, 'version') == build]
if len(matches) != 1 or len({value(item, 'version') for item in entries}) != len(entries):
    raise ValueError('Update build numbers must be unique.')
if any(record(item) not in [record(new) for new in entries] for item in previous):
    raise ValueError('A published appcast entry was changed or lost.')
item = matches[0]
asset = enclosure(item)
asset_url = f'https://github.com/matthewjrallen/unmoor/releases/download/{tag}/{Path(archive).name}'
expected = (version, channel or None, minimum, asset_url, str(Path(archive).stat().st_size), signature)
actual = (value(item, 'shortVersionString'), value(item, 'channel'), value(item, 'minimumSystemVersion'),
          asset.get('url'), asset.get('length'), asset.get(SPARKLE + 'edSignature'))
if actual != expected or not item.findtext('description'):
    raise ValueError(f'The generated item does not match {tag}: {actual}')
for item in entries:
    asset = enclosure(item)
    parsedate_to_datetime(item.findtext('pubDate'))
    if len(base64.b64decode(asset[SPARKLE + 'edSignature'], validate=True)) != 64 or int(asset['length']) <= 0:
        raise ValueError('Missing or malformed update signature or length.')
    if not re.fullmatch(r'https://github\.com/matthewjrallen/unmoor/releases/download/v[\d.]+/Unmoor-[\d.]+\.zip', asset['url']):
        raise ValueError('Unexpected update download URL.')
    if os.getenv('UNMOOR_VERIFY_APPCAST_FLAGS') != '--offline':
        subprocess.run(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--range', '0-0', '--max-time', '45', '--retry', '2', '-o', '/dev/null', asset['url']], check=True)
