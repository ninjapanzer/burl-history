# muta-cr

Reverse-coverage / mutation tooling for Crystal. Coverage says a line
*ran*; this proves a line was *asserted* -- break it, and if no test
goes red, nothing was checking it.

Built inside burl as its first user and its test corpus, and meant to be
lifted out. **Hard rule: never import `Burl::`.** A target is just "a
Crystal project with a spec suite"; this takes paths and config.

Design: `burl.burl` note 142. Three prototypes live under `proto/`:

- `coverage/` -- kcov line-to-spec map (PIT-style test selection)
- `schemata/` -- compile-once, runtime-switched mutants (Stryker-style)
- `aspect/`   -- observe (value, matcher) per assertion; flag weak matchers

Prototypes are standalone: `nix shell nixpkgs#crystal` (+`nixpkgs#kcov`),
tiny inputs, no dependency on burl's build.

## Promoted module (`src/`)

The three prototypes are now a coherent `Muta` module — see
[`PROMOTION.md`](PROMOTION.md) for the full write-up and real command
output. Components: `Muta::Coverage` (kcov line→spec map; macro-body lines
are UNKNOWN, not uncovered), `Muta::Schemata` (one compile, env-switched
mutants; stillborn filtered by an isolation typecheck and reported as their
own category), `Muta::Oracle` (killed/survived by the failing-example
identity set vs a baseline, split assertion/exception), and `Muta::Aspect`
(enumerate structurally-loose matchers, never judge them).

    nix shell nixpkgs#crystal nixpkgs#kcov -c crystal spec   # 24 examples
    nix shell nixpkgs#crystal -c crystal run examples/pipeline_demo.cr   # end-to-end on the calc fixture
    nix shell nixpkgs#crystal nixpkgs#kcov -c crystal run examples/coverage_demo.cr

Fixtures under `spec/fixtures/` are tiny sample Crystal projects (adapted
from the proto samples); muta-cr's specs run its components against those,
never against burl.
