# modules/system/symbolic-hotkeys.nix — declarative global keyboard shortcuts (macOS).
#
# System Settings stores every keyboard shortcut in com.apple.symbolichotkeys
# under one AppleSymbolicHotKeys dict, keyed by undocumented numeric ids.
# Writing the whole dict would clobber unrelated shortcuts, so each id is
# merged individually with `defaults write -dict-add`, and only when its
# current entry differs (its XML, via plutil, against a one-shot export).
#
# Sequoia tiling ids (discovered empirically by diffing the plist):
#   237 Fill, 240/241/242/243 tile left/right/top/bottom half
# parameters = [ ascii keycode modifiers ]; 786432 = ⌃⌥, and arrow-key combos
# carry the implicit fn bit (8388608) on top: 9175040.
# An entry is { id; desc; on ? true; params ? (none); type ? (none) }: no params
# and no type = an entry with no value (`enabled` only), type alone = a value of
# that type without parameters.
{ lib, machine, ... }: let
    tiling = [
        { id = 237; desc = "Fill"; params = [ 92 42 786432 ]; }
        { id = 240; desc = "Tile Left Half"; params = [ 65535 123 9175040 ]; }
        { id = 241; desc = "Tile Right Half"; params = [ 65535 124 9175040 ]; }
        { id = 242; desc = "Tile Top Half"; params = [ 65535 126 9175040 ]; }
        { id = 243; desc = "Tile Bottom Half"; params = [ 65535 125 9175040 ]; }
    ];
    # The MacBook's other ids, exactly as they were on 2026-12-21 (the work iMac's differ, so
    # they stay undeclared there). Labels from a 2026-03 survey; "unknown" = not identified.
    macbook = map ( id: { inherit id; desc = "Mission Control / Spaces"; on = false; } )
    ( lib.range 15 26 ) ++
    [
        { id = 60; desc = "Previous input source"; on = false; params = [ 32 49 262144 ]; }
        { id = 61; desc = "Next input source"; params = [ 32 49 786432 ]; }
    ] ++
    map ( id: { inherit id; desc = "Move a space left / right"; } ) ( lib.range 79 82 ) ++ [
        { id = 98; desc = "unknown (⌘⌃/)"; params = [ 47 44 1179648 ]; }
        { id = 164; desc = "Notification Center"; on = false; params = [ 65535 65535 0 ]; }
        { id = 176; desc = "Focus"; on = false; type = "SAE1.0"; }
        { id = 233; desc = "unknown (⌘M)"; params = [ 109 46 1048576 ]; }
        { id = 235; desc = "unknown"; params = [ 65535 65535 0 ]; }
        { id = 238; desc = "Center"; params = [ 39 39 786432 ]; }
        { id = 239; desc = "Return to Previous Size"; params = [ 114 15 786432 ]; }
        { id = 244; desc = "Quarter (⌃⌥U)"; params = [ 117 32 786432 ]; }
        { id = 245; desc = "Quarter (⌃⌥I)"; params = [ 105 34 786432 ]; }
        { id = 246; desc = "Quarter (⌃⌥J)"; params = [ 106 38 786432 ]; }
        { id = 247; desc = "Quarter (⌃⌥K)"; params = [ 107 40 786432 ]; }
        { id = 257; desc = "unknown"; on = false; params = [ 65535 65535 0 ]; }
        { id = 258; desc = "unknown"; on = false; params = [ 65535 65535 0 ]; }
    ];
    hotkeys = tiling ++ lib.optionals ( machine == "mac" ) macbook;
    mkValue = hk: if hk ? params
    then
        "<key>value</key><dict><key>parameters</key><array>" +
        lib.concatMapStrings ( p: "<integer>${toString p}</integer>" ) hk.params +
        "</array><key>type</key><string>standard</string></dict>"
    else if hk ? type
    then
        "<key>value</key><dict><key>type</key><string>${hk.type}</string></dict>"
    else
        "";
    enabledXml = hk: if hk.on or true
    then
        "<true/>"
    else
        "<false/>";
    # The entry as plutil prints it (keys sorted), whitespace removed.
    mkXml = hk: "<dict><key>enabled</key>${enabledXml hk}${mkValue hk}</dict>";
    checkAndSet = hk: ''
        _cur=$(/usr/bin/plutil -extract "AppleSymbolicHotKeys.${toString
    hk.id}" xml1 -o - "$_shk" 2>/dev/null \
          | /usr/bin/tr -d '\n\t' | /usr/bin/sed -e 's|^.*<plist version="1.0">||' -e 's|</plist>$||' || true)
        if [[ "$_cur" != '${mkXml hk}' ]]; then
          echo "symbolic-hotkeys: setting ${toString hk.id} ${hk.desc}"
          /usr/bin/defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys \
            -dict-add "${toString hk.id}" '${mkXml hk}'
          _changed=1
        fi
    '';
in
{
    home.activation.symbolicHotkeys = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        _changed=0
        _shk=$(mktemp)
        /usr/bin/defaults export com.apple.symbolichotkeys - > "$_shk" 2>/dev/null || true
        ${lib.concatMapStrings checkAndSet hotkeys}
        rm -f "$_shk"
        if [[ "$_changed" == 1 ]]; then
          /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null \
            || echo "symbolic-hotkeys: log out/in to apply"
        fi
    '';
}
