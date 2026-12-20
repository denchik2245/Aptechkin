"""Read the public Ministry of Health search form and its instruction dialog."""
import html
import json
import re
import time
from functools import lru_cache
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import HTTPCookieProcessor, HTTPRedirectHandler, Request, build_opener

from server.auth import ApiError

BASE = 'https://grls.minzdrav.gov.ru/'
CATALOG = Path(__file__).resolve().parents[1] / 'assets/drug_catalog/mdlp_catalog.json'


class RegistryRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if newurl.startswith(BASE):
            return super().redirect_request(req, fp, code, msg, headers, newurl)
        return None


def norm(s):
    return ' '.join(s.casefold().replace('ё', 'е').replace('®', '').replace('™', '')
                    .replace('–', '-').replace('‑', '-').replace('−', '-').split())


def dose(s):
    return norm(s).replace(',', '.').replace(' ', '')


def registration(s):
    return norm(s).replace('№', 'n').replace(' ', '')


@lru_cache(maxsize=1)
def catalog():
    path = CATALOG if CATALOG.exists() else CATALOG.parents[2].parent / 'web/assets/assets/drug_catalog/mdlp_catalog.json'
    data = json.loads(path.read_bytes())
    strings = data['strings']
    return {strings[e[0]]: (strings[e[1]], strings[e[3]], strings[e[4]], strings[e[8]])
            for e in data['entries'] if strings[e[9]] == 'Действующий' and strings[e[8]]}


# Confirmed predecessor for this exact form and strength only.
# https://www.vidal.ru/drugs/ambrobene__1523
AMBROBENE = ('Амбробене', 'ТАБЛЕТКИ', '30 мг', 'ЛП-№(002655)-(РГ-RU)')
OLD_AMBROBENE = (*AMBROBENE[:3], 'П N014731/01')


def identify(body):
    """Only public catalog values go to GRLS, never free text from a kit."""
    fields = [body.get(k) or '' for k in ('name', 'form', 'dosage', 'registrationId', 'gtin')]
    if not all(isinstance(s, str) and len(s) <= 512 for s in fields):
        raise ApiError(400, 'invalid_request')
    name, form, strength, reg, code = fields
    items = catalog()
    if code:
        item = items.get(code.zfill(14)) if re.fullmatch(r'[0-9]{8,14}', code) else None
        candidates = [item] if item else []
    else:
        candidates = (item for item in set(items.values()) if norm(item[0]) == norm(name))
    matches = {item for item in candidates if norm(item[0]) == norm(name)
               and norm(item[1]) == norm(form) and dose(item[2]) == dose(strength)
               and (not reg or registration(item[3]) == registration(reg))}
    if matches == {AMBROBENE, OLD_AMBROBENE}:
        return AMBROBENE
    if len(matches) != 1:
        raise ApiError(404, 'leaflet_missing')
    return matches.pop()


def input_value(page, field):
    for tag in re.findall(r'<input\b[^>]*>', page, re.I):
        if 'id="ctl00_plate_' + field + '"' in tag:
            match = re.search(r'\bvalue="([^"]*)"', tag)
            return html.unescape(match[1]) if match else ''
    return ''


def form_matches(actual, wanted):
    # The catalog can omit flavour and paediatric labels, not release type.
    a, b = norm(actual), norm(wanted)
    return a == b or (a.startswith(b + ', ') and all(
        re.fullmatch(r'без ароматизатора|с ароматом [а-я -]+|\[для детей\]', suffix)
        for suffix in a[len(b)+2:].split(', ')))


def verify(page, product):
    name, form, strength, reg = product
    if (registration(input_value(page, 'RegNr')) != registration(reg) or
            norm(input_value(page, 'TradeNmR')) != norm(name)):
        raise ApiError(404, 'leaflet_unverified')
    table = page.split('id="ctl00_plate_drugforms"', 1)[-1].split('</table>', 1)[0]
    pairs = re.findall(r'<td rowspan=2>([^<]*)</td><td rowspan=2>([^<]*)</td>', table)
    if (len(set(pairs)) == 1 and norm(form) == 'таблетки, покрытые оболочкой'
            and norm(pairs[0][0]) == 'таблетки, покрытые пленочной оболочкой'
            and dose(pairs[0][1]) == dose(strength)):
        return True
    if not strength and any(form_matches(html.unescape(f), form) for f, _ in pairs):
        return False
    if not any(form_matches(html.unescape(f), form) and dose(html.unescape(d)) == dose(strength)
               for f, d in pairs):
        raise ApiError(404, 'leaflet_unverified')
    return len({dose(d) for _, d in pairs}) == 1 and all(form_matches(f, form) for f, _ in pairs)


