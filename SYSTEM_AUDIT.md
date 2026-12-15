# System consistency review

Static review of the Flutter application and its local printer package. This is a findings-only pass; no application code was changed.

## Findings

### High — A failed non-flat bill save still closes the card as if it were saved

**Status: Fixed.**

[`handleSaveButton`](lib/pages/consumercard.dart#L217) awaits `updateMasterRecord`, then always returns `true` from the route. `updateMasterRecord` can skip the database update when its required values are missing, or show an error when the database update fails, but it does not return a success result to the caller. The user can lose the unsaved work and the previous screen is told to refresh as if the save succeeded.

### High — A bill can be saved using an out-of-date asynchronous calculation

**Status: Fixed.**

[`_updateBill`](lib/pages/consumercard.dart#L578) performs an asynchronous rate lookup and writes its result to state when it completes. Reading changes invoke it again without cancellation or request ordering, and saving is not blocked while a calculation is pending. A slower earlier calculation can overwrite a newer result, or the save can use the previous result.

### Medium — Tiered bill amounts and discounts truncate cents

[`updateMasterRecord`](lib/pages/consumercard.dart#L330) converts the bill and senior discount to cents with `toInt()`, which truncates rather than rounds. This is inconsistent with the flat-bill path, which uses `round()`, and can store one cent less when floating-point arithmetic lands just below an exact cent.

### Medium — Receipt printing hides rate-breakdown failures

In [`_printReceipt`](lib/pages/consumercard.dart#L470), any failure to calculate the receipt breakdown is caught and replaced with a generic “WATER BILL” line, then printing continues. The printed total may still be correct, but the missing tier detail can conceal invalid or unavailable rate data.

### Medium — Saved and printed bill lists are not actually paginated

The list screens use a page size of eight ([`printbilllist.dart`](lib/pages/printbil llist.dart#L18), [`editbilllist.dart`](lib/pages/editbilllist.dart#L18)), but [`getMasterByIDforPrintedlist`](lib/helpers/database_helper.dart#L339) and [`getMasterByIDforSavedlist`](lib/helpers/database_helper.dart#L353) apply an offset without a limit. They fetch all remaining matching rows on the first request, defeating pagination and potentially loading a large database into memory.

### Medium — The billing test suite currently fails

`flutter test` fails in [`calculatebill_helper_test.dart`](test/calculatebill_helper_test.dart#L17): the test expects the first tier label to be `1-10`, but the calculation returns `Minimum`. The expected label and the intended meaning of the minimum charge need to be reconciled before relying on this test as billing coverage.

### Low — Static analysis reports 115 issues

`flutter analyze` exits with issues: 9 warnings and 106 informational diagnostics. The warnings include unused imports/fields/locals, an unused printer method, and dead null-aware expressions. The remaining diagnostics are largely style/deprecation notices. See the analyzer locations in its output for the full list.

## Validation performed

- `flutter analyze` — still reports 115 issues across the project; no new diagnostics were introduced by these fixes.
- `flutter analyze lib/pages/consumercard.dart` — no new diagnostics; 3 existing diagnostics remain in this file. 
- `flutter test` — still fails on the tier-label expectation above; this is unrelated to the save/calculation changes.
