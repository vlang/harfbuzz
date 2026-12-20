# HarfBuzz for V

HarfBuzz 15.1.0 with precompiled, optimized libraries for macOS (with CoreText) and
glibc Linux. Graphite2, ICU and GLib integration are disabled in these archives.
HarfBuzz's FreeType integration (`hb-ft.h`) is a separate archive member: applications
that call `hb_ft_*` link their own FreeType, and others need none.

Install with a VPM version supporting `vpm-binaries.json`:

```sh
v install https://github.com/vlang/harfbuzz@v15.1.0-2
```

```v
import harfbuzz

fn main() {
	println(harfbuzz.version())
	println(harfbuzz.shapers())
}
```

The V bindings compile normally with your application, including `v -prod`.
VPM downloads the matching static native archive from this repository's GitHub
release and verifies the SHA256 pinned in `vpm-binaries.json`. Native archives
are not V compiler objects and do not depend on V's internal ABI or GC mode.
No C++ build, Meson, pkg-config or Homebrew HarfBuzz is needed on macOS or Linux.

The macOS assets support Apple Silicon (`arm64`) and Intel (`amd64`), target
macOS 11 or newer, and use Apple's Clang with `-O3 -DNDEBUG -fPIC`. They link
only system frameworks and libc++. The Linux assets support `amd64` and `arm64`,
are built with Clang on Ubuntu 22.04 (`-O3 -DNDEBUG -fPIC`), and link libstdc++.
Windows uses `pkg-config harfbuzz` and requires a HarfBuzz development package.

Release `v15.1.0` holds the first macOS archives, without the FreeType integration;
`v15.1.0-2` adds it and the Linux archives.

`version()` reports the library version; `shapers()` lists its enabled backends.
Applications with existing C ABI declarations can import the package for its
headers and link flags with `import harfbuzz as _`.

## Rebuilding release assets

```sh
v -b c -prod -memory-limit 10G run tools/build_release.vsh
```

The builder downloads upstream's checksum-pinned 15.1.0 source archive and FreeType
2.13.2's headers, generates the feature header, and builds the host's targets in
`dist/`: both macOS architectures on macOS, the host architecture on Linux. The
`Linux binaries` workflow builds the Linux archives on Ubuntu 22.04; it uploads them as
artifacts. The builder updates the checked-in public headers and the binary manifest,
keeping the other host's targets. Review and commit these together before tagging a
release. Upload the `.a` files, an `include` archive of the headers, `SHA256SUMS` and
the `*-build.json` provenance files as release assets. Keep archives out of
Git history and never replace the bytes of an existing release asset: issue a
new version/tag and update the manifest instead.

The upstream library and headers retain their original license in
`LICENSE.harfbuzz`; the V bindings and build helper use `LICENSE`.
