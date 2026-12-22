"""Fail if native SDK integration tests are missing, skipped or unsuccessful."""
from pathlib import Path
from xml.etree import ElementTree

REPORTS = Path(__file__).resolve().parents[1] / "android/app/build/test-results/testDebugUnitTest"
REQUIRED = {
    "SdkVaultIntegrationTest": {
        "localizedSelectionReopensWithCanonicalHistoryAndPreviousWeight",
        "switchingLanguagesAcrossRecoveryPreservesDraftAndPublishesOnce",
    },
    "StagedWorkoutRecoveryTest": {
        "stagedInputSurvivesRecreationWithoutStartingTheClockOrCreatingHistory",
    },
}


def check(report, required):
    if not report.is_file():
        raise SystemExit(f"Missing SDK test results at {report}")
    try:
        suite = ElementTree.parse(report).getroot()
    except ElementTree.ParseError as error:
        raise SystemExit(f"Invalid SDK test report {report.name}: {error}") from error
    cases = suite.findall("testcase")
    if not cases or suite.get("tests", str(len(cases))) != str(len(cases)):
        raise SystemExit(f"Empty or incomplete SDK test report: {report.name}")
    missing = required - {case.get("name") for case in cases}
    if missing:
        raise SystemExit("Missing SDK tests: " + ", ".join(sorted(missing)))
    for case in cases:
        for result in ("skipped", "failure", "error"):
            if case.find(result) is not None:
                raise SystemExit(f"SDK test {case.get('name')}: {result}")
    for field in ("skipped", "failures", "errors"):
        if suite.get(field, "0") != "0":
            raise SystemExit(f"{report.name}: {field}={suite.get(field)}")
    print(f"Verified {len(cases)} tests in {report.name}, none skipped.")


if __name__ == "__main__":
    for name, required in REQUIRED.items():
        check(REPORTS / f"TEST-com.yuanjiasu.syntax.{name}.xml", required)
