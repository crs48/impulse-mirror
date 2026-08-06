# `Products.storekit` — the local store (0061)

`SKTestSession(configurationFileNamed: "Products")` loads this file to stand up
a store on the machine, so a purchase can be made in a test with no App Store,
no sandbox account, and no network.

**`productID` must equal the desk's `PRODUCT_ID`.** `issueKey` refuses a
transaction for any other product, which is the check that makes a JWS for some
other app's subscription useless here — and the check `PaidLoopTests` relies on
when it asserts that a wrong product id is refused. Both currently
`app.attentionmirror.app.pro.monthly`.

## Why the file is bundled into the test target, not just referenced by the scheme

`project.yml` sets `storeKitConfiguration` on the scheme, which is what makes
Cmd+R in Xcode use this store — useful, and the only way to try the paywall by
hand.

It is **not** what the harness relies on. A scheme's
`StoreKitConfigurationFileReference` is pushed to the simulator by Xcode's own
launch path, and CLI runs (`xcodebuild test`, `simctl launch`) have been
observed not to sync it. `SKTestSession` establishes the store itself from a
configuration file it can find in a loaded bundle, which is why the file is also
in `AttentionMirrorTests`' resources — belt and braces, and the braces are the
part CI depends on.

## The numeric ids

`internalID`, `subscriptionGroupID` and `_applicationInternalID` are local
fixtures. StoreKit Test does not check them against App Store Connect and
nothing outside this file reads them; only `productID` has to match anything
real.

## Excluded from Release

`project.yml` adds `Products.storekit` to `EXCLUDED_SOURCE_FILE_NAMES` for the
Release configuration, beside the lab fixtures and the old prompt versions, for
the same reason: `- path: AttentionMirror` sweeps every non-source file into
Copy Bundle Resources, and a shipping app has no use for a description of a
pretend store.
