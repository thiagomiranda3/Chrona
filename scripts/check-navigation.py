"""Inspect AppKit focus cycles only in isolated debug previews. No global events or system settings."""
import argparse
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parents[1]
common = ("overview daily timeline applications categories calendar focus insights ask atlas intelligence "
          "context records goals reports settings").split()
personal = "routine journal discover lab inventory memories journey weekend rules".split()
work = common + ["tasks", "planning", "timesheet", "projects"]
all_pages = common + personal + ["work." + page for page in work]
standard = ["overview", "applications", "settings", "work.planning", "work.timesheet", "work.tasks"]
sheets = {
    "categoryList": ("applications", {"CHRONA_CATEGORIES": "review"}),
    "categoryMissing": ("applications", {"CHRONA_CATEGORIES": "review", "CHRONA_CATEGORY_STEP": "filtered"}),
    "categoryConfirm": ("applications", {"CHRONA_CATEGORIES": "review", "CHRONA_CATEGORY_STEP": "confirm"}),
    "work.categoryConfirm": ("applications", {"CHRONA_CATEGORIES": "review", "CHRONA_CATEGORY_STEP": "confirm"}),
    "resources": ("settings", {"CHRONA_RESOURCE": "single"}),
    "work.resources": ("settings", {"CHRONA_RESOURCE": "compare"}),
    "work.automation": ("timesheet", {"CHRONA_SHEET": "0", "CHRONA_AUTOMATE": "1"}),
    "work.automationCompare": ("timesheet", {"CHRONA_SHEET": "0", "CHRONA_AUTOMATE": "compare"}),
    "work.booksPost": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "booksPost"}),
    "work.booksReview": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "booksReview"}),
    "work.protectedSetup": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "todoist", "CHRONA_PROTECTED_SOURCE": "setup"}),
    "work.protectedSaved": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_PROTECTED_SOURCE": "saved"}),
    "work.protectedUnlock": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_PROTECTED_SOURCE": "unlock"}),
    "work.extended": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "github", "CHRONA_EXTENDED": "1"}),
    "work.gitlabTrack": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "gitlab", "CHRONA_PUBLIC_TRACK": "enable"}),
    "work.gitlabSaved": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_GITLAB_SAVED": "1", "CHRONA_PUBLIC_TRACK": "saved"}),
    "work.publicTrack": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "github", "CHRONA_PUBLIC_TRACK": "enable"}),
    "work.publicSaved": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_PUBLIC_TRACK": "saved"}),
    "work.watchTasks": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_WATCH_TASKS": "1", "CHRONA_CONNECT": "github"}),
    "work.watchActive": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_WATCH_ACTIVE": "1"}),
    "work.notionTask": ("planning", {"CHRONA_TASK_DESTINATION": "notion"}),
    "work.notionReview": ("planning", {"CHRONA_TASK_DESTINATION": "notionReview"}),
    "work.todoistTask": ("planning", {"CHRONA_TASK_DESTINATION": "todoist"}),
    "work.todoistReview": ("planning", {"CHRONA_TASK_DESTINATION": "todoistReview"}),
    "work.asanaTask": ("planning", {"CHRONA_TASK_DESTINATION": "asana"}),
    "work.clickupTask": ("planning", {"CHRONA_TASK_DESTINATION": "clickup"}),
    "work.asanaReview": ("planning", {"CHRONA_TASK_DESTINATION": "asanaReview"}),
    "work.clickupReview": ("planning", {"CHRONA_TASK_DESTINATION": "clickupReview"}),
    "work.glIssue": ("planning", {"CHRONA_GL_ISSUE": "setup"}),
    "work.glReview": ("planning", {"CHRONA_GL_ISSUE": "review"}),
    "work.ghIssue": ("planning", {"CHRONA_GH_ISSUE": "setup"}),
    "work.ghReview": ("planning", {"CHRONA_GH_ISSUE": "review"}),
    "work.issue": ("planning", {"CHRONA_NEW_ISSUE": "team"}),
    "work.issueTeam": ("planning", {"CHRONA_NEW_ISSUE": "choose"}),
    "work.issueReview": ("planning", {"CHRONA_NEW_ISSUE": "review"}),
    "detours": ("intelligence", {"CHRONA_DETOURS": "1"}),
    "work.detours": ("intelligence", {"CHRONA_DETOURS": "1"}),
    "scenarioDays": ("intelligence", {"CHRONA_SCENARIO": "tag", "CHRONA_DAY_REVIEW": "1"}),
    "work.scenarioDays": ("intelligence", {"CHRONA_SCENARIO": "all", "CHRONA_DAY_REVIEW": "1"}),
    "scenarioLimit": ("intelligence", {"CHRONA_SCENARIO": "tag", "CHRONA_LIMIT": "1"}),
    "work.scenarioLimit": ("intelligence", {"CHRONA_SCENARIO": "all", "CHRONA_LIMIT": "1"}),
    "phases": ("journal", {"CHRONA_JOURNAL": "3"}),
    "weekPairs": ("discover", {"CHRONA_DISCOVER": "1", "CHRONA_WEEK_PAIRS": "1"}),
    "weekCategory": ("discover", {"CHRONA_DISCOVER": "1", "CHRONA_WEEK_PAIRS": "1", "CHRONA_VALUE_CATEGORY": "Development"}),
    "weeklyReview": ("discover", {"CHRONA_DISCOVER": "1"}),
    "weeklyValues": ("discover", {"CHRONA_DISCOVER": "1", "CHRONA_DISCOVER_VALUES": "1"}),
    "wrappedValues": ("discover", {"CHRONA_DISCOVER": "3", "CHRONA_DISCOVER_VALUES": "1"}),
    "wrappedReview": ("discover", {"CHRONA_DISCOVER": "3"}),
    "wineApps": ("applications", {"CHRONA_WINDOWS": "1"}),
    "wineProfile": ("applications", {"CHRONA_WINDOWS": "1", "CHRONA_PROFILE": "SkyRacers.exe"}),
    "controller": ("settings", {"CHRONA_SETTINGS": "2"}),
    "work.suggestedHours": ("timesheet", {"CHRONA_SHEET": "4"}),
    "profileHours": ("applications", {"CHRONA_PROFILE": "com.apple.dt.Xcode"}),
    "profileDates": ("applications", {"CHRONA_PROFILE": "com.apple.dt.Xcode", "CHRONA_PROFILE_HOUR": "1"}),
    "work.profileHours": ("applications", {"CHRONA_PROFILE": "com.apple.dt.Xcode"}),
    "work.profileDates": ("applications", {"CHRONA_PROFILE": "com.apple.dt.Xcode", "CHRONA_PROFILE_HOUR": "1"}),
    "hourValues": ("discover", {"CHRONA_DISCOVER": "2", "CHRONA_HOUR_VALUES": "hours"}),
    "hourApps": ("discover", {"CHRONA_DISCOVER": "2", "CHRONA_HOUR_VALUES": "apps", "CHRONA_VALUE_CATEGORY": "Development"}),
    "coach": ("daily", {"CHRONA_COACH": "1"}),
    "ratingActivity": ("daily", {"CHRONA_RATINGS": "activity"}),
    "activityEmpty": ("daily", {"CHRONA_RATINGS": "activityEmpty"}),
    "ratings": ("daily", {"CHRONA_RATINGS": "history"}),
    "emptyRatings": ("daily", {"CHRONA_RATINGS": "empty"}),
    "outcomes": ("daily", {"CHRONA_COACH": "1", "CHRONA_OUTCOMES": "all"}),
    "openOutcomes": ("daily", {"CHRONA_COACH": "1", "CHRONA_OUTCOMES": "open"}),
    "writtenOutcome": ("daily", {"CHRONA_COACH": "1", "CHRONA_OUTCOMES": "written"}),
    "emptyOutcomes": ("daily", {"CHRONA_COACH": "1", "CHRONA_OUTCOMES": "empty"}),
    "timeMachine": ("discover", {"CHRONA_DISCOVER": "2"}),
    "journeyValues": ("journey", {"CHRONA_JOURNEY": "streak", "CHRONA_JOURNEY_SEARCH": "Safari", "CHRONA_JOURNEY_VALUES": "1"}),
    "journeyReturns": ("journey", {"CHRONA_JOURNEY": "returns", "CHRONA_JOURNEY_SEARCH": "Safari", "CHRONA_JOURNEY_RETURNS": "1"}),
    "weekendApps": ("weekend", {"CHRONA_WEEKEND": "1"}),
    "weekendCategories": ("weekend", {"CHRONA_WEEKEND": "2"}),
    "phaseApps": ("journal", {"CHRONA_JOURNAL": "3", "CHRONA_PHASE_APPS": "1"}),
    "goalHistory": ("goals", {"CHRONA_GOALS": "history"}),
    "work.limitHistory": ("goals", {"CHRONA_GOALS": "weekly"}),
    "goalSelection": ("goals", {"CHRONA_GOALS": "filtered"}),
    "goalRows": ("goals", {"CHRONA_GOALS": "list"}),
    "newGoal": ("goals", {"CHRONA_GOALS": "new"}),
    "goalSubjects": ("goals", {"CHRONA_GOALS": "subjects"}),
    "work.editGoal": ("goals", {"CHRONA_GOALS": "edit"}),
    "scenario": ("intelligence", {"CHRONA_SCENARIO": "tag"}),
    "work.scenario": ("intelligence", {"CHRONA_SCENARIO": "all"}),
    "balanceDays": ("memories", {"CHRONA_BALANCE": "1"}),
    "askDates": ("ask", {"CHRONA_ASK_DATES": "1"}),
    "recentHours": ("ask", {"CHRONA_ASK": "Total last 48 hours", "CHRONA_ASK_CHART": "1"}),
    "work.calendarFile": ("planning", {"CHRONA_PLANNER": "calendarFile"}),
    "work.planZap": ("planning", {"CHRONA_ZAP": "edit"}),
    "work.planZapReview": ("planning", {"CHRONA_ZAP": "review"}),
    "work.zap": ("tasks", {"CHRONA_ZAP": "edit"}),
    "work.zapReview": ("tasks", {"CHRONA_ZAP": "review"}),
    "work.agendaGaps": ("planning", {"CHRONA_PLANNER": "calendar", "CHRONA_WEEK": "0", "CHRONA_AGENDA_GAPS": "review"}),
    "work.agendaCovered": ("planning", {"CHRONA_PLANNER": "calendar", "CHRONA_WEEK": "0", "CHRONA_AGENDA_GAPS": "empty"}),
    "work.agenda": ("planning", {"CHRONA_PLANNER": "calendar", "CHRONA_WEEK": "0"}),
    "work.agendaWeek": ("planning", {"CHRONA_PLANNER": "calendar", "CHRONA_WEEK": "1"}),
    "work.agendaEdit": ("planning", {"CHRONA_PLANNER": "calendar", "CHRONA_WEEK": "0", "CHRONA_AGENDA_EDIT": "1"}),
    "work.glTime": ("tasks", {"CHRONA_GL_TIME": "edit"}),
    "work.glTimeReview": ("tasks", {"CHRONA_GL_TIME": "review"}),
    "work.sendTime": ("tasks", {"CHRONA_SEND_TIME": "edit"}),
    "work.confirmTime": ("tasks", {"CHRONA_SEND_TIME": "review"}),
    "work.dayEntries": ("timesheet", {"CHRONA_ENTRIES": "day"}),
    "work.projectEntries": ("timesheet", {"CHRONA_ENTRIES": "project"}),
    "work.projectTag": ("ask", {"CHRONA_ASK": "Tag Studio in project Atlas last week", "CHRONA_ASK_CHART": "1"}),
    "work.projectRanks": ("ask", {"CHRONA_ASK": "Top projects last week"}),
    "work.projectDetail": ("ask", {"CHRONA_ASK": "Time in project Atlas last week"}),
    "answerChart": ("ask", {"CHRONA_ASK": "Total last 30 days", "CHRONA_ASK_CHART": "1"}),
    "tagRanks": ("ask", {"CHRONA_ASK": "Top tags last week"}),
    "planValues": ("routine", {"CHRONA_PLAN_VALUES": "1"}),
    "work.results": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "results"}),
    "work.account": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "export"}),
    "work.xeroDraft": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "xeroDraft"}),
    "work.draftReview": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "draftReview"}),
    "work.xero": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "xero"}),
    "work.quickBooks": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_ACCOUNT": "quickBooks"}),
    "pixels": ("atlas", {"CHRONA_ATLAS": "pixels"}),
    "atlasRace": ("atlas", {"CHRONA_ATLAS": "race"}),
    "atlasCompare": ("atlas", {"CHRONA_ATLAS": "compare"}),
    "atlasCategories": ("atlas", {"CHRONA_ATLAS": "compare", "CHRONA_COMPARE_GROUP": "categories", "CHRONA_COMPARE_ORDER": "decrease"}),
    "atlasCompareValues": ("atlas", {"CHRONA_ATLAS": "compare", "CHRONA_VALUES": "1"}),
    "atlasCalendar": ("atlas", {"CHRONA_ATLAS": "calendar"}),
    "values": ("atlas", {"CHRONA_ATLAS": "river", "CHRONA_VALUES": "1"}),
    "smart": ("rules", {"CHRONA_RULES": "4", "CHRONA_SMART": "1"}),
    "commits": ("context", {"CHRONA_GIT": "1"}),
    "experiments": ("lab", {"CHRONA_LAB": "1"}),
    "work.eventList": ("tasks", {"CHRONA_EVENTS": "1", "CHRONA_QUEUE": "list"}),
    "work.eventDay": ("tasks", {"CHRONA_EVENTS": "1", "CHRONA_QUEUE": "day"}),
    "work.event": ("tasks", {"CHRONA_EVENTS": "1", "CHRONA_QUEUE": "1"}),
    "work.draft": ("projects", {"CHRONA_PROJECT_DRAFT": "1"}),
    "work.estimates": ("planning", {"CHRONA_PLANNER": "estimates"}),
    "work.accuracy": ("planning", {"CHRONA_PLANNER": "accuracy"}),
    "work.planChanges": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_PLAN_CHANGES": "1"}),
    "work.planSearch": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_DESTINATIONS": "1", "CHRONA_IMPORT_QUERY": "atlas"}),
    "work.routes": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_DESTINATIONS": "1"}),
    "work.clickup": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "clickup"}),
    "work.linear": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "linear"}),
    "work.linearProjects": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "linearProjects"}),
    "work.jira": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "jira"}),
    "work.jiraReview": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_JIRA_REVIEW": "1"}),
    "work.gitlabReview": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_GITLAB_REVIEW": "1"}),
    "work.gitlab": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "gitlab"}),
    "work.github": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "github"}),
    "work.asana": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "asana"}),
    "work.notion": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "notion"}),
    "work.todoist": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_CONNECT": "todoist"}),
    "work.feed": ("planning", {"CHRONA_PLANNER": "intake", "CHRONA_FEED": "1"}),
    "work.intake": ("planning", {"CHRONA_PLANNER": "intake"}),
    "work.quitTimer": ("settings", {"CHRONA_SETTINGS": "3", "CHRONA_QUIT_TIMER": "1"}),
    "work.browserLaunch": ("settings", {"CHRONA_SETTINGS": "3", "CHRONA_AUTO_TIMER": "browser"}),
    "work.appTimer": ("settings", {"CHRONA_SETTINGS": "3", "CHRONA_AUTO_TIMER": "1"}),
    "work.copies": ("planning", {"CHRONA_PLANNER": "files", "CHRONA_COPIES": "1"}),
    "work.proxy": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_TEMP": "proxy"}),
    "work.directory": ("planning", {"CHRONA_PLANNER": "capacity", "CHRONA_DIRECTORY": "check"}),
    "work.directoryNames": ("planning", {"CHRONA_PLANNER": "capacity", "CHRONA_DIRECTORY": "review"}),
    "work.weeklyCapacity": ("planning", {"CHRONA_PLANNER": "capacity", "CHRONA_DAILY_LOAD": "1"}),
    "work.monthlyCapacity": ("planning", {"CHRONA_PLANNER": "capacity", "CHRONA_CAPACITY": "month"}),
    "work.staff": ("planning", {"CHRONA_PLANNER": "capacity", "CHRONA_STAFF": "review"}),
    "work.temporary": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_TEMP": "1"}),
    "work.stripeCLI": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_MATCH": "cli"}),
    "work.match": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_MATCH": "1"}),
    "work.csvUndo": ("timesheet", {"CHRONA_WORK_UNDO": "1"}),
    "work.csvIntro": ("timesheet", {"CHRONA_WORK_CSV": "empty"}),
    "work.csvZone": ("timesheet", {"CHRONA_WORK_CSV": "zone"}),
    "work.csvSetup": ("timesheet", {"CHRONA_WORK_CSV": "setup"}),
    "work.csvReview": ("timesheet", {"CHRONA_WORK_CSV": "review"}),
    "work.csvSkipped": ("timesheet", {"CHRONA_WORK_CSV": "skipped"}),
    "work.profit": ("timesheet", {"CHRONA_SHEET": "1", "CHRONA_PROFIT": "client"}),
    "work.rates": ("timesheet", {"CHRONA_SHEET": "1", "CHRONA_PROFIT": "rate"}),
    "work.split": ("timesheet", {"CHRONA_SHEET": "1", "CHRONA_PROFIT": "task", "CHRONA_PROFIT_SORT": "losses"}),
    "work.fee": ("timesheet", {"CHRONA_SHEET": "1", "CHRONA_PROFIT": "fee"}),
    "work.checkout": ("timesheet", {"CHRONA_SHEET": "2", "CHRONA_LINKS": "1"}),
}
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--all", action="store_true", help="Include every page and selected sheets")
parser.add_argument("--english", action="store_true")
parser.add_argument("pages", nargs="*")
args = parser.parse_args()
pages = args.pages or (all_pages + list(sheets) if args.all else standard)
failed = []
for name in pages:
    if name not in all_pages and name not in sheets:
        parser.error(f"Unknown preview {name}")
    page, extra = sheets.get(name, (name.split(".")[-1], {}))
    for language in (["en"] if args.english else ["en", "pt-BR"]):
        with TemporaryDirectory() as home:
            env = {key: value for key, value in os.environ.items() if not key.startswith("CHRONA_")}
            env.update(HOME=home, TMPDIR=home + "/", CFFIXED_USER_HOME=home,
                       CHRONA_PAGE=page, CHRONA_PERIOD="seven", CHRONA_SMALL="narrow",
                       CHRONA_KEYS="1", CHRONA_TAB="1", **extra)
            cmd = [root / ".build/debug/Chrona", "--preview", "--check-runtime", "-language", language]
            if name.startswith("work."):
                cmd.append("--professional")
            result = subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=35)
            line = next((s for s in result.stdout.splitlines() if s.startswith("focus ")), "no result")
            cycle = re.fullmatch(r"focus cycle (\d+)", line)
            label = name + " " + language
            if result.returncode or not cycle or int(cycle[1]) < 2:
                failed.append(label)
            print(label, line, flush=True)
if failed:
    raise SystemExit("Focus checks need review for " + ", ".join(failed))
