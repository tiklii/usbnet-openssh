# Optional FHS shell for NixOS so Bootlin's prebuilt binaries run without root
# or global nix-ld config. Usage: nix-shell, then ./build.sh
{ pkgs ? import <nixpkgs> {} }:

(pkgs.buildFHSEnv {
  name = "usbnet-openssh-build";
  targetPkgs = pkgs: with pkgs; [
    bash
    coreutils
    curl
    file
    findutils
    gawk
    gnumake
    gnused
    gnutar
    gzip
    perl
    zip
    # Runtime libraries needed by Bootlin's toolchain-wrapper / gcc / binutils
    glibc
    zlib
    expat
    libffi
    ncurses
    mpfr
    gmp
    libmpc
  ];
  runScript = "bash";
}).env
