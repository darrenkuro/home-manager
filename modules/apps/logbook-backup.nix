# Nightly `logbook-backup` (functions/logbook-backup.sh: what it writes and keeps). Imported on the
# MacBook only, the one Mac with the live database. A home-manager agent, so `re` installs it. Asleep at
# 03:30: launchd runs it at the next wake; switched off: the next night. Nothing at login or on `re`.
# `doctor machine` flags a failed, missing or silent job. macOS may ask once for access to
# Documents and Dropbox, and nobody answers at night: start it by hand after the first `re`
#   launchctl kickstart gui/$UID/com.darrenkuro.logbook-backup; tail -f ~/Library/Logs/logbook-backup.log
{ pkgs, lib, homeDir, tag, profile, machine, ... }: {
    home.packages = [ pkgs.zstd ];

    launchd.agents.logbook-backup = {
        enable = true;
        waitForNixStore = false; # Login Items then says "logbook-backup", not "sh"
        config = {
            Label = "com.darrenkuro.logbook-backup";
            # the functions as of the last `re`, never a half-edited checkout
            ProgramArguments = [
                "/bin/zsh"
                "-fc"
                ''
                    for f in _preamble _ui logbook-backup; do . ${../../functions}/$f.sh || exit; done
                    date '+── %F %T'
                    logbook-backup
                ''
            ];
            EnvironmentVariables = {
                PATH = "${pkgs.zstd}/bin:/usr/bin:/bin:/usr/sbin:/sbin";
                HM_TAG = lib.toUpper tag;
                HM_PROFILE = lib.toUpper profile;
                HM_NAME = lib.toUpper machine;
            };
            StartCalendarInterval = [ { Hour = 3; Minute = 30; } ];
            ProcessType = "Background";
            StandardOutPath = "${homeDir}/Library/Logs/logbook-backup.log";
            StandardErrorPath = "${homeDir}/Library/Logs/logbook-backup.log";
        };
    };
}
