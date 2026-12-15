"""Synthetic, name-free cases for the room log reader; no device log required."""
import unittest
from unittest.mock import patch

import room_log as log


def signal(packet, outgoing=False):
    params = [(None, 1, 2)]
    if outgoing:
        params += [(1, 2, 100), (2, 1, 1)]
    return params + [(i, 3, value or '') for i, value in enumerate(packet, len(params))]


class RoomLogTest(unittest.TestCase):
    def test_untimed_boot(self):
        self.assertEqual(list(log.boundaries([None, 3, None, 6, None, None, 3, 3])), [4])

    def test_members_are_not_players(self):
        packets = [[0, 0, k, 7, b, c, 0, 0, 0, 0] for k, b, c in
                   [(60, 0, 262144), (61, 0, 0), (62, 641, 0), (63, 0, 0)]]
        frames = [('h', signal(p), [], None) for p in packets]
        other = [('h', [(None, 1, 9)] + ins[1:], [], 0) for _, ins, _, _ in frames]
        rows = [(9, log.CLOCK, [frames + other], []), (10, log.CLOCK, [frames[:-1]], [])]
        with patch.object(log.gia, 'frames_of', side_effect=lambda x: x):
            result = log.summarize(rows, 0, 2)
        self.assertEqual(result['memberIdsAndPlayerCount'], {'1,5 / 0': 1})
        self.assertEqual(result['incompleteOrDisagree'], 1)
        self.assertEqual((result['f6Present'], result['f6Missing'], result['f6']), (4, 7, 0))

    def test_empty_name_not_missing_payload(self):
        empty = signal([1, 2, 40] + [0] * 7, True)
        partial = empty[:-1]
        named = signal([1, 2, 40, 65] + [0] * 6, True)
        rows = [(1, log.RELAY, [[('h', [], p, None)]], []) for p in [partial, named, empty]]
        rows.append((2, None, [], [(23, 'room open members=2')]))
        with patch.object(log.gia, 'frames_of', side_effect=lambda x: x):
            result = log.summarize(rows, 0, len(rows))
        self.assertEqual(result['emptyHelloRecords'], 1)
        self.assertIsNone(result['emptyHelloRecordF6'])
        self.assertIsNone(result['f6'])
        self.assertEqual(result['roomOpenRecordMembers'], [[3, 2]])


if __name__ == '__main__':
    unittest.main()
