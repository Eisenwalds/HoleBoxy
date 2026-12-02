# HoleBoxy Documentation

This directory contains the documentation for **HoleBoxy**, an independent
collection of Unix-like command-line utilities written in Zig 0.16.0.

> HoleBoxy is **not** GNU Coreutils and is not affiliated with, endorsed by,
> or part of the GNU Project. See the manual's introduction for details.

## Before you contribute

AI coding assistants must read the repository-wide instructions in the root
[`AGENTS.md`](../AGENTS.md) before contributing. That file covers the Zig
version, build and licensing conventions, source-safety rules, and validation
requirements. Human contributors should read it as well.

The root-level `README.md` gives a short project overview and points here for
the full documentation. The root-level `LICENSE` file holds the complete Apache
License 2.0 text; the manual's License chapter reproduces it and must stay in
agreement with that file.

## Keeping the documentation accurate
- Document only behavior that the source code implements and that can be
  verified by running the utility.
- When you change a utility's options, output, or exit status, update its
  section in `holeboxy.texi` in the same change.
- Keep the License chapter consistent with the root `LICENSE` file.
- Do not modify, reformat, or "fix" the `.zig` sources while editing
  documentation.
