# Frigo launch plan

## First release

Start with the English Android app. A new user can review a receipt, save
groceries, check dates, choose a meal and take a shopping list to the store.
No account or hosted service is required for this path. Leave online photos
off by default. Use the [English listing](STORE_LISTING.md) for this build.

Ask Frigo provides six on-device shortcuts. Typed questions are an optional
beta. A user can open these tools without typing. Keep general conversation,
medical guidance, food safety guarantees and automatic calorie estimates
out of product promises. Personal nutrition targets are outside scope.

## Decision before distribution

| Gate | Evidence to record | Hold the release if |
| --- | --- | --- |
| Fresh install and upgrade | Device, operating system, app version, local data before and after | Existing groceries, receipts or preferences change unexpectedly |
| Scan and review | A real receipt under normal and dim light, a tilted photo and an unrelated photo | A bad image silently adds items, prices become quantities or an unknown amount becomes a guessed weight |
| Kitchen and shopping | Two lots of the same food, a package date, an estimate and a checked-off item | A lot is overwritten, dates lose their source or a meal plan silently changes Shopping |
| Cooking | A saved exclusion, a time limit, an expired item and a dinner with a shared ingredient | An excluded ingredient is recommended or an expired lot counts as available |
| Nutrition | A weighed raw food, a missing weight, a correction and a prepared dish | A number lacks a matching reference and weight or the app reuses a weight across different foods |
| Accessibility | Large type, screen reader, reduced motion, keyboard and denied permissions | A core action cannot be reached or dismissed |
| Store identity | Signed bundle, exact file hash, upload certificate, unused build number | The certificate is unverified or the candidate differs from the one tested |
| Public information | Working support contact, published policy, disclosures and rights for shipped assets | A placeholder remains or a statement does not match the build |

Use the [release checklist](STORE_RELEASE.md) for commands and the detailed
Android checks. Keep receipts, screen recordings with personal information,
keys, credentials and test results outside source control.

## Private testing

1. Build the device-test packages and run the offline checks. Use a dedicated
   profile with no personal data. Verify both an empty kitchen and one with
   history. Include a physical Android phone for camera and notification tests.
2. Record failures by task. For typed questions, keep the first attempt on
   new English questions separate from repeat checks. Record completed
   conversations as well as individual answers. Count a useful fallback as a
   recovery in a separate column.
3. Prepare the signed bundle only with the owner's upload configuration.
   Check the store account for testing and production access requirements.
   Repeat the checks with the actual store-delivered build, including an
   upgrade from the last distributed version when available.
4. Keep a record of the approved version, signing fingerprint, file hash,
   screenshots and test decision. Keep the previous release available for
   comparison. No step here publishes a release automatically.

## Rollout

After approval, start with a limited audience. Monitor crashes, failed
starts, receipt corrections, missing data reports and support requests.
Pause expansion for any confirmed data loss, unsupported number, unsafe
guidance or purchase failure. Preserve evidence privately. Reproduce on
the affected version and test a forward fix with a higher build number.
Never require users to clear their kitchen as a recovery step.

## Optional services

Keep each addition independent. Recheck the relevant disclosures, cost
controls, offline behavior and store copy before enabling it.

- **Recipe library and photos.** Verify provider access and display rights.
  Recheck filters, image fallbacks and behavior when the service is down.
- **Hosted receipt reading or conversation.** Verify the
  [service configuration](worker/README.md) on staging with synthetic
  inputs. Confirm exactly what leaves the device, quota enforcement and
  the behavior on timeout. Keep food calculations in the reference path.
- **Subscriptions.** Verify both products, renewal, cancellation, restore,
  expiry and a verification outage. Keep paid offers hidden until verified.
- **Advertising.** Test consent, refusal and missing placements. Confirm the
  layout remains usable when an ad fails or the device is offline.
- **iOS.** Build and sign separately on macOS. Verify camera, local storage,
  permissions, notification delivery, accessibility and upgrade behavior on
  an iPhone. Record a separate release decision.
