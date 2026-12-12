{ pkgs, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/common.nix
    ../../modules/rocm.nix
    ../../modules/ai.nix
  ];

  boot.loader.systemd-boot = {
    enable = true;
    # /boot is a 1 GiB ESP; unbounded generations will fill it.
    configurationLimit = 10;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  networking = {
    hostName = "odysseus";
    # NetworkManager because of the Intel AC 3168 — wpa_supplicant by hand is a
    # worse trade for a card you may want occasionally. Ethernet (enp6s0) is the
    # live link and just takes DHCP.
    networkmanager.enable = true;
  };

  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  users.users.joe = {
    isNormalUser = true;
    uid = 1000;
    description = "joe";
    extraGroups = [
      "wheel" # sudo
      "video" # /dev/dri/card*
      "render" # /dev/dri/renderD* — this is the one ROCm needs
      "networkmanager"
    ];
    # Shell (zsh) and authorized SSH keys are shared with ithaca; see
    # modules/common.nix.

    # World-readable in the Nix store. It exists so the first console login and
    # the first `sudo` work; run `passwd` once you're in and it stops mattering
    # (users.mutableUsers defaults to true, so your change sticks).
    initialPassword = "changeme";
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # ssh-agent as a systemd user service; SSH_AUTH_SOCK points at it in every
  # login shell. AddKeysToAgent loads the key the first time ssh unlocks it, so
  # the passphrase is asked once per boot instead of on every use.
  programs.ssh = {
    startAgent = true;
    extraConfig = ''
      AddKeysToAgent yes
    '';
  };

  services.nfs = {
    settings = {
      nfsd."vers4.0" = true;
    };
    server = {
      enable = true;
      exports = ''
        /home/joe/Projects 192.168.1.0/24(rw,sync,no_subtree_check,insecure,all_squash,anonuid=1000,anongid=100)
      '';
    };
  };
  networking.firewall.allowedTCPPorts = [ 2049 ];

  services.tailscale.enable = true;

  # Nix binary cache on the NAS (a btrfs subvolume on its single-disk /mnt/data),
  # so a weekly GC doesn't mean rebuilding PureDarwin. Reached over Tailscale:
  # the NAS's LAN side (10.20.30.0/24) isn't routable from 192.168.1.0/24.
  # Automounted on first access, so boot never waits on the NAS. `soft` makes
  # an unreachable NAS fail with EIO instead of hanging nix; the narinfo is
  # written after its NAR, so an interrupted push can't leave a broken entry.
  fileSystems."/mnt/nix-cache" = {
    device = "100.109.104.32:/mnt/data/nix-cache";
    fsType = "nfs";
    options = [
      "nfsvers=4.2"
      "soft"
      "timeo=50"
      "noauto"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "x-systemd.after=tailscaled.service"
      "_netdev"
    ];
  };
  lanNixCache.path = "/mnt/nix-cache";

  environment.systemPackages = [
    pkgs.git # flakes fetch git inputs; without it `nixos-rebuild` on a repo fails
  ];

  # 238 GB of NVMe shared with model weights. Don't let generations pile up.
  # (NixOS's default schedule is daily; nix-darwin's is already weekly.)
  nix.gc.dates = "weekly";

  # 62 GiB RAM, no swap partition; this is the safety net.
  zramSwap.enable = true;

  # Matches the 26.05 install media. Don't bump this to chase unstable's 26.11 —
  # it isn't a version to keep current, it's a marker for which release's
  # stateful defaults this machine was built against.
  system.stateVersion = "26.05";
}
