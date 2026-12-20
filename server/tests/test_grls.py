import unittest
from unittest.mock import patch, Mock

from server import grls, leaflets
from server.auth import ApiError

PRODUCT = ('Пример', 'ТАБЛЕТКИ', '20 мг', 'ЛП-000001')
CARD = '<input value="Пример®" id="ctl00_plate_TradeNmR"><input value="ЛП-000001" id="ctl00_plate_RegNr">' \
       '<div id="ctl00_plate_drugforms"><table><td rowspan=2>таблетки</td><td rowspan=2>20 мг</td></table>'


class RegistryTests(unittest.TestCase):
    def test_exact_or_unique(self):
        item = dict(name='Пример', form='таблетки', dosage='20 мг')
        with patch.object(grls, 'catalog', return_value={'00000012345678': PRODUCT,
                         '00000012345679': (*PRODUCT[:3], 'ЛП-999999')}):
            with self.assertRaises(ApiError):
                grls.identify(item)
            self.assertEqual(grls.identify(dict(item, gtin='12345678')), PRODUCT)
            self.assertEqual(grls.identify(dict(item, registrationId=PRODUCT[3])), PRODUCT)
            with self.assertRaises(ApiError):
                grls.identify(dict(item, gtin='12345678', dosage='10 мг'))

    def test_same_row(self):
        self.assertTrue(grls.verify(CARD, PRODUCT))
        page = CARD.replace('20 мг', '10 мг').replace('</table>', '<td rowspan=2>гель</td><td rowspan=2>20 мг</td></table>')
        with self.assertRaises(ApiError):
            grls.verify(page, PRODUCT)
        with self.assertRaises(ApiError):
            grls.verify(CARD.replace('Пример','Другой'), PRODUCT)

    def test_documents(self):
        doc = {'Label': PRODUCT[3] + ', 2026', 'Images': [{'Url': '/InstrImg/2026/01/01/123/abc.pdf'}]}
        data = {'Sources': [{'SourceName': 'GRLS', 'Instructions': [doc]}]}
        self.assertIn('abc.pdf', grls.pdf_path(data, PRODUCT[3]))
        self.assertIsNone(grls.pdf_path(data, 'ЛП-999999'))
        doc['Images'][0]['Url'] = 'https://example.test/other.pdf'
        self.assertIsNone(grls.pdf_path(data, PRODUCT[3]))

    @patch('server.leaflets.generate')
    @patch('server.leaflets.subprocess.run')
    @patch('server.grls.lookup')
    def test_multiple_strengths_and_ai_failure(self, lookup, run, generate):
        lookup.side_effect = lambda _: (dict(kind='pdf', source='pdf', card='record', single=False), b'pdf')
        raw = ('Листок-вкладыш\nПример, 10 мг, таблетки\nПоказания к применению ' +
               'описание ' * 10 + 'Противопоказания Способ применения и дозы Внутрь. 2 раза в день.')
        run.return_value = Mock(stdout=raw.encode())
        self.assertEqual(leaflets.official(PRODUCT)['source'], 'record')
        generate.assert_not_called()
        run.return_value = Mock(stdout=raw.replace('10 мг','20 мг').encode())
        generate.side_effect = ValueError()
        self.assertEqual(leaflets.official(PRODUCT)['source'], 'pdf')
        self.assertEqual(generate.call_args.args[1], 'Внутрь.')

    def test_exact_handling_without_dosing(self):
        self.assertEqual(grls.administration('Способ применения и дозы Внутрь. Таблетку запить водой. 2 раза.'),
                         'Внутрь. Таблетку запить водой.')
        self.assertEqual(grls.administration('Способ применения и дозы Внутрь. Таблетки 10 мг запить водой.'),
                         'Внутрь.')
        self.assertEqual(grls.administration('Способ применения и дозы Детям 2 таблетки.'), '')

    def test_renewal_match(self):
        from server import renewal
        raw = ('Регистрационный номер: ЛП-000001\nТорговое наименование: Пример\n'
               'Лекарственная форма: таблетки\nДействующее вещество: вещество – 20,0 мг;')
        self.assertTrue(renewal.matches(raw, PRODUCT))
        for bad in [raw.replace('20,0','120,0'), raw.replace('000001','000002'),
                    raw.replace('таблетки','гель'), raw.replace('Пример','Другой')]:
            self.assertFalse(renewal.matches(bad, PRODUCT))
