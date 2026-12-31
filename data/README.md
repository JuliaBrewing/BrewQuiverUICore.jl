# Data

## `bjcp2021.tsv`: the BJCP 2021 beer styles

The vital statistics of the 110 styles of the **BJCP 2021 Beer Style Guidelines**: for each,
its id (e.g. `21A`), its name, its category, and the ranges of its OG, FG, ABV (in %), IBU and
SRM. `src/styles.jl` reads it into `BJCP_STYLES`.

- **Source.** Converted from the BeerJSON document `styles/bjcp_styleguide-2021.json` of
  [beerjson/bjcp-json](https://github.com/beerjson/bjcp-json), at commit
  `fe9063dff1e86c3aa9d8c65a1c730b4a807e48c3`, taken on 2026-12-25. That repository is under
  the MIT License, © 2022 BeerJSON; the BJCP lists it among the alternative versions of its
  guidelines, maintained externally and not checked by the BJCP.
- **Conversion.** Only the statistics, the id, the name and the category are kept: none of
  the text of the guidelines (impressions, descriptions, examples). Gravities given in
  points (1055) read as 1.055. An empty range is one the guidelines do not give, because
  the style's statistics follow its base style.

### Terms

The beer styles are © BJCP, Inc. (Beer Judge Certification Program,
[bjcp.org](https://www.bjcp.org)). The guidelines say:

> Copyright © 2023, BJCP, Inc.
> The BJCP grants the right to make copies for use in BJCP-sanctioned competitions or for
> educational/judge training purposes. All other rights reserved.

and, on [bjcp.org](https://www.bjcp.org/bjcp-style-guidelines/), that questions about using
the guidelines for other purposes go to the BJCP's Communications Director.

**The MIT License of this package covers its code, not this data.** The package ships only
the style identifiers and names, with the numeric ranges, which are facts about the styles,
and credits the BJCP for them. Anyone who reuses or redistributes this file, or a package
that vendors it, answers to the BJCP's terms above and not to the package's license.
