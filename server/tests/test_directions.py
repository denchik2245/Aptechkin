import unittest
from unittest.mock import patch

from server import directions, grls, leaflets
from server.auth import ApiError


class DirectionsTest(unittest.TestCase):
    def test_scoped_schedule(self):
        points = directions.organize(
            'Всегда принимайте препарат в полном соответствии с листком-вкладышем или с рекомендациями лечащего врача. '
            'Рекомендуемая доза Взрослым и детям старше 12 лет внутрь, по 1 капсуле каждые 12 часов в течение 3-5 дней. '
            'Продолжительность приема в качестве жаропонижающего средства – не более 3-х дней; '
            'в качестве обезболивающего – не более 5 дней. Применение у детей и подростков '
            'Не применять до 12 лет. Путь и (или) способ введения Препарат А принимается внутрь.')
        self.assertEqual(len(points), 4)
        self.assertIn('старше 12 лет', points[0]['text'])
        self.assertIn('не более 3-х дней', points[1]['text'])
        self.assertIn('не более 5 дней', points[1]['text'])
        self.assertIn('Не применять', points[2]['text'])
        self.assertEqual(points[3]['text'], 'Внутрь.')

    def test_no_guessing(self):
        self.assertEqual(directions.organize(None), [])
        text = 'При нарушениях функции почек рекомендуемая доза зависит от анализа.'
        self.assertEqual(directions.organize(text)[0]['text'], text)
        self.assertEqual(directions.organize('После еды.')[0]['title'], 'Связь с едой')

    def test_registration(self):
        body = dict(name='Амбробене', form='Таблетки', dosage='30 мг')
        self.assertEqual(grls.identify(body), grls.AMBROBENE)
        for code in ('04030096245111', '04630013791990'):
            self.assertIn(grls.identify(dict(body, gtin=code)), (grls.AMBROBENE, grls.OLD_AMBROBENE))
            with self.assertRaises(ApiError):
                grls.identify(dict(body, gtin=code, dosage='15 мг'))

    def test_changed_leaflet(self):
        with patch.object(leaflets, 'fetch', return_value=b'changed'), self.assertRaises(ValueError):
            leaflets.ambrobene()
