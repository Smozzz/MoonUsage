# MoonUsage

moon 0.1.20261218 (6ec65ea 2026-12-18) · 7 source files · 0f4058b9d95d

Counts show total / test references at report line L. Tests are part of the total.
A missing record is unknown. Same-package calls and external users may be absent from these counts.
A zero count does not establish that removal is safe.

| Function | JS | Native | Non-test use | Review notes |
| --- | --- | --- | --- | --- |
| demo/preview/render::save | 0/0 L22 | 1/0 L22 | native-only |  |
| demo/preview/render::spare | 0/0 L26 | 0/0 L26 | no-internal-use |  |
| demo/preview/render::shared | 2/1 L24 | 2/1 L24 | both |  |
| demo/preview/render::verify | 1/1 L28 | 1/1 L28 | tests-only |  |
| demo/preview/render::preview | 1/0 L18 | 0/0 L18 | js-only |  |
| demo/preview/consumer::enabled | 0/0 L4 | 0/0 L4 | no-internal-use |  |
| demo/preview/consumer::save_image | — | 0/0 L6 | unknown | absent from JS |
| demo/preview/consumer::open_preview | 0/0 L6 | — | unknown | absent from Native |
| demo/preview/render::public_version | 0/0 L20 | 0/0 L20 | no-internal-use | keep hint: exports.mbt |
