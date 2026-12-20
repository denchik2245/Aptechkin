"""Find a matching manufacturer PDF using Renewal's public product search."""
import html
import re
import subprocess
import time
from urllib.parse import quote, urlencode

from server import grls

SITE = 'https://www.renewal.ru'


def matches(raw, product):
    name, form, strength, reg = product
    lines = [grls.norm(line) for line in raw[:1800].splitlines()]
    registration = 'регистрационный номер: '
    if not any(line.startswith(registration) and grls.registration(line[len(registration):])
               == grls.registration(reg) for line in lines):
        return False
    if ('торговое наименование: ' + grls.norm(name) not in lines or
            'лекарственная форма: ' + grls.norm(form) not in lines):
        return False
    # Match the entire active ingredient amount, never an excipient or a substring.
    for line in lines:
        if line.startswith('действующее вещество:'):
            value = re.split(' [—–-] ', line.split(';')[0])[-1]
            return grls.dose(re.sub(r'(?<=\d)[.,]0+(?=\s)', '', value)) == grls.dose(strength)
    return False


def lookup(product, fetch):
    name, _, strength, _ = product
    if not strength or 'реневал' not in grls.norm(name):
        return None
    end = time.monotonic() + 8

    def get(path):
        remaining = end - time.monotonic()
        if remaining <= 0:
            raise TimeoutError()
        return fetch(SITE + path, timeout=min(remaining, 4))

    search = get('/search/?' + urlencode({'q': name})).decode('utf-8-sig')
    results = re.findall(r'href="(/products/[\w-]+/)"\s+class="results__link"[^>]*>\s*'
                         r'<h3[^>]*>(.*?)</h3>', search, re.S)
    count = 0
    for path, title in results:
        label = html.unescape(re.sub('<[^>]*>', '', title))
        if grls.norm(label.split('№')[0]) != grls.norm(name + ' ' + strength):
            continue
        count += 1
        if count > 2:
            break
        page = get(path).decode('utf-8-sig')
        link = re.search(r'<a\s+class="document-link"[^>]*href="(/upload/iblock/[\w%./ -]+\.pdf)"', page, re.I)
        if not link or '..' in link[1]:
            continue
        path = quote(link[1], safe='/%')
        pdf = get(path)
        if not pdf.startswith(b'%PDF-') or len(pdf) >= 5000000:
            continue
        raw = subprocess.run(['pdftotext', '-l', '60', '-enc', 'UTF-8', '-', '-'], input=pdf,
                             capture_output=True, timeout=4, check=True).stdout.decode()
        if matches(raw, product):
            return {'source': SITE + path, 'kind': 'manufacturer'}, grls.sections(raw, product)
    return None
