from datetime import UTC, datetime

from app import days
from app.models import Server, SetupAssignment, ThemeHint
from app.rules import HintPool, Theme
from app.setup import give_hints
from tests.helpers import ApiTestCase, bearer, make_token

EDITOR = ["read:api", "edit:content"]


class ContentTestCase(ApiTestCase):
    def request(self, method: str, path: str, permissions=EDITOR, json=None):
        return self.client.request(
            method,
            f"/content/{path}",
            json=json,
            headers=bearer(make_token(permissions=permissions)),
        )

    def add(self, theme: str, hints: list[tuple[str, str]]):
        return self.request(
            "POST",
            "hints",
            json={
                "theme": theme,
                "hints": [{"text": t, "premade_title": p} for t, p in hints],
            },
        )


class ContentPermissionTests(ContentTestCase):
    def test_only_content_editors(self) -> None:
        self.assertEqual(self.client.get("/content/hints").status_code, 401)
        player = self.request("GET", "hints", permissions=["read:api"])
        self.assertEqual(player.status_code, 403)
        self.assertEqual(player.json()["detail"], "Missing permission edit:content")
        only_content = self.request("GET", "hints", permissions=["edit:content"])
        self.assertEqual(only_content.status_code, 403)
        self.assertEqual(only_content.json()["detail"], "Missing permission read:api")
        self.assertEqual(self.request("GET", "hints").status_code, 200)
        for method, path in (
            ("POST", "hints"),
            ("POST", "hints/batch"),
            ("DELETE", "hints/00000000-0000-0000-0000-000000000000"),
            ("GET", "setup-hints"),
            ("POST", "setup-hints"),
            ("POST", "setup-hints/batch"),
            ("DELETE", "setup-hints/00000000-0000-0000-0000-000000000000"),
        ):
            response = self.request(method, path, permissions=["read:api"])
            self.assertEqual(response.status_code, 403, path)


class ContentTests(ContentTestCase):
    def test_there_is_a_hint_pool_per_theme_and_the_christmas_one(self) -> None:
        self.assertEqual(list(HintPool), [*Theme, "christmas"])

    def test_hints_come_with_a_premade_title_once_per_theme(self) -> None:
        response = self.add(
            "volcano",
            [
                (" a sauna regular ", " Lord of the Top Bench "),
                ("a toast burner", "The Toast Incinerator"),
                ("A Sauna Regular", "Another"),
            ],
        )
        self.assertEqual(response.status_code, 201, response.text)
        added = response.json()
        self.assertEqual(
            [(h["text"], h["premade_title"]) for h in added["added"]],
            [
                ("a sauna regular", "Lord of the Top Bench"),
                ("a toast burner", "The Toast Incinerator"),
            ],
        )
        self.assertEqual(added["skipped"], ["A Sauna Regular"])

        again = self.add("volcano", [("a toast burner", "X"), ("a chili lover", "Y")])
        self.assertEqual(again.json()["skipped"], ["a toast burner"])
        # The same description is fine in another theme.
        self.add("snow", [("a toast burner", "Frozen Toast")])

        volcano = self.request("GET", "hints?theme=volcano").json()
        self.assertEqual(
            [h["text"] for h in volcano],
            ["a sauna regular", "a toast burner", "a chili lover"],
        )
        self.assertEqual({h["theme"] for h in volcano}, {"volcano"})
        self.assertEqual(len(self.request("GET", "hints").json()), 4)

    def test_rejects_unknown_themes_and_empty_or_long_titles(self) -> None:
        self.assertEqual(self.add("moon", [("a", "b")]).status_code, 422)
        self.assertEqual(self.add("volcano", []).status_code, 422)
        self.assertEqual(
            self.add("volcano", [("ok", "ok"), ("  ", "t")]).status_code, 422
        )
        self.assertEqual(self.add("volcano", [("ok", "  ")]).status_code, 422)
        self.assertEqual(self.add("volcano", [("ok", "x" * 61)]).status_code, 422)
        self.assertEqual(self.add("volcano", [("x" * 61, "ok")]).status_code, 201)
        self.assertEqual(self.request("GET", "hints?theme=moon").status_code, 422)
        self.assertEqual(self.request("GET", "premade-titles").status_code, 404)

    def test_the_christmas_hints_are_a_pool_of_their_own(self) -> None:
        self.add("snow", [("a carol singer", "Frozen Caroller")])
        response = self.add("christmas", [("a carol singer", "Caroller")])
        self.assertEqual(response.status_code, 201, response.text)
        [hint] = response.json()["added"]
        self.assertEqual(hint["theme"], "christmas")
        self.assertEqual(
            [h["id"] for h in self.request("GET", "hints?theme=christmas").json()],
            [hint["id"]],
        )
        self.assertEqual(len(self.request("GET", "hints").json()), 2)
        batch = self.request(
            "POST",
            "hints/batch",
            json={
                "hints": [
                    {"theme": "christmas", "text": text, "premade_title": "Title"}
                    for text in ("a carol singer", "a tree thief")
                ]
            },
        )
        self.assertEqual([h["text"] for h in batch.json()["added"]], ["a tree thief"])
        self.assertEqual(batch.json()["skipped"], ["a carol singer"])
        self.assertEqual(self.request("DELETE", f"hints/{hint['id']}").status_code, 204)
        self.assertEqual(
            [h["text"] for h in self.request("GET", "hints?theme=christmas").json()],
            ["a tree thief"],
        )

    def test_retired_hints_are_not_listed_and_can_be_added_again(self) -> None:
        [hint] = self.add("castle", [("a couch king", "The Couch King")]).json()[
            "added"
        ]
        path = f"hints/{hint['id']}"
        self.assertEqual(self.request("DELETE", path).status_code, 204)
        self.assertEqual(self.request("GET", "hints").json(), [])
        again = self.request("DELETE", path)
        self.assertEqual(again.status_code, 404)
        self.assertEqual(again.json()["detail"], "No such hint")
        self.assertEqual(
            self.add("castle", [("a couch king", "The Couch King")]).json()["skipped"],
            [],
        )

    def test_a_retired_hint_is_used_until_the_end_of_the_day(self) -> None:
        with self.session_factory() as session:
            hint = ThemeHint(
                theme="volcano",
                text="a sauna regular",
                premade_title="Lord of the Top Bench",
                created_at=datetime(2026, 1, 1, tzinfo=UTC),
            )
            session.add(hint)
            session.commit()
            hint_id = hint.id
        self.assertEqual(self.request("DELETE", f"hints/{hint_id}").status_code, 204)

        # A server whose day 1 is today, when the hint was retired.
        server = Server(is_test=False, launched_at=datetime.now(UTC))
        with self.session_factory() as session:
            today, tomorrow = (
                [h.text for h in days.hints_on(session, server, day, Theme.VOLCANO)]
                for day in (1, 2)
            )
        self.assertEqual(today, ["a sauna regular"])
        self.assertEqual(tomorrow, [])


