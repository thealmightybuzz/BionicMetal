# Third-party software

This project is licensed **GPL-2.0-only** (see [LICENSE](../LICENSE)). This page
records every piece of software that is bundled, used, or interfaced with, and
states the provenance of the code in this repository.

## 1. Bundled in the application

| Component | Version | License | Notes |
| --- | --- | --- | --- |
| CPython | 3.12.7 (macOS arm64, python-build-standalone 2024-10-16) | Python Software Foundation License 2.0 | Ships as `Contents/Resources/python` (interpreter, `libpython3.12.dylib`, standard library, a few extension modules such as `_crypt`). Unmodified; the runtime is only used to execute this project's own dispatcher script |
| Statically linked components inside that CPython build | as shipped upstream | OpenSSL (Apache-2.0), zlib (zlib license), expat (MIT), bzip2 (BSD-style), xz/liblzma (public domain), libffi (MIT), ncurses (MIT-style) | Not modified; included by the upstream standalone build |

No other binaries, libraries, fonts, images, or models are bundled. The
application binary links only Apple system frameworks (`Foundation`, `SwiftUI`,
`AppKit`, `Metal`, `MetalKit`, `CoreText`, `CryptoKit`, `Security`, `SQLite3`,
`simd`, `Combine`, `UniformTypeIdentifiers`, `Darwin`).

## 2. Invoked as separate software (not incorporated)

| Software | License | How it is used |
| --- | --- | --- |
| LM Studio and its `lms` command line tool | Proprietary (LM Studio Ltd.) | Run as an external process and spoken to over its local HTTP API. Nothing from LM Studio is copied, linked, or redistributed; the user installs it separately |
| Google Gemini API | Google API terms | Network calls from the dispatcher with the user's own API key |
| Atkinson Hyperlegible Mono | SIL Open Font License 1.1 | Referenced **by name only**; the font is not bundled. If it is not installed the app falls back to the system monospaced face |

## 3. Interoperability with LM Studio Bionic

The import feature reads a user's **own** Bionic project registry, session files
and SQLite databases so their history can be brought into BionicMetal. That is
data interoperability only:

- no Bionic source code, assets, SDK, or binaries are used;
- nothing is reverse engineered at the binary level - the import reads the data
  files Bionic writes into the user's project folders;
- the import never modifies or deletes Bionic data.

## 4. Provenance of this repository

All source files here were written for this project (agent-assisted, human
directed). Verification performed for this release:

- no file carries a third-party copyright or SPDX header;
- every Swift import is an Apple SDK module; `Package.swift` declares **no
  package dependencies**;
- the Python dispatcher imports only the standard library;
- `git log --diff-filter=A` lists 85 files, all authored here - no vendored
  files, archives, fonts, or binaries are tracked;
- no LM Studio or Bionic SDK identifiers appear anywhere in the sources.

## 5. Licensing of derivative use

BionicMetal is distributed under GPL-2.0-only, which is compatible with the
PSF-2.0 licensed runtime it bundles. If you redistribute the application
bundle, keep this file and the CPython license text that ships inside the
bundled runtime.
