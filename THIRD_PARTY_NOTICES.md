# Third-party notices

## Mihomo

DualWARP builds and links [Mihomo v1.19.34](https://github.com/MetaCubeX/mihomo/tree/v1.19.34)
into the native Android and iOS libraries. That version is distributed under the
[GNU General Public License, version 3](LICENSES/GPL-3.0.txt). The pinned source
and its dependencies are recorded in [core/go.mod](core/go.mod) and
[core/go.sum](core/go.sum).

The MIT license covers the original DualWARP source. Distribution of app
binaries that link the pinned Mihomo version is subject to GPL-3.0, including
its license notice and Corresponding Source requirements. The build scripts in
this repository show how the native libraries and apps are assembled.

## Map and icons

- The map and country positions are derived from public-domain
  [Natural Earth data](https://www.naturalearthdata.com/about/terms-of-use/).
- [Solar Icons](https://github.com/saoudi-h/solar-icons) uses original icons by
  480 Design licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

The Flutter and Go lockfiles identify the remaining dependency versions. Their
respective licenses apply.

## Services and trademarks

DualWARP uses [IPWhois](https://ipwhois.io/) to look up the approximate
location of the WARP exit IP. Cloudflare, WARP and 1.1.1.1 are trademarks of
Cloudflare, Inc. DualWARP is an independent project with no affiliation with
or endorsement by Cloudflare.