class ContentBatchTests(ContentTestCase):
    def add_batch(self, rows: list[tuple[str, str, str]]):
        return self.request(
            "POST",
            "hints/batch",
            json={
                "hints": [
                    {"theme": theme, "text": text, "premade_title": title}
                    for theme, text, title in rows
                ]
            },
        )

    def test_adds_hints_of_several_themes_at_once(self) -> None:
        self.add("volcano", [("a sauna regular", "Lord of the Top Bench")])
        response = self.add_batch(
            [
                ("volcano", " a toast burner ", " The Toast Incinerator "),
                ("snow", "a toast burner", "Frozen Toast"),
                ("volcano", "A Sauna Regular", "Another"),
            ]
        )
        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertEqual(
            [(h["theme"], h["text"], h["premade_title"]) for h in body["added"]],
            [
                ("volcano", "a toast burner", "The Toast Incinerator"),
                ("snow", "a toast burner", "Frozen Toast"),
            ],
        )
        # The theme had it already: skipped, as with a single add.
        self.assertEqual(body["skipped"], ["A Sauna Regular"])
        self.assertEqual(len(self.request("GET", "hints").json()), 3)

    def test_a_wrong_row_rejects_the_whole_batch(self) -> None:
        ok = ("volcano", "a toast burner", "The Toast Incinerator")
        for wrong in (
            ("moon", "a moon walker", "Moon Walker"),
            ("snow", "  ", "Nobody"),
            ("snow", "a skier", "  "),
            ("snow", "a skier", "x" * 61),
        ):
            response = self.add_batch([ok, wrong])
            self.assertEqual(response.status_code, 422, wrong)
        self.assertEqual(self.add_batch([]).status_code, 422)
        repeated = self.add_batch(
            [ok, ("snow", "a skier", "Ski"), ("volcano", "A TOAST BURNER", "X")]
        )
        self.assertEqual(repeated.status_code, 422)
        self.assertEqual(
            repeated.json()["detail"], ["Row 3 repeats row 1: A TOAST BURNER"]
        )
        self.assertEqual(self.request("GET", "hints").json(), [])

    def test_takes_up_to_a_thousand_rows(self) -> None:
        rows = [("forest", f"a walker no. {i}", f"Walker {i}") for i in range(1001)]
        self.assertEqual(self.add_batch(rows).status_code, 422)
        response = self.add_batch(rows[:1000])
        self.assertEqual(response.status_code, 201, response.text)
        self.assertEqual(len(response.json()["added"]), 1000)


