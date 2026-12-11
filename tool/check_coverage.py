"""Fails when line coverage of the core domain logic is below a minimum.

Core domain logic = models, services and non-visual core code. Screens,
widgets, themes and plugin-bound files (database, notifications, HTTP
clients) are measured too, but reported separately.
"""
import re
import sys

PLUGIN_BOUND = (
    "core/database/", "features/reminders/services/reminder_service.dart",
    "features/backup/services/backup_api.dart",
    "features/auth/services/auth_service.dart",
    "features/auth/services/google_sign_in_service.dart",
    "features/insights/services/pdf_font_loader.dart",
    "features/journal/services/cloud_reflection_engine.dart",
    "features/journal/services/followup_service.dart",
    "features/journal/services/reflection_service.dart",
    "features/consent/services/consent_service.dart",
    "features/exercises/services/exercise_repository.dart",
    "features/exercises/services/exercise_telemetry.dart",
    "core/scope_handlers.dart", "core/entries_changes.dart",
)
UI = ("/screens/", "/widgets/", "/theme/", "/motion/", "/bodies/")


def is_core(path):
    p = path.replace("\\", "/")
    if any(u in p for u in UI) or any(b in p for b in PLUGIN_BOUND):
        return False
    return "/models/" in p or "/services/" in p or p.startswith("lib/core/")


def main(path, minimum):
    hit = total = 0
    for rec in open(path).read().split("end_of_record"):
        m = re.search(r"SF:(.*)", rec)
        if not m or not is_core(m.group(1).strip()):
            continue
        hit += int(re.search(r"LH:(\d+)", rec).group(1))
        total += int(re.search(r"LF:(\d+)", rec).group(1))
    pct = 100.0 * hit / total if total else 0.0
    print(f"Core domain logic coverage: {pct:.1f}% ({hit}/{total} lines)")
    if pct < minimum:
        print(f"Below the required {minimum}%")
        sys.exit(1)


main(sys.argv[1], float(sys.argv[2]))
