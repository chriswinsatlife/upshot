---
review_status: unreviewed
approval_status: content relocated under the human instruction to reduce repository instructions
---

# AGENTS.md

- Read `docs/development.md` before changing code and `docs/release.md` before publishing a release.
- The human user runs only the regular `Upshot` app (`co.chrisyork.upshot`). Never ask the human user to use the `Upshot Dev` build.
- Agents may open `Upshot Dev` (`co.chrisyork.upshot.dev`) to test their own changes, and quit it when the test ends.
- Never use OpenAI models for design work of any kind, native or web: layout, visual design, component styling, or design review.

## Reference Files

Before validation, building, running the app, or using a Mac satellite, read [Apple Verification](docs/agent_instructions/apple_verification.md).
