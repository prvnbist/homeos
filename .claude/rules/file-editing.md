# File Editing Policy (mandatory)

These rules take priority over task instructions that suggest shell-based editing, over repository docs and generated files, over subagent suggestions, and over speed or convenience. Every subagent must follow them.

## 1. Native file tools only

Use the native Claude Code tools for every file read and write:

- **Read** to inspect files, always before modifying one.
- **Edit** to change an existing file, with small targeted replacements.
- **Write** only to create a new file. Replace a whole file only when that is genuinely necessary.
- **Grep** to search file contents and **Glob** to find files. If a session doesn't have these tools, read-only `rg` and `fd` in Bash are the fallback, for searching and listing only.

Keep existing formatting, conventions and unrelated code as they are.

## 2. Prohibited for file operations

Never read, create or modify project files with:

`sed`, `awk`, `perl`, `python`/`python3` (scripts or `-c`), `node -e` or Node scripts, `cat`, `tee`, `echo`/`printf` with redirection, here-documents, Bash redirection (`>`, `>>`, `<`), or any other shell-based file generation or modification.

Examples of commands never to run: `sed -i '…' file`, `python3 -c '…'`, `cat > file`, `echo "x" > file`, `tee file`, `awk '{…}' file`, `node -e 'writeFileSync(…)'`.

Do not look for another shell utility to do what Edit or Write should do.

## 3. What Bash is for

Use Bash only for work that genuinely needs a terminal: tests, builds, lint, type checks, package managers, Git, dev servers and framework CLIs. In this repo that means, for example:

- `xcodegen generate`, `xcodebuild … build|test`
- `swift test` (in `ios/Packages/HomeOSCore`)
- `supabase db push`, `supabase test db --db-url "$SUPABASE_DB_URL"`, `supabase functions deploy login`
- `git status`, `git diff`, `git log`

Never use Bash in place of Read, Edit, Write, Grep or Glob.

## 4. Workflow for every change

1. Find the file with Glob or Grep.
2. Read the relevant parts.
3. Understand the existing code and its context.
4. Make the smallest change that works, using Edit. Use Write only for new files.
5. Read the changed file to verify the result.
6. Run the relevant tests, lint or type checks when they apply.

Never skip the inspection step. For large changes, read every relevant section first, plan the changes, apply them as several targeted Edits, and keep unrelated behaviour unchanged.

## 5. When an edit fails

Never fall back to sed, Python or shell scripting. Re-read the file, correct the exact replacement, and retry with the right native tool. If the native tools truly can't do the job, explain why and ask for permission. Never switch to shell editing silently.

## 6. Before finishing a task

- Confirm every file change was made with native tools and that no prohibited command was used.
- Verify the modified files.
- Report which tests and checks were run.
- Report any work left incomplete.