class SetupHintContentTests(ContentTestCase):
    def add_setup(self, prompt: str, texts: list[str]):
        return self.request(
            "POST", "setup-hints", json={"prompt": prompt, "texts": texts}
        )

    def test_starter_prompts_are_added_once_per_prompt_type(self) -> None:
        response = self.add_setup(
            "alter", ["Them by night", " them BY night ", "Them on holiday"]
        )
        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertEqual(
            [(h["prompt"], h["text"]) for h in body["added"]],
            [("alter", "Them by night"), ("alter", "Them on holiday")],
        )
        self.assertEqual(body["skipped"], ["them BY night"])
        # Another type may have the same text.
        self.assertEqual(
            len(self.add_setup("basic", ["Them by night"]).json()["added"]), 1
        )
        listed = self.request("GET", "setup-hints?prompt=alter").json()
        self.assertEqual(
            [h["text"] for h in listed], ["Them by night", "Them on holiday"]
        )
        self.assertEqual(len(self.request("GET", "setup-hints").json()), 3)

    def test_rejects_unknown_prompt_types_and_empty_texts(self) -> None:
        self.assertEqual(self.add_setup("wizard", ["Them"]).status_code, 422)
        self.assertEqual(self.add_setup("hero", ["  "]).status_code, 422)
        self.assertEqual(self.add_setup("hero", []).status_code, 422)

    def test_retired_starter_prompts_are_no_longer_given_out(self) -> None:
        [kept, retired] = self.add_setup(
            "knight", ["Their loyal companion", "Their sworn rival"]
        ).json()["added"]
        path = f"setup-hints/{retired['id']}"
        self.assertEqual(self.request("DELETE", path).status_code, 204)
        self.assertEqual(
            [h["text"] for h in self.request("GET", "setup-hints").json()],
            ["Their loyal companion"],
        )
        again = self.request("DELETE", path)
        self.assertEqual(again.status_code, 404)
        self.assertEqual(again.json()["detail"], "No such starter prompt")
        with self.session_factory() as session:
            assignments = [SetupAssignment(prompt="knight") for _ in range(4)]
            give_hints(session, assignments)
            self.assertEqual({a.hint.text for a in assignments}, {kept["text"]})

    def add_setup_batch(self, rows: list[tuple[str, str]]):
        return self.request(
            "POST",
            "setup-hints/batch",
            json={"hints": [{"prompt": p, "text": t} for p, t in rows]},
        )

    def test_starter_prompts_of_several_types_at_once(self) -> None:
        self.add_setup("alter", ["Them by night"])
        response = self.add_setup_batch(
            [
                ("alter", "Them on holiday"),
                ("mage", "Their hidden talent"),
                ("alter", " them BY night "),
            ]
        )
        self.assertEqual(response.status_code, 201, response.text)
        body = response.json()
        self.assertEqual(
            [(h["prompt"], h["text"]) for h in body["added"]],
            [("alter", "Them on holiday"), ("mage", "Their hidden talent")],
        )
        self.assertEqual(body["skipped"], ["them BY night"])

    def test_a_wrong_starter_row_rejects_the_whole_batch(self) -> None:
        ok = ("alter", "Them on holiday")
        self.assertEqual(
            self.add_setup_batch([ok, ("wizard", "Them")]).status_code, 422
        )
        self.assertEqual(self.add_setup_batch([ok, ("mage", " ")]).status_code, 422)
        repeated = self.add_setup_batch([ok, ("alter", "THEM ON HOLIDAY")])
        self.assertEqual(repeated.status_code, 422)
        self.assertEqual(
            repeated.json()["detail"], ["Row 2 repeats row 1: THEM ON HOLIDAY"]
        )
        too_many = [("basic", f"Them no. {i}") for i in range(1001)]
        self.assertEqual(self.add_setup_batch(too_many).status_code, 422)
        self.assertEqual(self.request("GET", "setup-hints").json(), [])
