# `Products.storekit` — the local store (0061)

A store that exists on this machine, so a subscription can be bought with no App
Store, no sandbox account, and no network.

**Every `productID` must be in the desk's `PRODUCT_IDS`** (or its single-value
fallback `PRODUCT_ID`). `issueKey` refuses a transaction for any other product,
which is the check that makes a JWS for some other app's subscription useless
here. Currently two products, one subscription group at the same level (the
same service at two durations, so switching is a crossgrade):
`app.attentionmirror.app.pro.monthly` and `app.attentionmirror.app.pro.yearly`.

## Where it works, and where it does not

| Path | Store attached? |
|---|---|
| **Cmd+R in Xcode** (scheme's `storeKitConfiguration`) | yes |
| **Cmd+U in Xcode** (test plan's `storeKitConfigurationFileReference`) | yes |
| `xcodebuild test` from a terminal | **no** |
| `simctl launch` | **no** |

The last two are the reason `scripts/verify-paid-loop.sh` does not buy anything.
Measured on Xcode 17 / iOS 26.5, in this order:

1. the scheme's `storeKitConfiguration` lives on the **Launch** action, so the
   Test action never reads it;
2. adding a test plan that carries `storeKitConfigurationFileReference` gets it
   as far as `-showTestPlans`, and no StoreKit entry ever reaches the generated
   `.xctestrun`;
3. `SKTestSession(configurationFileNamed:)` then constructs perfectly happily
   and `Product.products(for:)` resolves **zero** products;
4. a purchase against that empty catalog fails `notEntitled`.

None of those four steps reports a problem, which is what makes this worth
writing down: the failure looks like a bug in your own code for about an hour.

So the split is:

- **`scripts/verify-paid-loop.sh`** proves every link from a verified
  subscription proof onward, headlessly and in CI. It mints the proof itself —
  a LocalTesting desk decodes without checking a signature.
- **`AttentionMirrorTests/PaidLoopTests`** covers the purchase itself, from
  Xcode, where a purchase can actually happen. Its doc comment has the recipe.

## The numeric ids

`internalID`, `subscriptionGroupID` and the group's `id` are local fixtures.
StoreKit Test does not check them against App Store Connect and nothing outside
this file reads them; only `productID` has to match anything real.

## Excluded from Release

`project.yml` adds `*/Testing/*` to `EXCLUDED_SOURCE_FILE_NAMES` for the Release
configuration, beside the lab fixtures and the old prompt versions, for the same
reason: `- path: AttentionMirror` sweeps every non-source file into Copy Bundle
Resources, and a shipping app has no use for a description of a pretend store.
