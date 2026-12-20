import unittest
from unittest.mock import patch

from server import directory, grls, leaflets

PRODUCT = ('Пример', 'капсулы', '50 мг', 'ЛП-000001')
TEXT = 'Пример текста раздела, опубликованного справочником.'
PAGE = ('<h1>Пример 50 мг</h1><dt>Форма выпуска</dt><dd>капсулы</dd>'
        '<dt>Дозировка</dt><dd>50 мг</dd>"srtNum":"ЛП-000001"'
        '<h3>Способ применения и дозы</h3><div><dl><dd>' + TEXT + '</dd></dl></div>')


class DirectoryTests(unittest.TestCase):
    def test_registration_strength_name_form_and_complete_section_required(self):
        self.assertEqual(directory.section(PAGE, PRODUCT), TEXT)
        for before, after in [('ЛП-000001', 'ЛП-000002'), ('50 мг', '150 мг'),
                              ('капсулы', 'таблетки'), ('Пример', 'Пример2'),
                              ('</dl>', ''), ('<dd>' + TEXT, '<dd><table>' + TEXT)]:
            self.assertIsNone(directory.section(PAGE.replace(before, after), PRODUCT))

    def test_official_boundaries(self):
        raw = 'Пример\nСпособ применения и дозы\n' + TEXT + '\nПобочное действие\nДалее'
        self.assertEqual(grls.complete_method(raw, PRODUCT), TEXT)
        self.assertIsNone(grls.complete_method(raw.split('Побочное')[0], PRODUCT))
        self.assertIsNone(grls.complete_method(raw.replace(TEXT, 'Таблица ' + TEXT), PRODUCT))

    @patch('server.directory.lookup')
    @patch('server.leaflets.official')
    def test_priority_and_separation(self, official, external):
        official.return_value = dict(source='gov', instruction=TEXT)
        self.assertEqual(leaflets.discover(PRODUCT)['source'], 'gov')
        external.assert_not_called()
        official.return_value = dict(source='gov', description='Официальный текст')
        external.return_value = dict(source='shop', kind='external', instruction=TEXT)
        result = leaflets.discover(PRODUCT)
        self.assertEqual(result['officialSource'], 'gov')
        self.assertEqual(result['source'], 'shop')
        self.assertEqual(result['description'], 'Официальный текст')
        official.side_effect = TimeoutError()
        external.return_value = dict(source='shop', kind='external', instruction=TEXT)
        self.assertNotIn('officialSource', leaflets.discover(PRODUCT))
        external.side_effect = TimeoutError()
        with self.assertRaises(leaflets.ApiError):
            leaflets.discover(PRODUCT)

    def test_patient_section_spans_two_pages(self):
        raw = ('Пример®\n3. Приём препарата Пример®.\n4. Возможные нежелательные реакции\n\f'
               '3. Прием препарата Пример®\nРекомендуемая доза\n' + TEXT +
               '\n                 2\n\fПрименение у детей и подростков\n' + TEXT +
               '\nЕсли Вы приняли препарата Пример® больше, чем следовало\nСимптомы передозировки')
        text, page = grls.patient_method(raw, PRODUCT)
        self.assertEqual(page, 2)
        self.assertIn('Применение у детей', text)
        self.assertNotIn('передозировки', text)
        self.assertNotIn('2', text)
        self.assertIsNone(grls.patient_method(raw.split('Если Вы')[0], PRODUCT))
        self.assertIsNone(grls.patient_method(raw.replace(TEXT, 'Таблица ' + TEXT), PRODUCT))
