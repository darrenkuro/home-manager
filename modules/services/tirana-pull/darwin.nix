# 42 Tirana pull — the 42admin skill's `pull` (bocal `references/pull.md`): refreshes the hub
# database from staff.42.tech (GET only), clones every new pass and attempt under evaluation into
# resources/data/repos (42learners answers only from the campus network), records the clones,
# runs the plagiarism check and prints the report into the log. A failed clone exits 1 and the
# next run reports from the same point. Work profile only (the always-on iMac on campus): it
# writes the hub file, so it must be the one writer between `tsync` runs. Needs the browser
# login to staff.42.tech and the fetch-only gh account (pedago42tirana) on this Mac.
# PARKED (2026-12-12): import commented out in root darwin.nix until Darren picks the schedule;
# the times below are a placeholder.
{ homeDir, ... }: {
    launchd.user.agents.tirana-pull = {
        serviceConfig = {
            Label = "com.darrenkuro.tirana-pull";
            ProgramArguments = [ "${homeDir}/.config/claude/skills/42admin/scripts/pull" ];
            EnvironmentVariables = {
                PATH = "${homeDir}/.nix-profile/bin:/usr/bin:/bin";
                TIRANA_ROOT = "${homeDir}/Documents/42tirana";
            };
            StartCalendarInterval = map ( d: { Weekday = d; Hour = 8; Minute = 30; } ) [
                1
                2
                3
                4
                5
            ];
            StandardOutPath = "${homeDir}/Library/Logs/tirana-pull.log";
            StandardErrorPath = "${homeDir}/Library/Logs/tirana-pull.log";
        };
    };
}
