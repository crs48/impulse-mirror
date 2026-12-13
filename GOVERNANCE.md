# Impulse Mirror governance

Impulse Mirror uses a BDFL-style model with two founders sharing final authority:
**Christopher Smothers and Ananta Pandey**. They are responsible for the direction
and stewardship of the official project.

## Decisions and maintainer roles

Anyone can propose an improvement through an issue or pull request. Discuss
substantial changes before implementation, and use synthetic data in examples.
Report vulnerabilities through the private channel in [SECURITY.md](SECURITY.md).

Either founder, or a maintainer acting within an agreed delegation, can handle
routine reviews and merges. The founders jointly decide the project's direction,
appoint maintainers, and define or withdraw delegated responsibilities. A
contribution, donation, or commit count does not automatically confer a
governance role or voting rights.

Disputed decisions require agreement between both founders. If they disagree,
the disputed change stays pending and the existing behavior or policy remains
in place. Record significant decisions and their rationale in the relevant issue
or PR, except details that belong in a private security report.

Changes to this governance model, founder succession, project licensing policy,
or a foundation handoff require both founders' agreement. Decisions involving
legal rights also require the consent of the relevant rights holders where
applicable; governance authority does not replace that consent.

```mermaid
flowchart TD
    A[Issue or pull request] --> B[Discussion and review]
    B --> C{Within an agreed delegation?}
    C -->|Yes| D[Founder or delegated maintainer decides]
    C -->|No or disputed| E[Both founders decide together]
    E -->|Agreement| F[Record the decision]
    E -->|No agreement| G[Keep the change pending]
    D --> F
```

## Governance, copyright, and the license

This policy describes how the official project makes decisions. The
[MIT license](LICENSE) describes permission to use, modify, redistribute, and
fork the software, including commercial use, subject to its notice requirements.
Those permissions do not depend on becoming a maintainer or obtaining a
governance role.

The root copyright notice names Christopher Smothers and Ananta Pandey for
their original project work. Other rights holders' notices must be preserved.
Contributors retain whatever copyright they hold in their own contributions
unless a separate written assignment changes that ownership. Contributing under
MIT licenses the contribution; it does not automatically transfer its copyright
to the founders or give the contributor authority over the official project.

This governance document and the copyright notice are not copyright assignments.
The project currently accepts contributions under the terms in
[CONTRIBUTING.md](CONTRIBUTING.md), without a separate assignment requirement.

## Possible foundation stewardship

If the project grows, the founders may jointly propose moving stewardship to
a suitable foundation or nonprofit host. This is an option for the future;
no recipient or timetable has been chosen.

A handoff would require a documented proposal, an opportunity for community
feedback, agreement from both founders and the receiving organization, and
the necessary legal and operational arrangements. The proposal should identify:

- The project's mission and the governance model that would replace this one.
- The maintainers, decision process, and succession arrangements.
- The repository, domains, brand assets, funds, and other assets to be transferred,
  together with their actual owners and required consents.
- Any copyright assignments or license grants the receiving organization needs.

A change in stewardship does not require assuming ownership of every
contribution. A foundation may steward an MIT-licensed project while contributors
retain their copyrights, depending on that foundation's policies. The founders
can transfer only rights and assets they hold or are authorized to transfer.
Existing licenses and third-party notices must be respected throughout a handoff.

## References

- [Open Source Guides: leadership and governance](https://opensource.guide/leadership-and-governance/)
- [U.S. Copyright Office: ownership and transfers, sections 201 and 204](https://www.copyright.gov/title17/92chap2.html)
- [The MIT license](https://opensource.org/license/mit)
- [Software Freedom Conservancy: asset stewardship](https://sfconservancy.org/projects/services/)
