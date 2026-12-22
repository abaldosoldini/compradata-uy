"""Regression tests for compiling the December OCDS pilot in memory."""

import unittest
from copy import deepcopy

from pilot_compile import classify_changes, compile_releases


OCID = "ocds-abcdef-pilot-1"


def release(release_id, date, *, tag="tender", **fields):
    return {
        "ocid": OCID,
        "id": release_id,
        "date": date,
        "tag": [tag],
        "initiationType": "tender",
        **fields,
    }


def initial_release():
    return release(
        "2025-1",
        "2025-12-31T23:30:00-03:00",
        tender={
            "id": "t-1",
            "title": "Suministros de oficina",
            "description": "Descripción vigente",
            "status": "active",
            "tenderPeriod": {"startDate": "2025-12-31T23:30:00-03:00"},
            "items": [{"id": "i-1", "quantity": 2}, {"id": "i-2", "quantity": 1}],
        },
    )


class CompileReleasesTest(unittest.TestCase):
    def test_dates_order_updates_and_awards_for_an_existing_ocid(self):
        old = initial_release()
        update = release(
            "2026-1",
            "2026-12-04T14:00:00-03:00",
            tag="tenderUpdate",
            tender={"id": "t-1", "title": "Título corregido"},
        )
        award = release(
            "2026-2",
            "2026-12-19T10:00:00-03:00",
            tag="award",
            awards=[{"id": "a-1", "status": "active", "date": "2026-12-18"}],
        )

        result = compile_releases([award, update, old])

        self.assertEqual(result["ocid"], OCID)
        self.assertEqual(result["tender"]["title"], "Título corregido")
        self.assertEqual(result["tender"]["tenderPeriod"], old["tender"]["tenderPeriod"])
        self.assertEqual(result["awards"], award["awards"])

    def test_older_release_cannot_overwrite_baseline(self):
        baseline = compile_releases([
            initial_release(),
            release("2026-1", "2026-12-10T12:00:00Z", tender={"title": "Vigente"}),
        ])
        older = release("2026-0", "2026-12-01T12:00:00Z", tender={"title": "Anterior"})

        self.assertEqual(compile_releases([older], baseline=baseline), baseline)

    def test_conservative_merge_keeps_missing_null_and_empty_values_distinct(self):
        baseline = compile_releases([initial_release()])
        incomplete = release(
            "2026-1",
            "2026-12-03T12:00:00Z",
            tag="tenderUpdate",
            tender={"description": None, "items": []},
        )

        result = compile_releases([incomplete], baseline=baseline)

        self.assertEqual(result["tender"]["title"], baseline["tender"]["title"])
        self.assertEqual(result["tender"]["description"], baseline["tender"]["description"])
        self.assertEqual(result["tender"]["items"], baseline["tender"]["items"])
        self.assertEqual(classify_changes(baseline, result), [])

    def test_strict_merge_removes_an_explicitly_null_field(self):
        baseline = compile_releases([initial_release()])
        explicit_null = release(
            "2026-1", "2026-12-03T12:00:00Z", tender={"description": None},
        )

        result = compile_releases([explicit_null], baseline=baseline, strict=True)

        self.assertNotIn("description", result["tender"])
        self.assertEqual(result["tender"]["title"], baseline["tender"]["title"])

    def test_strict_merge_keeps_identifier_of_an_item_with_null_fields(self):
        baseline = compile_releases([initial_release()])
        update = release(
            "2026-1", "2026-12-03T12:00:00Z", tender={"items": [{"id": "i-1", "quantity": None}]},
        )

        result = compile_releases([update], baseline=baseline, strict=True)

        self.assertCountEqual(result["tender"]["items"], [{"id": "i-1"}, {"id": "i-2", "quantity": 1}])

    def test_updates_children_by_id_and_keeps_quantity_zero(self):
        baseline = compile_releases([initial_release()])
        update = release(
            "2026-1",
            "2026-12-03T12:00:00Z",
            tender={"items": [{"id": "i-2", "quantity": 0}, {"id": "i-3", "quantity": 8}]},
        )
        saved_inputs = deepcopy((baseline, update))

        result = compile_releases([update], baseline=baseline)
        replayed = compile_releases([update, update], baseline=result)

        self.assertEqual(
            {item["id"]: item["quantity"] for item in result["tender"]["items"]},
            {"i-1": 2, "i-2": 0, "i-3": 8},
        )
        self.assertEqual(len(result["tender"]["items"]), 3)
        self.assertEqual(replayed, result)
        self.assertEqual((baseline, update), saved_inputs)

    def test_rejects_mixed_ocids_with_or_without_a_baseline(self):
        old = initial_release()
        other = release("2026-1", "2026-12-03T12:00:00Z", ocid="ocds-abcdef-pilot-2")

        with self.assertRaises(ValueError):
            compile_releases([old, other])
        with self.assertRaises(ValueError):
            compile_releases([other], baseline=compile_releases([old]))

    def test_ambiguous_republication_of_the_same_release_is_rejected(self):
        first = initial_release()
        conflicting = deepcopy(first)
        conflicting["tender"]["title"] = "Contenido distinto para el mismo release"

        with self.assertRaises(ValueError):
            compile_releases([first, conflicting])

    def test_compares_release_dates_as_instants_across_timezones(self):
        earlier = release("2026-1", "2026-12-03T01:00:00Z", tender={"title": "Anterior"})
        later = release("2026-2", "2026-12-02T23:00:00-03:00", tender={"title": "Vigente"})

        self.assertEqual(compile_releases([later, earlier])["tender"]["title"], "Vigente")