def pdf_path(data, reg):
    docs = [doc for source in data['Sources'] if source['SourceName'] == 'GRLS'
            for doc in source.get('Instructions') or []
            if registration(doc['Label'].split(',')[0]) == registration(reg)]
    if len(docs) != 1 or len(docs[0]['Images']) != 1:
        return None
    path = docs[0]['Images'][0]['Url'].replace('\\', '/')
    if re.fullmatch(r'/InstrImg/(?:\d+/){1,6}[\da-fA-F-]+\.pdf', path):
        return path[1:]
    return None


def lookup(product):
    opener = build_opener(RegistryRedirect(), HTTPCookieProcessor())
    end = time.monotonic() + 19

    def request(path, data=None, headers=None, limit=2000000):
        left = end - time.monotonic()
        if left <= 0:
            raise TimeoutError()
        with opener.open(Request(BASE + path, data, headers or {}), timeout=min(8, left)) as response:
            raw = response.read(limit + 1)
            if len(raw) > limit:
                raise ValueError('document too large')
            return raw

    reg = product[3]
    form = request('grls.aspx').decode('utf-8-sig')
    fields = dict(re.findall('type="hidden" name="([^"]*)" id="[^"]*" value="([^"]*)"', form))
    if '__VIEWSTATE' not in fields or 'ctl00$plate$hfRegType' not in fields:
        raise ValueError('registry unavailable')
    fields.update({'ctl00$plate$isFS': '0', 'ctl00$plate$txtRegNm': reg,
                   'ctl00$plate$bSeek': 'Найти', 'ctl00$plate$txtRecordOnPageCount': '10',
                   'ctl00$plate$hfRegType': '1,6,8'})
    results = html.unescape(request('grls.aspx', urlencode(fields).encode()).decode('utf-8-sig'))
    ids = re.findall(r"det\('([a-fA-F0-9-]{36})',0\)", results)
    if not ids and 'Данные не найдены' not in results:
        raise ValueError('unexpected search response')
    if len(ids) != 1:
        raise ApiError(404, 'leaflet_unverified')
    path = 'Grls_View_v2.aspx?routingGuid=' + ids[0]
    page = request(path).decode('utf-8-sig')
    single = verify(page, product)
    card = {'source': BASE + path, 'kind': 'registry'}
    if not product[2]:
        return card, None
    payload = dict(regNumber=input_value(page, 'RegNr'), idReg=input_value(page, 'hfIdReg'))
    try:
        raw = request('GRLS_View_V2.aspx/AddInstrImg', json.dumps(payload).encode(),
                      {'Content-Type': 'application/json; charset=utf-8'})
        path = pdf_path(json.loads(json.loads(raw)['d']), reg)
    except (OSError, KeyError, TypeError, ValueError):
        return card, None
    if not path:
        return card, None
    try:
        pdf = request(path, limit=15000000)
    except (OSError, ValueError):
        return card, None
    if not pdf.startswith(b'%PDF-'):
        return card, None
    return {'source': BASE + path, 'kind': 'pdf', 'single': single, 'card': card['source']}, pdf


def sections(raw, product):
    """Use complete indications only. Never paraphrase a dosing schedule."""
    text = ' '.join(raw.split())
    if not re.search(r'листок[-– ]вкладыш|инструкция', text[:350], re.I):
        return None
    if norm(product[0]) not in norm(text[:600]):
        return None
    indication = re.search(
        r'\bпоказания к применению\s*:?\s+(.{40,2800}?)\s+(?:противопоказания\b|'
        r'2\.\s*о ч[её]м следует знать|способ действия препарата|особые указания\b)',
        text, re.I)
    if not indication:
        return None
    return indication[1], administration(text)


