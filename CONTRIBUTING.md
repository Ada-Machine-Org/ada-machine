# Contributing

## Where a change goes

| Change | Branch |
|---|---|
| The design documents | `main` |
| The production implementation | `main` |
| A correction to a spike crate that somebody uses | [`spikes`](https://github.com/Ada-Machine-Org/ada-machine/tree/spikes) |
| A correction to the runtime experiments | [`rts`](https://github.com/Ada-Machine-Org/ada-machine/tree/rts) |

`spikes` and `rts` take corrections only. New work starts on `main`.

## How code enters `main`

- Every crate enters by a pull request. Nothing is copied from `spikes` or `rts` as it is.
- The spikes showed what works and what does not. The issues labelled [`spikes`](https://github.com/Ada-Machine-Org/ada-machine/labels/spikes) and [`rts`](https://github.com/Ada-Machine-Org/ada-machine/labels/rts) list what must not come along; a pull request that brings such code over says how it deals with each of them.
- What a crate has to meet is not settled yet. It is being decided in [#14](https://github.com/Ada-Machine-Org/ada-machine/issues/14) (scope of version 1), [#15](https://github.com/Ada-Machine-Org/ada-machine/issues/15) (compilers) and [#17](https://github.com/Ada-Machine-Org/ada-machine/issues/17) (proof gate). The first crate waits for these.

## Documents

- Section numbers are those of the concept document before it was split, and do not change. The section map in the [README](README.md#documents) says which file holds a section.
- `tools/check_links.py` checks the relative links and fragments of all Markdown files. CI runs it on every push and pull request.

## Commit messages

The subject names the part that changes, then what changes: `README: …`, `machine: …`. The body says what was changed, why, and how it was checked. `Fixes #N` or `Refs #N` links the issue.
