import json
import unittest
from unittest.mock import patch

from server import leaflets as pilot
from server.auth import ApiError


class LeafletTests(unittest.TestCase):
    def setUp(self):
        fallback = patch('server.directory.lookup', return_value=None)
        fallback.start()
        self.addCleanup(fallback.stop)
        pilot._cache.clear()
        pilot._last_request.clear()
        self.item = dict(pilot.PRODUCT, gtin=pilot.GTINS[0])

    @patch('server.leaflets.fetch')
    def test_mismatch_and_changed_source(self, fetch):
        for key in self.item:
            with self.assertRaises(ApiError) as caught:
                pilot.summary('owner', dict(self.item, **{key: 'unknown'}))
            self.assertEqual(caught.exception.code, 'leaflet_missing')
        fetch.assert_not_called()
        fetch.return_value = b'changed'
        with self.assertRaises(ApiError) as caught:
            pilot.summary('owner', self.item)
        self.assertEqual(caught.exception.code, 'leaflet_source')
        fetch.assert_called_once_with(pilot.SOURCE)

    @patch.dict('os.environ', GIGACHAT_AUTH_KEY='test')
    @patch('server.leaflets.extract', return_value=('excerpt', 'First. Second.'))
    @patch('server.leaflets.fetch')
    def test_output_cache_and_privacy(self, fetch, extract):
        def answer(description, route):
            message = {'content': json.dumps({'description': description, **({'route': route} if route else {})})}
            return json.dumps({'choices': [{'finish_reason': 'stop', 'message': message}]})
        auth = '{"access_token":"fake"}'
        fetch.side_effect = [b'doc', auth, answer('Краткое описание', '')]
        data = pilot.summary('private-account', self.item)
        self.assertEqual(data['steps'], ['First', 'Second'])
        self.assertEqual(data['source'], pilot.SOURCE)
        self.assertEqual(pilot.summary('private-account', dict(self.item, gtin=pilot.GTINS[1])), data)
        self.assertEqual(fetch.call_count, 3)
        prompt = fetch.call_args.args[1].decode()
        for value in ('First. Second.', 'private-account', self.item['gtin'], self.item['registrationId']):
            self.assertNotIn(value, prompt)
        for response in (answer('Краткое описание', 'Different'), answer('Принимать 3 раза', '')):
            fetch.side_effect = [auth, response]
            with self.assertRaises(ValueError):
                pilot.generate(*extract.return_value)

    @patch.dict('os.environ', GIGACHAT_AUTH_KEY='test')
    @patch('server.leaflets.fetch')
    def test_long_summary_is_regenerated_without_cutting_it(self, fetch):
        def message(value):
            return json.dumps({'choices': [{'finish_reason': 'stop', 'message': {
                'content': json.dumps({'description': value})}}]})
        auth = '{"access_token":"fake"}'
        fetch.side_effect = [auth, message('Длинная фраза ' * 12), auth, message('Краткая фраза')]
        self.assertEqual(pilot.generate('excerpt', '')['description'], 'Краткая фраза')