class ClassifyChangesTest(unittest.TestCase):
    def setUp(self):
        self.baseline = compile_releases([initial_release()])

    def test_separates_an_award_added_to_an_existing_process_from_a_modification(self):
        update = release(
            "2026-1",
            "2026-12-03T12:00:00Z",
            tag="award",
            awards=[{"id": "a-1", "status": "active"}],
            tender={"title": "Suministros y papelería"},
        )
        result = compile_releases([update], baseline=self.baseline)

        changes = classify_changes(self.baseline, result)

        self.assertCountEqual([change["kind"] for change in changes], ["new", "modified"])
        by_kind = {change["kind"]: change["path"] for change in changes}
        self.assertEqual(by_kind["new"], "/awards/a-1")
        self.assertIn("title", by_kind["modified"])

    def test_amendment_evidence_distinguishes_a_rectification(self):
        update = release(
            "2026-1",
            "2026-12-03T12:00:00Z",
            tag="tenderAmendment",
            tender={"title": "Título rectificado"},
        )
        result = compile_releases([update], baseline=self.baseline)

        changes = classify_changes(self.baseline, result, tags=update["tag"])

        self.assertEqual([change["kind"] for change in changes], ["rectification"])
        self.assertIn("title", changes[0]["path"])

    def test_cancellation_requires_an_explicit_status(self):
        update = release(
            "2026-1",
            "2026-12-03T12:00:00Z",
            tag="tenderCancellation",
            tender={"status": "cancelled"},
        )
        result = compile_releases([update], baseline=self.baseline)

        changes = classify_changes(self.baseline, result, tags=update["tag"])

        self.assertEqual(result["tender"]["status"], "cancelled")
        self.assertEqual([change["kind"] for change in changes], ["cancellation"])
        self.assertIn("status", changes[0]["path"])
        self.assertEqual(classify_changes(result, result), [])

    def test_reordering_rows_with_stable_ids_is_not_a_business_change(self):
        reordered = deepcopy(self.baseline)
        reordered["tender"]["items"].reverse()

        self.assertEqual(classify_changes(self.baseline, reordered), [])


if __name__ == "__main__":
    unittest.main()
