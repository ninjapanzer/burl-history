# assets/burl.svg -> burl dev's icon: the same file with its rings mirrored
# left to right, so the knot sits low and right instead of low and left
# (plan 1507, DEVICON; Paul, 2026-12-06: "mirrored, and the desktop gets a
# dev build too").
#
# Made here at build time, never committed, so the icon has one source and
# the dev icon cannot drift from it. The desktop's packages.burl-dev and the
# phone's dev APK (android/flake-module.nix) both take their icon from this.
#
# Only the `foreground` group is mirrored. The card behind it is the same
# both ways round (its gradient runs top to bottom), and the Android build
# takes the two groups apart by id, so each must stay whole.
#
# The mirror is about x = 128, the middle of a 0 0 256 256 viewBox. The
# build refuses any other viewBox, and a foreground that already carries a
# transform (a second one would replace it), rather than mirroring about
# the wrong line.
{ pkgs, svg }:

pkgs.runCommand "burl-dev.svg" { nativeBuildInputs = [ pkgs.xmlstarlet ]; } ''
  ns='-N s=http://www.w3.org/2000/svg'
  fg='//s:g[@id="foreground"]'
  [ "$(xmlstarlet sel $ns -t -v "count($fg)" ${svg})" = 1 ] \
    || { echo "${svg} has no single foreground group to mirror"; exit 1; }
  [ "$(xmlstarlet sel $ns -t -v "count($fg/@transform)" ${svg})" = 0 ] \
    || { echo "${svg}'s foreground already has a transform"; exit 1; }
  [ "$(xmlstarlet sel $ns -t -v '/s:svg/@viewBox' ${svg})" = "0 0 256 256" ] \
    || { echo "${svg}'s viewBox is not 0 0 256 256, so x = 128 is not its middle"; exit 1; }
  xmlstarlet ed $ns -i "$fg" -t attr -n transform -v 'matrix(-1 0 0 1 256 0)' \
    -u '/s:svg/s:title' -v 'burl dev' ${svg} > $out
  [ "$(xmlstarlet sel $ns -t -v "$fg/@transform" $out)" = 'matrix(-1 0 0 1 256 0)' ] \
    || { echo "the mirrored icon lost its transform"; exit 1; }
''