def administration(text):
    # Quote a complete route or handling instruction. Never extract quantities
    # from dosing schedules, or generate directions from the product name.
    heading = re.search(r'(?:путь и \(или\) способ введения|способ применения и дозы|'
                        r'способ применения и дозировка|способ введения)\s*:?\s+', text, re.I)
    if not heading:
        return ''
    block = text[heading.end():heading.end()+800]
    route = re.match(r'(?:(?:для при[её]ма )?внутрь|наружно|местно|интраназально|ректально|'
                     r'подъязычно|ингаляционно|для наружного применения|для местного применения|'
                     r'для при[её]ма внутрь|для интраназального применения)\.', block, re.I)
    sentences = [route[0]] if route else []
    rest = block[route.end():].strip() if route else block
    handling = re.match(r'(?:таблетк[уи]|капсул[уы]|перед употреблением|перед применением|'
                        r'внутрь,|препарат следует запивать|суспензию перед употреблением)'
                        r'[^.!?;]{2,190}\.', rest, re.I)
    if handling:
        sentence = handling[0]
        if (re.search('водой|жидкости|встрях|взболта|разж[её]выв|проглатыв|пищи', sentence, re.I)
                and not re.search(r'\d|доз|мг|мл|раза|сутки|в день|детям|взрослым', sentence, re.I)):
            sentences.append(sentence)
    return ' '.join(sentences)


def complete_method(raw, product):
    """Match both boundaries. Reject tables, broken column layout and OCR gaps."""
    if norm(product[0]) not in norm(raw[:800]):
        return None
    start = re.search(r'(?im)^[ \t]*(?:\d+\. *)?способ применения и дозы[ \t]*:?[ \t]*$', raw)
    if not start:
        return None
    tail = raw[start.end():]
    end = re.search(r'(?im)^[ \t]*(?:побочное действие|побочные действия|побочные эффекты|'
                    r'нежелательные реакции|передозировка|возможные нежелательные реакции)'
                    r'[ \t]*:?[ \t]*$', tail)
    if not end:
        return None
    block = tail[:end.start()].strip()
    if (not 40 <= len(block) <= 4000 or not block.endswith(('.', ')', '!')) or
            re.search(r'\f|�|таблиц|рисунок|см\. рис|…|\S {5,}\S|[<>]', block, re.I)):
        return None
    return '\n\n'.join(' '.join(p.split()) for p in re.split(r'\n\s*\n', block) if p.strip())


def patient_method(raw, product):
    """Section 3 may span several pages. Skip the table of contents."""
    if norm(product[0]) not in norm(raw[:800]):
        return None
    raw = raw.replace('\f', '\f\n')
    headers = re.finditer(r'(?im)^[ \t]*3\.[ \t]*(?:при[её]м|применение) препарата[ \t]+([^\n]+)$', raw)
    for start in reversed(list(headers)):
        if norm(start[1]).rstrip('.') != norm(product[0]):
            continue
        tail = raw[start.end():]
        stop = re.search(r'(?im)^[ \t]*(?:если вы (?:приняли|применили) [^\n]{1,125}больше, чем следовало'
                         r'|передозировка|4\.\s*возможные нежелательные реакции)[.: \t]*$', tail)
        if not stop:
            continue
        body = re.sub(r'\n[ \t]{5,}\d{1,3}[ \t]*\n\f', '\n\n', tail[:stop.start()]).strip()
        if (not 100 <= len(body) <= 4500 or not body.endswith(('.', '!', ')'))
                or not re.search(r'рекомендуемая доза|режим дозирования', body, re.I)
                or re.search(r'\f|�|таблиц|рисунок|см\. рис|…|\S {5,}\S|[<>]|симптомы передозировки', body, re.I)):
            continue
        paragraphs = [' '.join(p.split()) for p in re.split(r'\n\s*\n', body) if p.strip()]
        return '\n\n'.join(paragraphs), raw.count('\f', 0, start.start()) + 1
    return None
