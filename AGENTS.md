## Development Workflow

**IMPORTANT**: After any code change, bug fix, or feature addition/removal, you MUST complete all of these steps:

1. **Update README.md** if the change affects:
   - Usage examples or commands
   - Installation instructions
   - Configuration options
   - Available features

2. **Update CHANGELOG.md**:
   - Add new version number following semantic versioning (MAJOR.MINOR.PATCH)
   - Add entry under appropriate category (Added, Changed, Fixed, Removed)
   - Include date in format YYYY-MM-DD

3. **Update docs/improvements-and-features.md**:
   - When a listed feature or improvement is 100% finished, append ` - DONE` to its heading
   - Do not mark partially completed work as done

4. **Commit and push changes**:
   - Use `git add` to stage all modified files (README.md, CHANGELOG.md, and code files)
   - Create descriptive commit message following existing style
   - Push to remote repository with `git push`

5. **Clean up build artifacts after every push**:
   - Run `cargo clean` in the repo root to delete `target/` (Rust build output grows to 20 GB+ otherwise)
   - Remove other git-ignored build output that can be regenerated, such as `apps/windows/dist/`
   - Do not delete `.env`, `apps/windows/node_modules/` or the bundled libmpv files in `apps/windows/src-tauri/lib/`. They are needed to build and run, and some cannot be regenerated from the repo
   - Check with `git status --ignored --short` that only the expected ignored files remain
