# Ruleset templates for adopting projects

Import these on GitHub (Repository → Settings → Rules → Rulesets → **Import ruleset**)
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

Before importing, replace the bypass `actor_id` placeholder `0` in
`develop-approvals.json`, `master-releasers-only.json` and `version-tags.json` with
your Releaser team's numeric id:

```bash
gh api orgs/<org>/teams/<team-slug> --jq .id
```

`git wgse-flow init` performs this substitution automatically (roadmap stage 5), and
`git wgse-flow doctor` verifies the imported rulesets against this layout.
