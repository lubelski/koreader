# Agent instructions for this fork

This repository is `lubelski/koreader`, a fork of `koreader/koreader`. These
instructions cover agents working in the fork. They do not apply upstream.

## Merging

An agent may merge a pull request into `master` on this fork by itself when a user
has instructed it to. No further approval is needed for that merge.

Without such an instruction, an agent leaves its pull request open.

## Upstream

Nothing goes to `koreader/koreader` unless a user asks for it. When opening a pull
request, pass `--repo lubelski/koreader` so it cannot target upstream by default.
