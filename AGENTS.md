# Agents working in Keyboard Cleaner

Keyboard Cleaner is a local macOS keyboard-lock app. Later work in this repo uses a swarm. The swarm thinks, then uses subagents. These rules override any skill default that asks for cloud workers, more than 3 subagents, or effort above medium.

## When a swarm is required

A swarm is required for non-trivial work on this repo. Non-trivial means a behavior change, a bug fix, a refactor, a build or install change, a test change, or an investigation that needs more than one check.

A swarm is also required when the user asks for one.

Subagents are spawned only in those two cases. A trivial reply, a typo, a single-file comment, or a read-only question the parent can answer does not spawn anyone.

## Parent

The parent thinks, frames the done check, fans out, aggregates, and writes one report. The parent does not hand the job off and stop.

1. Think the task through. Restate the goal and the smallest change that meets it. Write the done check before any spawn. Split the work into at most 3 slices.
2. Fan out. Spawn those subagents together, in one turn. Each kickoff starts with this line and then the goal, the slice, the done check, and the report shape (`PASS`, `ISSUES`, or `BLOCKED`, with evidence):

   `Read /Users/ankan-macbook/.grok/installed-plugins/plugins-git-pstack-87940968/pstack/skills/poteto-mode/worker.md before anything else.`

   If that plugin path is gone, use the absolute path of the folder that holds `pstack/skills/poteto-mode/worker.md`.
3. Aggregate. Read the worker results. If a result misses the done check it was given, respawn that slice once. A second miss is a gap, not a pass.
4. Report. Write one report. Include the done check, a short result table, issue one-liners, and any gap or dropout. Do not paste raw worker dumps. Do not add a check, gate, or review round above the done check.

## Subagents

- At most 3 subagents at once, including when the user asks for a swarm. More slices means another wave of at most 3, then the same single report.
- Every subagent runs at effort medium. Never high, xhigh, max, Ultra, or ultracode.
- Workers run on this Mac, local, not in the cloud. The app is a local keyboard tool and the checks need this machine.
- Each worker thinks through its slice before it edits files or runs checks.
- The parent owns the result. A worker report is evidence, not the final say.

## Hot path

`Core/` is the Rust decision for each event. The tap callback calls `kc_decide` and must stay allocation-free. Do not log key codes. Pointer, scroll, and gesture events pass through.
