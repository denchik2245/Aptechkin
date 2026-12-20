"""Private leaflet pilot. Only matched public leaflet sections go to GigaChat."""
import hashlib
import json
import os
import re
import ssl
import subprocess
import threading
import time
import uuid
from urllib.request import HTTPRedirectHandler, HTTPSHandler, Request, build_opener

from server.auth import ApiError
from server import directory, directions, grls, renewal

# Manufacturer product page https://www.nurofen.ru/preparaty/vzroslym/nurofen/
SOURCE = 'https://api.prod.reckitt.agimagroup.com/media/01M9G5KYXCF9Y2ZWTSNGP7VDFQ.pdf'
DIGEST = 'b1d42aa1ad0a546452a3b86f4fdf50e8610127701e9167c6381fb34b6c114e8e'
GTINS = ('05000158103627', '05000158105317', '05000158105324', '05000158107397', '05000158107663')
PRODUCT = dict(name='Нурофен', form='ТАБЛЕТКИ, ПОКРЫТЫЕ ОБОЛОЧКОЙ',
               dosage='200 мг', registrationId='ЛП-№(010722)-(РГ-RU)')
_gate = threading.Lock()
_cache = {}
_last_request = {}


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(url, data=None, headers=None, timeout=8, limit=5000000):
    context = ssl.create_default_context()
    if os.getenv('GIGACHAT_CA_FILE') and url.startswith(('https://api.giga.chat/', 'https://ngw.devices.sberbank.ru:9443/')):
        context.load_verify_locations(os.environ['GIGACHAT_CA_FILE'])
    opener = build_opener(NoRedirect(), HTTPSHandler(context=context))
    with opener.open(Request(url, data, headers or {}), timeout=timeout) as response:
        return response.read(limit)


def extract(pdf):
    if hashlib.sha256(pdf).hexdigest() != DIGEST:
        raise ValueError('unreviewed revision')
    raw = subprocess.run(['pdftotext', '-enc', 'UTF-8', '-', '-'], input=pdf,
                         capture_output=True, timeout=5, check=True).stdout.decode()
    text = ' '.join(raw.split())
    indications = text.split('Показания к применению ', 1)[1].split('Способ действия препарата', 1)[0]
    route = text.split('Путь и (или) способ введения ', 1)[1].split('Интервал', 1)[0].strip()
    if not 80 < len(indications) < 1200 or route != 'Для приема внутрь. Таблетки следует запивать водой.':
        raise ValueError('unexpected leaflet structure')
    return indications, route


