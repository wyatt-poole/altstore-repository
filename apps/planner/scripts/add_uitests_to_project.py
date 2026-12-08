"""Adds the PlannerUITests target and scheme to a project.yml that doesn't have them yet,
so the UI test workflow can test any branch of the app (even ones from before the tests).

    python3 add_uitests_to_project.py path/to/project.yml
"""
import sys

TARGET = """
  # UI tests (added by scripts/add_uitests_to_project.py)
  PlannerUITests:
    type: bundle.ui-testing
    platform: iOS
    sources:
      - UITests
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.wyattpoole.planner.uitests
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: Planner
    dependencies:
      - target: Planner

"""
SCHEME = """  PlannerUITests:
    build:
      targets:
        Planner: all
        PlannerUITests: [test]
    test:
      targets:
        - PlannerUITests
"""

path = sys.argv[1]
text = open(path).read()
if "PlannerUITests:" in text:
    print("project.yml already has PlannerUITests")
    sys.exit(0)
if "\nschemes:\n" not in text:
    sys.exit("project.yml has no schemes: section")
before, after = text.split("\nschemes:\n", 1)
text = before.rstrip("\n") + "\n" + TARGET + "schemes:\n" + SCHEME + after
open(path, "w").write(text)
print("added PlannerUITests to " + path)
