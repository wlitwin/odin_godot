import math
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "replay/testing"))
from batch import total
from regression import compare, summarize


class Playtests(unittest.TestCase):
    def test_heatmap(self):
        self.assertEqual(total([{"hits":[4,1]}, {"hits":[1,2]}]), {"hits":[5,3]})
        with self.assertRaises(ValueError):
            total([[1,2], [1]])

    def test_median_and_limits(self):
        old = dict(version=1, scenario="city", samples=[{"frame":10., "cpu":1.}])
        budget = {"frame":(.15, .5), "cpu":(.1,.3)}
        new = dict(old, samples=[{"frame":x,"cpu":1.2} for x in (10.,10.,90.)])
        self.assertFalse(any(row["failed"] for row in compare(old,new,budget).values()))
        new["samples"][0]["frame"] = 13.
        self.assertTrue(compare(old,new,budget)["frame"]["failed"])
        with self.assertRaises(ValueError):
            compare(old,dict(new,scenario="snow"),budget)
        with self.assertRaises(ValueError):
            compare(old,new,{"cpu":(.1,.3)})
        with self.assertRaises(ValueError):
            summarize([{"cpu": math.nan}])


if __name__ == "__main__":
    unittest.main()
