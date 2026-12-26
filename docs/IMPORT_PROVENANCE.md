# Source import provenance

The private GitHub import preserves the latest independently reconstructed Git review, rather than starting from an old scaffold or inventing a release.

| Source evidence | Exact value |
|---|---|
| Drive working snapshot | 17 October 2026 |
| Recovered files / bytes | 546 / 46,929,678 |
| Original inventory SHA-256 | `655c9cd40e67fd430712fb91b75d536678b3ea0426cb6ae2802ce09ee145c6f2` |
| Baseline branch / commit | `snapshot/drive-20261017` · `30e8e66e26e49dd4524cbb85ce7261be734d1a7d` |
| Review branch / commit | `cloud/reliable-rename-organize` · `6a4162c06c7a01fd39b85c2877da7b7f4dda4b9c` |
| Review Git tree | `f1ca4d4134db93d51efba85a1d6c6fb147d91c86` |
| Review work | 13 additional commits; 297 portable tests passed |
| Product declaration | 0.1.14 (15) in recovered source; 1.0 (16) in a later unverified record |

The original Drive Git directory had no objects, refs or remote. The new snapshot records the recovered working bytes; the subsequent review commits preserve the actual cloud improvements. The checksummed source ZIP and Git bundle were both independently reopened: all 548 tracked review paths matched the source ZIP byte-for-byte, strict Git integrity and the baseline-to-review whitespace check passed.

No build caches, installers, user media or account credentials are deliberately included. Intentional original app branding variants, project skills, source and historical qualification documents remain tracked; some historical records contain local-machine paths. Keep the repository private and review disclosures before wider publication. Automated all-reachable-object inspection found no credential-like private keys or known provider token patterns; apparent API token constants were dummy test fixtures. This is not a comprehensive security audit.

A repository landing-page update changes documentation only. The native app and all test sources remain bound to the exact reviewed source commit above. See the [cloud handoff](CLOUD_HANDOFF.md), [implementation status](IMPLEMENTATION_STATUS.md), [test plan](TEST_PLAN.md) and [brand record](BRAND.md).
