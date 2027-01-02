# Ruleset templates for adopting projects

`git wgse-flow init` writes importable copies of these into the project, at
`.github/wgse-flow/rulesets/`, with the Releaser team's numeric id and the configured
branch names substituted. Import them on GitHub (Repository → Settings → Rules →
Rulesets → **Import ruleset**) or with

```bash
gh api --method POST repos/<owner>/<repo>/rulesets --input .github/wgse-flow/rulesets/develop-core.json
```

in this order. The `check` workflow must exist and pass **before** step 1 is imported:
a required status check that never appears deadlocks every pull request, and the fix
cannot land either (the smoke test hit exactly this on 2026-12-31).

1. `develop-core.json` — pull requests required, the `wgse-flow/check` check required,
   force pushes and deletions blocked, merge methods limited to **squash and merge**
   (never rebase). Squash for ordinary work is a convention checked by
   `git wgse-flow doctor`; the hard restriction would be wrong: GitHub does not let a
   bypass actor escape a merge-type rule, so squash-only on develop would make the
   back-merge impossible.
2. `develop-approvals.json` — one approval required on develop, with a Releaser-team
   bypass (for pull requests only), so a Releaser can land the back-merge without
   waiting for a review. It repeats the squash-and-merge list on purpose: the ruleset
   API fills an omitted `allowed_merge_methods` with every method the repository
   enables, rebase included, so every `pull_request` rule on develop must state the
   list explicitly.
3. `master-core.json` — merge-commit-only landing on master, required check, force
   pushes and deletions blocked. No bypass: this binds Releasers too.
4. `master-releasers-only.json` — only the Releaser team may update master.
5. `version-tags.json` — only the Releaser team may create, update or delete `v*` tags.

The templates carry the placeholder `actor_id: 0` where a ruleset needs the Releaser
team's numeric id; run

```bash
gh api orgs/<org>/teams/<team-slug> --jq .id
```

to look one up by hand. `git wgse-flow init` performs this substitution automatically,
and `git wgse-flow doctor` verifies the imported rulesets against this layout.
