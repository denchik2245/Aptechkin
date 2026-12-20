"""Group source text without asking a language model to calculate or choose doses."""
import re

# These headings may have been joined to their paragraphs by pdftotext.
HEADINGS = {
    'рекомендуемая доза': 'Доза и частота',
    'применение у детей и подростков': 'Дети и подростки',
    'путь и (или) способ введения': 'Способ применения',
    'путь и/или способ введения': 'Способ применения',
    'продолжительность терапии': 'Длительность приёма',
    'продолжительность лечения': 'Длительность приёма',
}
HEADING = re.compile(r'(?:^|(?<=[.!?] ))(' + '|'.join(map(re.escape, HEADINGS)) + r')(?=[:\s]|$)\s*:?\s*', re.I)


def point(label, text):
    return {'title': label, 'text': text.strip()}


def compact_capsules(text):
    """Recognise only a complete single schedule including duration limits."""
    m = re.fullmatch(
        r'(?P<who>Взрослым и детям старше \d+ лет) внутрь, (?P<dose>по \d+ капсул[еы]) '
        r'(?P<freq>каждые \d+ часов) в течение (?P<days>\d+[-–]\d+ дней)\. '
        r'Продолжительность приема в качестве жаропонижающего средства [–-] '
        r'(?P<fever>не более \d+(?:-х)? дней); в качестве обезболивающего [–-] '
        r'(?P<pain>не более \d+ дней)\.', text)
    if not m:
        return None
    return [
        point('Доза и частота', f"{m['who']} — внутрь {m['dose']} {m['freq']}."),
        point('Длительность приёма', f"{m['days']}. От жара — {m['fever']}. От боли — {m['pain']}."),
    ]


def group(label, text):
    if label == 'Доза и частота':
        text = text[:1].upper() + text[1:]
        simple = compact_capsules(text)
        if simple:
            return simple
    if label == 'Способ применения':
        result = []
        # Split only independent instructions. Never detach a condition from a dose.
        pattern = (r'(?<=\. )(?=Принимать препарат можно независимо от|'
                   r'Последний при[её]м препарата должен|Выполнение комплекса упражнений)')
        for line in re.split(pattern, text):
            low = line.lower()
            key = label
            if low.startswith('принимать препарат можно независимо от'):
                key = 'Связь с едой'
            elif low.startswith(('последний приём', 'последний прием')):
                key = 'Время приёма'
            elif low.startswith('выполнение комплекса'):
                key = 'Дополнительно'
                if line.startswith('Выполнение комплекса упражнений (дыхательная гимнастика, детский дренирующий массаж) и активное откашливание во время лечения способствуют удалению разжиженной мокроты из дыхательных путей. Во время лечения препаратом необходимо употреблять'):
                    line = line.split('. Во время лечения препаратом необходимо употреблять', 1)
                    line = 'Во время лечения препаратом необходимо употреблять' + line[1]
            if re.fullmatch(r'Препарат .{1,80} принимается внутрь\.', line):
                line = 'Внутрь.'
            result.append(point(key, line))
        return result
    return [point(label, text)]


def organize(instruction, steps=()):
    if not instruction:
        return [point('Способ применения', '. '.join(steps) + '.')] if steps else []
    text = ' '.join(instruction.split())
    matches = list(HEADING.finditer(text))
    if not matches:
        # Keep complex blocks intact, including their age or weight qualifiers.
        result = []
        for paragraph in instruction.split('\n\n'):
            paragraph = paragraph.strip()
            if not paragraph:
                continue
            label = 'Способ применения'
            if re.search(r'\d+\s*(?:мг|мл|капсул|таблет|раз|капель)|взрослым', paragraph, re.I):
                label = 'Доза и частота'
            elif re.match('продолжительность|длительность|курс лечения', paragraph, re.I):
                label = 'Длительность приёма'
            elif re.match('(?:до|после|во время|независимо от) (?:еды|при[её]ма пищи)', paragraph, re.I):
                label = 'Связь с едой'
            if result and result[-1]['title'] == label:
                result[-1]['text'] += '\n' + paragraph
            else:
                result.append(point(label, paragraph))
        return result
    result = []
    intro = text[:matches[0].start()].strip()
    if intro:
        # Remove only standard boilerplate, not warnings or individual conditions.
        intro = re.sub(r'^Всегда (?:принимайте|применяйте) (?:данный )?препарат в полном соответствии '
                       r'с (?:данным )?листком(?:-вкладышем)? или (?:с )?рекомендациями '
                       r'лечащего врача(?:, работника аптеки)?(?:, медицинской сестры)?\. ?', '', intro)
        intro = re.sub(r'^При появлении сомнений посоветуйтесь с лечащим врачом'
                       r'(?:, работником аптеки)?(?: или (?:работником аптеки|медицинской сестрой))?\. ?', '', intro)
        if intro:
            result.append(point('Важно', intro))
    for i, match in enumerate(matches):
        end = matches[i+1].start() if i+1 < len(matches) else len(text)
        section = text[match.end():end].strip()
        if section:
            result.extend(group(HEADINGS[match[1].casefold()], section))
    return result or [point('Способ применения', text)]
