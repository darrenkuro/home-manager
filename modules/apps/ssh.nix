{ lib, tag, ... }: {
    programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        includes = [ "~/.config/colima/ssh_config" ];
        settings = {
            "hetzner" = { HostName = "77.42.93.119"; User = "deploy"; };
            # work iMac via Tailscale MagicDNS — only reachable with the tailnet up
            "work" = { HostName = "darrens-imac.tail902a42.ts.net"; User = "darrenlu"; };
        } //
        lib.optionalAttrs ( tag == "mac" ) {
            # 42 Tirana's website server (42tirana.al's A record); port 22 is filtered by source
            # address, so it answers from the work iMac's network. The key is on both Macs only.
            "42tirana-web" = {
                HostName = "16.192.221.13";
                User = "admin";
                IdentityFile = "~/.ssh/42tirana-web-key";
                IdentitiesOnly = true;
                UseKeychain = true;
                AddKeysToAgent = true;
            };
        };
    };
}
