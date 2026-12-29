"""python3 -m unittest discover -s tools"""
import json
import tempfile
import unittest
from pathlib import Path

import benchmark as B

ID = "2ba75e27-868d-41ca-982a-1bae9608d906"


class Score(unittest.TestCase):
    def test_counts_only_marked_photos(self):
        def label(deleted, reviewed=True): return {"deleted": deleted, "reviewed": reviewed}
        labels = {"1": label(True), "2": label(True), "3": label(False), "4": label(False, False), "5": label(True)}
        marks = {"1": {"verdict": "delete"}, "2": {"verdict": "maybe"}, "3": {"verdict": "delete"}, "4": {"verdict": "delete"}}
        self.assertEqual(B.score(marks, labels), {"photos": 4, "gone": 2, "marked": 3, "found": 1, "unsure": 1,
                                                  "wrong": 2, "unreviewed": 1})


class Parse(unittest.TestCase):
    def test_reads_json_between_words(self):
        marks = B.parse('Here:\n```{"keep":[1],"delete":[{"id":2,"reason":"blurry"}]}```', [1, 2])
        self.assertEqual({i: m["verdict"] for i, m in marks.items()}, {1: "keep", 2: "delete"})

    def test_leaves_out_photos_that_need_no_mark(self):
        self.assertEqual(list(B.parse('{"keep":[1,9]}', [1])), [1])

    def test_rejects_incomplete_double_or_missing_answers(self):
        for answer in ('{"keep":[1]}', '{"keep":[1,2],"maybe":[{"id":1}]}', "I cannot do that."):
            with self.assertRaises(ValueError):
                B.parse(answer, [1, 2])


class Forget(unittest.TestCase):
    def test_removes_only_the_conversation_of_this_folder(self):
        with tempfile.TemporaryDirectory() as name:
            home = Path(name)
            data = home / "antigravity-cli"
            other = ID.replace("2ba", "3ba")
            for i in (ID, other):
                (data / "brain" / i).mkdir(parents=True)
            for folder in ("cache", "conversations"):
                (data / folder).mkdir()
            (home / "config/projects").mkdir(parents=True)
            (data / "conversations" / f"{ID}.db").touch()
            (home / "config/projects/a.json").write_text('"/tmp/batch-a"')
            (home / "config/projects/b.json").write_text('"/tmp/batch-b"')
            (data / "cache/last_conversations.json").write_text(json.dumps({"/tmp/batch-a": ID, "/tmp/batch-b": other}))
            B.forget_gemini("batch-a", home)
            self.assertEqual([p.name for p in (data / "brain").iterdir()], [other])
            self.assertEqual(list((data / "conversations").iterdir()), [])
            self.assertEqual([p.name for p in (home / "config/projects").iterdir()], ["b.json"])


if __name__ == "__main__":
    unittest.main()
