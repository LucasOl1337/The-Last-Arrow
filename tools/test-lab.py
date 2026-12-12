"""Regression tests for the isolated agent process. Run with python3 -B tools/test-lab.py."""
import unittest

from lab import Arena


class TestArena(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.arena = Arena()

    @classmethod
    def tearDownClass(cls):
        cls.arena.close()

    def duel(self):
        self.arena.start(agents=2, bots=0, seed=61)
        self.arena.step(ticks=120)
        return self.arena.step(ticks=48)[0]

    def test_reject_invalid_actions_without_progress(self):
        state = self.duel()
        for payload in ({"ticks": 121}, {"frames": [{"jumpPressed": "yes"}]},
                        {"frames": [{"aim": {"x": "invalid"}}]}, {"frames": [{}, {}, {}]}):
            with self.assertRaises(ValueError):
                self.arena.step(**payload)
        after, _ = self.arena.step()
        self.assertEqual(after["tick"], state["tick"] + 1)
        self.assertEqual(after["fighters"][0]["ammo"], state["fighters"][0]["ammo"])

    def test_two_policies(self):
        state = self.duel()
        self.assertEqual(state["phase"], "playing")
        orders = [{"axis": 1, "jumpPressed": True, "jumpHeld": True},
                  {"axis": -1, "shootPressed": True, "aim": {"x": -1, "y": 1}}]
        next_state, events = self.arena.step(orders, ticks=25)
        self.assertEqual([e["actor"] for e in events if e["type"] == "shoot"], [1])
        self.assertEqual([e["actor"] for e in events if e["type"] == "jump"], [0])
        self.assertLess(next_state["fighters"][0]["pos"][1], state["fighters"][0]["pos"][1])
        # By tick 25 the arrow already hit the platform. Check its launch direction.
        shot = next(e for e in events if e["type"] == "shoot")
        self.assertLess(shot["dir"][1], 0)
        self.assertTrue(next_state["arrows"][0]["stuck"])
        self.assertEqual(len(next_state["fighters"][1]["ammo"]), 2)
        self.assertEqual(self.duel(), state)

    def test_replayable_actions(self):
        def run():
            self.duel()
            return self.arena.step([{"dashSecondaryPressed": True, "left": True}, {}], ticks=105)
        first = run()
        self.assertEqual(first, run())
        self.assertEqual(sum(e["type"] == "dash" for e in first[1]), 1)

    def test_hold_and_release(self):
        self.duel()
        armed, _ = self.arena.step([{"shootHeld": True, "shootPressed": True}], ticks=30)
        self.assertTrue(armed["fighters"][0]["charging"])
        released, events = self.arena.step([{}], ticks=30)
        self.assertEqual(len(released["fighters"][0]["ammo"]), 2)
        self.assertEqual(sum(e["type"] == "shoot" for e in events), 1)


if __name__ == "__main__":
    unittest.main()