def generate(indications, route, *, shorter=False):
    token = json.loads(fetch('https://ngw.devices.sberbank.ru:9443/api/v2/oauth',
        b'scope=GIGACHAT_API_PERS', {'RqUID': str(uuid.uuid4()), 'Accept': 'application/json',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Authorization': 'Basic ' + os.environ['GIGACHAT_AUTH_KEY']}))['access_token']
    length = 'до 7 слов' if shorter else 'до 12 слов'
    prompt = (f'Для маленькой карточки напиши одну простую фразу {length} о главном назначении лекарства. '
              'Начни с глагола. Не перечисляй все виды боли и болезни. Без названия препарата, сокращений, терминов, возрастных групп, '
              'цифр, советов, доз и назначений. Используй только приведённые сведения. '
              'Верни только краткое описание назначения препарата в поле description. '
              'Показания: ' + indications)
    # Copy the route from the official document directly, never ask the model for it.
    schema = {'type': 'object', 'properties': {'description': {'type': 'string'}},
              'required': ['description']}
    payload = {'model': os.getenv('GIGACHAT_MODEL', 'GigaChat-2'),
               'messages': [{'role': 'user', 'content': prompt}], 'max_tokens': 250,
               'response_format': {'type': 'json_schema', 'schema': schema}}
    result = json.loads(fetch('https://api.giga.chat/v1/chat/completions',
        json.dumps(payload, ensure_ascii=False).encode(), {'Authorization': 'Bearer ' + token,
        'Content-Type': 'application/json'}, timeout=9 if shorter else 15))['choices'][0]
    if result['finish_reason'] != 'stop':
        raise ValueError('incomplete')
    content = json.loads(result['message']['content'])
    description = content['description'].strip()
    if len(description) > 115 and not shorter:
        return generate(indications, route, shorter=True)
    if (set(content) != {'description'} or not 12 <= len(description) <= 115 or
            re.search(r'\d|https?://|доз|приним|приём|таблет|капсул|ежеднев|раза? в', description, re.I)):
        raise ValueError('unsafe summary')
    return {'description': description, 'steps': route.rstrip('.').split('. ') if route else []}


TEVA = 'https://ambrobene.teva.ru/static/127bcb96-6c6b-11f0-ad58-3a0da214ed10.pdf'
TEVA_DIGEST = 'bd7358b817aaba37bf66f92fcc6c59e489c6f838df94320827d5a35469ae6173'


def ambrobene():
    pdf = fetch(TEVA)
    if hashlib.sha256(pdf).hexdigest() != TEVA_DIGEST:
        raise ValueError('changed leaflet')
    raw = subprocess.run(['pdftotext', '-layout', '-enc', 'UTF-8', '-', '-'], input=pdf,
                         capture_output=True, timeout=5, check=True).stdout.decode()
    text = ' '.join(raw.split())
    if 'Амбробене, 30 мг, таблетки' not in text[:250]:
        raise ValueError('different product')
    start = text.index('Рекомендуемая доза: взрослым')
    end = text.index('Если Вы приняли препарата Амбробене больше', start)
    # This verified single-column PDF is justified with long runs of spaces.
    body = text[start:end].replace('листка- вкладыша', 'листка-вкладыша')
    return {'source': TEVA + '#page=4', 'kind': 'manufacturer', 'instruction': body,
            'description': 'Помогает разжижать мокроту и облегчает её отхождение при заболеваниях дыхательных путей.',
            'descriptionKind': 'leaflet'}


def official(product):
    if product in (grls.AMBROBENE, grls.OLD_AMBROBENE):
        try:
            return ambrobene()
        except (OSError, ValueError, subprocess.SubprocessError):
            product = grls.AMBROBENE
    if product == tuple(PRODUCT.values()):
        original = {'source': SOURCE, 'page': 8, 'kind': 'manufacturer'}
        parts = extract(fetch(SOURCE))
    else:
        try:
            match = renewal.lookup(product, fetch)
        except (OSError, ValueError, subprocess.SubprocessError):
            match = None
        if match:
            return describe(*match)
        original, pdf = grls.lookup(product)
        if not pdf:
            return original
        single = original.pop('single')
        card = {'source': original.pop('card'), 'kind': 'registry'}
        try:
            raw = subprocess.run(['pdftotext', '-layout', '-l', '60', '-enc', 'UTF-8', '-', '-'],
                                 input=pdf, capture_output=True, timeout=5, check=True).stdout.decode()
        except (OSError, subprocess.SubprocessError, UnicodeError):
            return original if single else card
        if not single:
            # One registration can cover several strengths and dosage forms.
            lines = [grls.norm(line) for line in raw[:1800].splitlines()]
            title = grls.norm(', '.join([product[0], product[2], product[1]]))
            if title not in lines or not product[2]:
                return card
        if single:
            patient = grls.patient_method(raw, product)
            if patient:
                original['instruction'], page = patient
                original['source'] += f'#page={page}'
            else:
                instruction = grls.complete_method(raw, product)
                if instruction:
                    original['instruction'] = instruction
        parts = grls.sections(raw, product)
        if not original.get("instruction") and (not parts or not parts[1]):
            for number, page in enumerate(raw.split('\f'), 1):
                if re.search(r'(?im)^\s*(?:\d+\.\s*)?(?:путь и \(или\) способ введения|способ применения и дозы)\s*:?\s*$', page):
                    original['source'] += f'#page={number}'
                    break
    return describe(original, parts)


def describe(original, parts):
    if parts:
        if parts[1]:
            original['steps'] = parts[1].rstrip('.').split('. ')
        try:
            original.update(generate(*parts))
        except Exception:
            # The verified document remains useful when the AI is unavailable.
            original['generationFailed'] = True
    return original


def discover(product):
    original = None
    failure = None
    try:
        original = official(product)
    except ApiError as exc:
        failure = exc
    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.SubprocessError):
        failure = ApiError(503, 'leaflet_source')
    if original and original.get('instruction'):
        return original
    # A PDF link or just the route does not answer how to use the drug.
    try:
        extra = directory.lookup(product, fetch)
    except (OSError, ValueError, TimeoutError):
        extra = None
    if extra:
        if original:
            extra['officialSource'] = original['source']
            if original.get('description'):
                extra['description'] = original['description']
        return extra
    if original:
        return original
    raise failure or ApiError(404, 'leaflet_unverified')


def summary(account, body):
    if not _gate.acquire(False):
        raise ApiError(429, 'leaflet_busy')
    try:
        product = grls.identify(body)
        now = time.monotonic()
        key = (account, product)
        cached = _cache.get(key)
        if cached and now < cached[0]:
            return cached[1]
        if now - _last_request.get(account, -60) < 2:
            raise ApiError(429, 'leaflet_busy')
        _last_request[account] = now
        try:
            answer = discover(product)
            answer['points'] = directions.organize(answer.get('instruction'), answer.get('steps', ()))
            if product in (grls.AMBROBENE, grls.OLD_AMBROBENE):
                answer['registrationNote'] = ('Амбробене, таблетки 30 мг. Инструкция по действующему '
                                              'РУ ЛП-№(002655)-(РГ-RU). Сверьте с вкладышем вашей упаковки.')
        except ApiError:
            raise
        except Exception:
            raise ApiError(503, 'leaflet_source') from None
        if len(_cache) >= 256:
            _cache.pop(next(iter(_cache)))
        if not answer.get('generationFailed'):
            _cache[key] = (now + (86400 if answer.get('kind') != 'external' and answer.get('description') else 900), answer)
        return answer
    finally:
        _gate.release()
