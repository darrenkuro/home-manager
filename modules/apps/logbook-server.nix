# Logbook, always on: http://localhost:8787, started at login and again whenever it ends. MacBook only: the live database
# is here. What runs is ~/Applications/Logbook.app (built by Logbook's scripts/mac-app/build.sh), a small signed program
# that starts node on ~/.local/share/logbook-app, a clone of Logbook's own (scripts/go-live.sh there makes and updates
# it): macOS gives its rights to the app, and keeps them when node changes. Both are made before the first `re`, and the
# app gets Full Disk Access by hand: System Settings, Privacy & Security.
#   launchctl kickstart -k gui/$UID/com.darrenkuro.logbook; tail -f ~/Library/Logs/logbook.log
{ homeDir, ... }: let
    log = "${homeDir}/Library/Logs/logbook.log"; # Logbook empties it at 5 MB, what it held is logbook.log.1
in
{
    launchd.agents.logbook = {
        enable = true;
        config = {
            Label = "com.darrenkuro.logbook";
            ProgramArguments = [ "${homeDir}/Applications/Logbook.app/Contents/MacOS/logbook" ];
            AssociatedBundleIdentifiers = "com.darrenkuro.logbook"; # its name in Login Items
            RunAtLoad = true;
            KeepAlive = true;
            ProcessType = "Interactive"; # he waits for its pages; its jobs lower themselves
            StandardOutPath = log;
            StandardErrorPath = log;
        };
    };
}
