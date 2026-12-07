# Seder Notebook

The iPad notebook of [Seder](https://seder.study): handwriting with Apple Pencil, connected to the student's courses.
v0.1 is the ink build: notebooks, pages, Apple's full pen tool set, papers, zoom, PDF export, saved on the device.

- Rules for contributors and agents: [CLAUDE.md](CLAUDE.md)
- The code is public, not open source: no license is granted.

## Build

Needs Xcode 26+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
xcodegen generate
open SederNotebook.xcodeproj
```

Without Xcode, push a branch and open a pull request: CI builds, tests on an iPad simulator and attaches screenshots.
