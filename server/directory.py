"""Secondary pharmacy directory. Only use an exact product and a complete public section."""
import html
import re
import time

from server import grls

SITE = 'https://apteka.ru'
INDEX = SITE + '/sitemap-product.xml'
_TRANSLIT = dict(zip('абвгдеёжзийклмнопрстуфхцчшщъыьэюя',
                     'a b v g d e e zh z i j k l m n o p r s t u f x cz ch sh shh _ y _ e yu ya'.split()))
_index = ()
_refresh = 0


def slug(value):
    return re.sub('[^a-z0-9]+', '-', ''.join(_TRANSLIT.get(c, c) for c in grls.norm(value))).strip('-')


def candidates(product, fetch):
    global _index, _refresh
    name, form, strength, _ = product
    prefix = slug(name)
    if not prefix or not strength:
        return []
    if time.monotonic() >= _refresh:
        raw = fetch(INDEX, timeout=5, limit=16000000).decode('utf-8-sig')
        if not raw.rstrip().endswith('</urlset>'):
            return []
        _index = tuple(dict.fromkeys(re.findall(
            r'<loc>https://apteka\.ru/product/([a-z0-9-]+-[a-f0-9]{24})/</loc>', raw)))
        _refresh = time.monotonic() + 86400
    strength_slug = slug(strength)
    options = [path for path in _index if path.startswith(prefix + '-')]
    options.sort(key=lambda s: (strength_slug not in re.sub('-+', '-', s), slug(form) not in s))
    return options[:3]


def clean(value):
    return ' '.join(html.unescape(re.sub('<[^>]*>', '', value)).split())


def section(page, product):
    name, form, strength, reg = product
    regs = {grls.registration(s) for s in re.findall(r'"srtNum":"([^"]+)"', page)}
    if not reg or regs != {grls.registration(reg)}:
        return None
    h1 = re.search(r'<h1\b[^>]*>(.*?)</h1>', page, re.S)
    if not h1:
        return None
    title = grls.norm(clean(h1[1]))
    if not title.startswith(grls.norm(name) + ' '):
        return None

    def attribute(label):
        m = re.search('>' + label + r'</dt>\s*<dd[^>]*>(.*?)</dd>', page, re.S)
        return clean(m[1]) if m else ''

    if (grls.norm(attribute('Форма выпуска')) != grls.norm(form) or
            not strength or grls.dose(attribute('Дозировка')) != grls.dose(strength)):
        return None
    block = re.search(r'>Способ применения и дозы</h3>\s*(?:<!--.*?-->)?\s*'
                      r'<div[^>]*>\s*<dl>(.*?)</dl>', page, re.S)
    if not block or re.search(r'<(table|img|sup|sub|script)\b', block[1], re.I):
        return None
    lines = re.findall(r'<dd\b[^>]*>(.*?)</dd>', block[1], re.S)
    if not lines or len(lines) != block[1].count('<dd'):
        return None
    text = '\n\n'.join(clean(s) for s in lines if clean(s))
    if (not 40 <= len(text) <= 5000 or text.endswith(('…', '...')) or
            re.search('�|см\\. инструкц|см\\. таблиц|<[^>]+>', text, re.I)):
        return None
    return text


def lookup(product, fetch):
    deadline = time.monotonic() + 10
    for path in candidates(product, fetch):
        left = deadline - time.monotonic()
        if left <= 0:
            break
        url = SITE + '/product/' + path + '/'
        try:
            page = fetch(url, timeout=min(4, left)).decode('utf-8-sig')
        except OSError as err:
            if getattr(err, 'code', None) == 429:
                break
            continue
        text = section(page, product)
        if text:
            return dict(source=url, instruction=text, kind='external')
    return None
